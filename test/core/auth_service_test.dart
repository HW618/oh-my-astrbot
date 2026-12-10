import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/auth/auth_service.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/storage/profile_repository.dart';
import 'package:oh_my_astrbot/core/storage/secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _jwt({DateTime? expiresAt}) {
  String encode(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final exp = (expiresAt ?? DateTime.now().add(const Duration(days: 7)))
          .millisecondsSinceEpoch ~/
      1000;
  return '${encode({'alg': 'HS256', 'typ': 'JWT'})}.${encode({
        'username': 'admin',
        'exp': exp
      })}.sig';
}

class _MemoryCredentialStore implements CredentialStore {
  final Map<String, String> values = {};

  String _key(String profileId, String name) => '$name::$profileId';

  @override
  Future<void> savePassword(String profileId, String password) async {
    values[_key(profileId, 'password')] = password;
  }

  @override
  Future<String?> readPassword(String profileId) async =>
      values[_key(profileId, 'password')];

  @override
  Future<void> deletePassword(String profileId) async {
    values.remove(_key(profileId, 'password'));
  }

  @override
  Future<void> saveSession(
    String profileId,
    String token,
    DateTime expiresAt,
  ) async {
    values[_key(profileId, 'token')] = token;
    values[_key(profileId, 'expiry')] = expiresAt.toIso8601String();
  }

  @override
  Future<String?> readToken(String profileId) async =>
      values[_key(profileId, 'token')];

  @override
  Future<DateTime?> readTokenExpiry(String profileId) async {
    final raw = values[_key(profileId, 'expiry')];
    return raw == null ? null : DateTime.tryParse(raw);
  }

  @override
  Future<void> deleteSession(String profileId) async {
    values.remove(_key(profileId, 'token'));
    values.remove(_key(profileId, 'expiry'));
  }

  @override
  Future<void> deleteCredentials(String profileId) async {
    await deletePassword(profileId);
    await deleteSession(profileId);
  }
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Map<String, dynamic> _body(RequestOptions options) {
  final data = options.data;
  if (data is Map) {
    return Map<String, dynamic>.from(data);
  }
  if (data is String && data.isNotEmpty) {
    return Map<String, dynamic>.from(jsonDecode(data) as Map);
  }
  return const {};
}

void main() {
  late ServerProfile profile;
  late _MemoryCredentialStore store;
  late ProfileRepository repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    profile = const ServerProfile(
      id: 'profile-1',
      name: 'Home',
      baseUrl: 'http://127.0.0.1:6185',
      username: 'admin',
    );
    store = _MemoryCredentialStore();
    repository = ProfileRepository(
      preferences: await SharedPreferences.getInstance(),
      secureStorage: store,
    );
  });

  AstrBotAuthService serviceWith(_FakeAdapter adapter) {
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = adapter;
    return AstrBotAuthService(
      profile: profile,
      repository: repository,
      dio: dio,
    );
  }

  test('login stores the password, token and expiry', () async {
    final token = _jwt();
    final adapter = _FakeAdapter(
      (_) async => _json(200, {
        'status': 'ok',
        'data': {
          'token': token,
          'username': 'admin',
          'change_pwd_hint': false,
        },
      }),
    );

    final session = await serviceWith(adapter).loginWithPassword('secret');

    expect(session.token, token);
    expect(session.username, 'admin');
    expect(session.expiresAt.isAfter(DateTime.now()), isTrue);
    expect(store.values.values, contains('secret'));
    expect(await repository.readPassword(profile.id), 'secret');
    expect(await repository.readToken(profile.id), token);
    expect(await repository.readTokenExpiry(profile.id), isNotNull);

    final body = _body(adapter.requests.single);
    expect(body['username'], 'admin');
    expect(body['password'], 'secret');
  });

  test('ensureSession reuses a valid stored token without logging in',
      () async {
    final token = _jwt(expiresAt: DateTime.now().add(const Duration(days: 3)));
    await repository.savePassword(profile.id, 'secret');
    await repository.saveSession(
      profile.id,
      token,
      DateTime.now().add(const Duration(days: 3)),
    );

    final adapter = _FakeAdapter(
      (_) async => throw StateError('network should not be used'),
    );

    final session = await serviceWith(adapter).ensureSession();

    expect(session.token, token);
    expect(adapter.requests, isEmpty);
  });

  test('ensureSession silently logs in when the token has expired', () async {    final expiredToken = _jwt(
      expiresAt: DateTime.now().subtract(const Duration(minutes: 5)),
    );
    await repository.savePassword(profile.id, 'secret');
    await repository.saveSession(
      profile.id,
      expiredToken,
      DateTime.now().subtract(const Duration(minutes: 5)),
    );

    final freshToken = _jwt();
    final adapter = _FakeAdapter(
      (_) async => _json(200, {
        'status': 'ok',
        'data': {'token': freshToken, 'username': 'admin'},
      }),
    );

    final session = await serviceWith(adapter).ensureSession();

    expect(session.token, freshToken);
    expect(adapter.requests, hasLength(1));
    expect(_body(adapter.requests.single)['password'], 'secret');
    expect(await repository.readToken(profile.id), freshToken);
  });

  test('concurrent refreshes share one login request', () async {
    final expiredToken = _jwt(
      expiresAt: DateTime.now().subtract(const Duration(minutes: 5)),
    );
    await repository.savePassword(profile.id, 'secret');
    await repository.saveSession(
      profile.id,
      expiredToken,
      DateTime.now().subtract(const Duration(minutes: 5)),
    );

    final freshToken = _jwt();
    final adapter = _FakeAdapter((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return _json(200, {
        'status': 'ok',
        'data': {'token': freshToken, 'username': 'admin'},
      });
    });
    final service = serviceWith(adapter);

    // Startup fires several requests at once; an expired token must trigger a
    // single dashboard login, not one per in-flight request.
    final sessions = await Future.wait([
      for (var i = 0; i < 5; i++) service.accessToken(forceRefresh: true),
    ]);

    expect(sessions, everyElement(freshToken));
    expect(adapter.requests, hasLength(1));
  });

  test('login reports when TOTP is required', () async {
    final adapter = _FakeAdapter(
      (_) async => _json(401, {
        'status': 'error',
        'message': '需要 TOTP 验证',
        'data': {'totp_required': true},
      }),
    );

    await expectLater(
      serviceWith(adapter).loginWithPassword('secret'),
      throwsA(
        isA<AuthException>()
            .having((error) => error.totpRequired, 'totpRequired', isTrue)
            .having((error) => error.requiresLogin, 'requiresLogin', isFalse),
      ),
    );
    expect(await repository.readPassword(profile.id), isNull);
  });

  test('login submits the TOTP code on retry', () async {
    final token = _jwt();
    final adapter = _FakeAdapter(
      (options) async => _json(200, {
        'status': 'ok',
        'data': {'token': token, 'username': 'admin'},
      }),
    );

    final session = await serviceWith(adapter)
        .loginWithPassword('secret', totpCode: '123456');

    expect(session.token, token);
    expect(_body(adapter.requests.single)['code'], '123456');
    expect(await repository.readPassword(profile.id), 'secret');
  });

  test('silent login requires a stored password', () async {
    final adapter = _FakeAdapter(
      (_) async => _json(200, const {}),
    );

    await expectLater(
      serviceWith(adapter).ensureSession(),
      throwsA(
        isA<AuthException>()
            .having((error) => error.requiresLogin, 'requiresLogin', isTrue),
      ),
    );
  });

  test('logout can forget stored credentials', () async {
    await repository.savePassword(profile.id, 'secret');
    await repository.saveSession(
      profile.id,
      _jwt(),
      DateTime.now().add(const Duration(days: 7)),
    );

    await serviceWith(_FakeAdapter((_) async => _json(200, const {})))
        .logout(forgetPassword: true);

    expect(await repository.readPassword(profile.id), isNull);
    expect(await repository.readToken(profile.id), isNull);
  });
}
