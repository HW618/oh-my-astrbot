import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/auth/jwt.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:oh_my_astrbot/core/network/astrbot_http.dart';
import 'package:oh_my_astrbot/core/storage/profile_repository.dart';

/// Logs into the AstrBot dashboard with the username/password pair and keeps
/// the seven-day JWT alive by retrying the same credentials silently.
class AstrBotAuthService implements AccessTokenProvider {
  AstrBotAuthService({
    required this.profile,
    required ProfileRepository repository,
    Dio? dio,
  })  : _repository = repository,
        _dio = dio ??
            createAstrBotDio(
              profile,
              receiveTimeout: const Duration(seconds: 30),
            );

  static const _passwordField = 'password';

  final ServerProfile profile;
  final ProfileRepository _repository;
  final Dio _dio;

  AuthSession? _cached;

  /// A silent login already in flight. AstrBot expires the previous token on
  /// login, so several requests that hit 401 together must share one login
  /// instead of racing to invalidate each other's fresh token.
  Future<AuthSession>? _silentLoginInFlight;

  @override
  Future<String> accessToken({bool forceRefresh = false}) async {
    final session = await ensureSession(forceRefresh: forceRefresh);
    return session.token;
  }

  /// Returns a usable session, reusing the stored JWT when it is still valid.
  Future<AuthSession> ensureSession({
    bool forceRefresh = false,
    String? totpCode,
  }) async {
    if (!forceRefresh && (totpCode == null || totpCode.isEmpty)) {
      final cached = _cached;
      if (cached != null && !cached.isExpired()) {
        return cached;
      }

      final stored = await _loadStoredSession();
      if (stored != null && !stored.isExpired()) {
        _cached = stored;
        return stored;
      }
    }
    return silentLogin(totpCode: totpCode);
  }

  /// Re-authenticates with the password saved for this profile.
  ///
  /// Concurrent callers share one in-flight login. Only callers without a TOTP
  /// code share: a TOTP retry carries different credentials and must not hand
  /// its outcome to a caller that could never produce the code itself.
  Future<AuthSession> silentLogin({String? totpCode}) {
    final canShare = totpCode == null || totpCode.trim().isEmpty;
    if (canShare) {
      final pending = _silentLoginInFlight;
      if (pending != null) {
        return pending;
      }
    }
    final future = _silentLogin(totpCode: totpCode);
    if (canShare) {
      _silentLoginInFlight = future;
      // Release the slot on both outcomes without leaving an unhandled error.
      unawaited(future.then<void>(
        (_) => _clearInFlightLogin(future),
        onError: (Object _) => _clearInFlightLogin(future),
      ));
    }
    return future;
  }

  void _clearInFlightLogin(Future<AuthSession> future) {
    if (identical(_silentLoginInFlight, future)) {
      _silentLoginInFlight = null;
    }
  }

  Future<AuthSession> _silentLogin({String? totpCode}) async {
    final password = await _readStoredPassword();
    if (password == null || password.isEmpty) {
      throw const AuthException(
        '登录凭据已失效，请重新输入面板密码。',
        requiresLogin: true,
      );
    }
    return loginWithPassword(password, totpCode: totpCode);
  }

  /// Logs in with an explicit password.
  ///
  /// On success the password and token are persisted unless [persist] is
  /// false. When AstrBot requires TOTP, the thrown [AuthException] has
  /// [AuthException.totpRequired] set; retry with [totpCode].
  Future<AuthSession> loginWithPassword(
    String password, {
    String? totpCode,
    bool persist = true,
  }) async {
    if (password.isEmpty) {
      throw const AuthException('面板密码不能为空。', requiresLogin: true);
    }

    Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        '/auth/login',
        data: {
          'username': profile.username,
          _passwordField: password,
          if (totpCode != null && totpCode.trim().isNotEmpty)
            'code': totpCode.trim(),
        },
        options: Options(
          validateStatus: (_) => true,
          contentType: Headers.jsonContentType,
        ),
      );
    } on DioException catch (error) {
      throw _mapDio(error);
    }

    final status = response.statusCode ?? 0;
    final data = _dataMap(response.data);
    final token = data?['token'];

    if (status == 200 && token is String && token.isNotEmpty) {
      final session = AuthSession(
        token: token,
        username: (data!['username'] ?? profile.username).toString(),
        expiresAt:
            jwtExpiry(token) ?? DateTime.now().add(const Duration(days: 7)),
        changePasswordHint: data['change_pwd_hint'] == true,
        passwordUpgradeRequired:
            data['${_passwordField}_upgrade_required'] == true,
      );
      if (persist) {
        await _repository.savePassword(profile.id, password);
        await _repository.saveSession(
          profile.id,
          session.token,
          session.expiresAt,
        );
      }
      _cached = session;
      return session;
    }

    if (status == 401 && data?['totp_required'] == true) {
      throw const AuthException(
        '该账号已开启 TOTP，请输入验证码后重试。',
        statusCode: 401,
        totpRequired: true,
      );
    }

    final message = ApiException.extractMessage(response.data) ??
        (status == 401 ? '用户名或密码错误。' : '登录失败（HTTP $status）。');
    throw AuthException(
      message,
      statusCode: status,
      requiresLogin: status == 401,
    );
  }

  Future<bool> hasStoredPassword() async {
    final password = await _readStoredPassword();
    return password != null && password.isNotEmpty;
  }

  Future<String?> _readStoredPassword() async {
    try {
      return await _repository.readPassword(profile.id);
    } catch (_) {
      return null;
    }
  }

  /// Stores a new password and invalidates the current token so the next
  /// request logs in again.
  Future<void> savePassword(String password) async {
    await _repository.savePassword(profile.id, password);
    await _repository.deleteSession(profile.id);
    _cached = null;
  }

  Future<void> logout({bool forgetPassword = false}) async {
    await _repository.deleteSession(profile.id);
    if (forgetPassword) {
      await _repository.deletePassword(profile.id);
    }
    _cached = null;
  }

  Future<AuthSession?> _loadStoredSession() async {
    try {
      final results = await Future.wait([
        _repository.readToken(profile.id),
        _repository.readTokenExpiry(profile.id),
      ]);
      final token = results[0] as String?;
      if (token == null || token.isEmpty) {
        return null;
      }
      final expiry = (results[1] as DateTime?) ?? jwtExpiry(token);
      if (expiry == null) {
        return null;
      }
      return AuthSession(
        token: token,
        username: profile.username,
        expiresAt: expiry,
      );
    } catch (_) {
      return null;
    }
  }

  AuthException _mapDio(DioException error) {
    if (error.type == DioExceptionType.badCertificate ||
        error.error is HandshakeException) {
      return const AuthException(
        'TLS 证书校验失败。若为自签名证书，请重新确认指纹。',
        isTlsError: true,
      );
    }
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.connectionError) {
      return const AuthException(
        '网络连接失败，请检查实例地址与网络状态。',
        isNetworkError: true,
      );
    }
    final response = error.response;
    if (response != null) {
      final data = _dataMap(response.data);
      if (response.statusCode == 401 && data?['totp_required'] == true) {
        return const AuthException(
          '该账号已开启 TOTP，请输入验证码后重试。',
          statusCode: 401,
          totpRequired: true,
        );
      }
      return AuthException(
        ApiException.extractMessage(response.data) ?? '登录失败。',
        statusCode: response.statusCode,
        requiresLogin: response.statusCode == 401,
      );
    }
    return AuthException(
      error.message ?? '登录失败。',
      isNetworkError: true,
    );
  }

  /// Public alias so the API interceptor can reuse the same envelope parsing.
  static Map<String, dynamic>? dataMap(dynamic body) => _dataMap(body);

  static Map<String, dynamic>? _dataMap(dynamic body) {
    dynamic current = body;
    if (current is String) {
      try {
        current = jsonDecode(current);
      } catch (_) {
        return null;
      }
    }
    if (current is! Map) {
      return null;
    }
    final map = Map<String, dynamic>.from(current);
    final data = map['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return map;
  }
}
