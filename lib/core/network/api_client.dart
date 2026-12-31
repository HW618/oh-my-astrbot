import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/auth/auth_service.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';
import 'package:oh_my_astrbot/core/models/plugin_market_models.dart';
import 'package:oh_my_astrbot/core/models/scope.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:oh_my_astrbot/core/network/astrbot_http.dart';
import 'package:oh_my_astrbot/core/network/chat_history_parser.dart';
import 'package:oh_my_astrbot/core/network/chat_stream_event.dart';
import 'package:oh_my_astrbot/core/network/sse_parser.dart';

class TlsProbeResult {
  const TlsProbeResult({
    required this.trusted,
    this.fingerprint,
    this.host,
    this.error,
    this.requiresTrust = false,
  });

  final bool trusted;
  final String? fingerprint;
  final String? host;
  final String? error;
  final bool requiresTrust;
}

/// One freshly downloaded market snapshot together with its raw payload so it
/// can be written to the per-instance cache without re-encoding.
class MarketFetch {
  const MarketFetch({
    required this.catalog,
    required this.bytes,
    required this.fetchedAt,
  });

  final MarketCatalog catalog;
  final Uint8List bytes;
  final DateTime fetchedAt;
}

class ConfigProfileDetail {
  const ConfigProfileDetail({
    required this.config,
    required this.metadata,
  });

  final Map<String, dynamic> config;
  final Map<String, dynamic> metadata;
}

class PluginConfigPayload {
  const PluginConfigPayload({
    this.pluginName,
    this.logLevel,
    this.metadata,
    this.config,
    this.i18n,
  });

  final String? pluginName;
  final String? logLevel;
  final Map<String, dynamic>? metadata;
  final Map<String, dynamic>? config;
  final Map<String, dynamic>? i18n;

  bool get hasConfigurableItems => metadata != null && config != null;

  factory PluginConfigPayload.fromResponse(dynamic body) {
    Map<String, dynamic> map;
    if (body is Map) {
      map = Map<String, dynamic>.from(body);
      final data = map['data'];
      if (data is Map) {
        map = Map<String, dynamic>.from(data);
      }
    } else {
      map = const {};
    }
    Map<String, dynamic>? asMap(dynamic value) {
      if (value is Map) {
        return Map<String, dynamic>.from(value);
      }
      return null;
    }

    return PluginConfigPayload(
      pluginName: map['plugin_name']?.toString(),
      logLevel: map['log_level']?.toString(),
      metadata: asMap(map['metadata']),
      config: asMap(map['config']),
      i18n: asMap(map['i18n']),
    );
  }
}

class PluginReloadFailedException extends ApiException {
  PluginReloadFailedException(String message)
      : super(message: message, statusCode: 400);
}

bool isReloadFailedMessage(String? message) {
  if (message == null) {
    return false;
  }
  return message.contains('已保存') && message.contains('重载失败');
}

/// Thin, typed wrapper around the AstrBot OpenAPI v1.
class AstrBotApiClient {
  AstrBotApiClient({
    required this.profile,
    required this.tokenProvider,
    Duration connectTimeout = const Duration(seconds: 15),
    Duration receiveTimeout = const Duration(seconds: 90),
    Dio? dio,
  }) {
    _dio = dio ??
        createAstrBotDio(
          profile,
          connectTimeout: connectTimeout,
          receiveTimeout: receiveTimeout,
        );
    _dio.interceptors.add(_AuthInterceptor(this, tokenProvider));
  }

  final ServerProfile profile;
  final AccessTokenProvider tokenProvider;
  late final Dio _dio;
  String? _workingConfigPath;
  bool? _cachedPersonaWriteSupport;
  Future<bool?>? _personaWriteProbeInFlight;

  static final RegExp _trailingSlashesPattern = RegExp(r'/+$');

  static Map<String, dynamic> _asMap(Map raw) =>
      raw is Map<String, dynamic> ? raw : Map<String, dynamic>.from(raw);

  static String _normalizeBaseUrl(String value) =>
      normalizeAstrBotApiBaseUrl(value);

  String attachmentUrl(String attachmentId) =>
      '${_normalizeBaseUrl(profile.baseUrl)}/file?attachment_id=$attachmentId';

  String fileContentUrl(String attachmentId) =>
      '${_normalizeBaseUrl(profile.baseUrl)}/files/$attachmentId/content';

  // ---------------------------------------------------------------------------
  // TLS / certificate pinning
  // ---------------------------------------------------------------------------

  /// Performs a TLS handshake against the instance.
  ///
  /// When [pinnedFingerprint] matches the presented certificate the handshake
  /// is allowed. A mismatch is reported together with the presented fingerprint
  /// so the UI can ask the user to trust it explicitly.
  static Future<TlsProbeResult> probeTls(
    String baseUrl, {
    String? pinnedFingerprint,
  }) async {
    var value = baseUrl.trim();
    if (value.isEmpty) {
      return const TlsProbeResult(trusted: false, error: '服务器地址不能为空');
    }
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'https://$value';
    }
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) {
      return const TlsProbeResult(trusted: false, error: '服务器地址格式不正确');
    }
    if (uri.scheme != 'https') {
      return TlsProbeResult(trusted: true, host: uri.host);
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..idleTimeout = const Duration(seconds: 6);
    String? presented;
    client.badCertificateCallback = (cert, host, port) {
      presented = fingerprintOf(cert.der);
      if (pinnedFingerprint != null &&
          pinnedFingerprint.isNotEmpty &&
          presented == pinnedFingerprint) {
        return true;
      }
      return false;
    };

    try {
      final request = await client
          .getUrl(uri.replace(path: '/', query: ''))
          .timeout(const Duration(seconds: 12));
      final response =
          await request.close().timeout(const Duration(seconds: 12));
      await response.drain<void>();
      return TlsProbeResult(
        trusted: presented == null ||
            pinnedFingerprint == null ||
            presented == pinnedFingerprint,
        fingerprint: presented,
        host: uri.host,
      );
    } on HandshakeException catch (error) {
      return TlsProbeResult(
        trusted: false,
        fingerprint: presented,
        host: uri.host,
        error: error.message,
        requiresTrust: presented != null,
      );
    } on TlsException catch (error) {
      return TlsProbeResult(
        trusted: false,
        fingerprint: presented,
        host: uri.host,
        error: error.message,
        requiresTrust: presented != null,
      );
    } catch (error) {
      if (presented != null) {
        return TlsProbeResult(
          trusted: false,
          fingerprint: presented,
          host: uri.host,
          error: error.toString(),
          requiresTrust: true,
        );
      }
      return TlsProbeResult(
        trusted: false,
        host: uri.host,
        error: error.toString(),
      );
    } finally {
      client.close(force: true);
    }
  }

  // ---------------------------------------------------------------------------
  // Connection / scope diagnostics
  // ---------------------------------------------------------------------------

  /// Verifies the instance is reachable and the JWT is accepted.
  ///
  /// A dashboard session always carries every OpenAPI capability, so a single
  /// authenticated probe is enough; the UI still shows every scope as granted.
  static Future<ScopeCheckResult> checkAccess(
    ServerProfile profile,
    AccessTokenProvider tokenProvider, {
    TlsProbeResult? verifiedTls,
  }) async {
    final tls = verifiedTls ??
        await probeTls(
          profile.baseUrl,
          pinnedFingerprint: profile.certFingerprint,
        );

    if (tls.requiresTrust && !tls.trusted) {
      return ScopeCheckResult(
        statuses: const [],
        reachable: false,
        fingerprint: tls.fingerprint,
        host: tls.host,
        message: '无法验证服务器证书链，请核对指纹后决定是否信任。',
        requiresTrust: true,
      );
    }

    if (!tls.trusted) {
      return ScopeCheckResult(
        statuses: const [],
        reachable: false,
        fingerprint: tls.fingerprint,
        host: tls.host,
        message: tls.error ?? '无法建立安全连接。',
      );
    }

    final client = AstrBotApiClient(
      profile: profile,
      tokenProvider: tokenProvider,
    );
    final statuses = <ScopeStatus>[];
    String? failureMessage;
    var reachable = true;

    try {
      final response = await client._dio.get<dynamic>(
        '/chat/sessions',
        // Let 401 surface as a DioException so the auth interceptor can
        // silently re-login and retry once.
        options: Options(validateStatus: (status) => status != 401),
      );
      final status = response.statusCode ?? 0;
      if (status == 403) {
        reachable = false;
        failureMessage = '当前登录态权限不足，无法访问 AstrBot 管理接口。';
      } else {
        for (final definition in kAstrBotScopes) {
          statuses.add(
            ScopeStatus(
              definition: definition,
              state: ScopeState.granted,
              detail: status >= 200 && status < 300
                  ? null
                  : '接口返回 HTTP $status（登录态可用）',
            ),
          );
        }
      }
    } on DioException catch (error) {
      final authError = error.error;
      if (authError is AuthException) {
        reachable = false;
        failureMessage = authError.message;
      } else if (error.response?.statusCode == 401) {
        reachable = false;
        failureMessage = '登录已失效，请重新输入面板密码。';
      } else if (error.type == DioExceptionType.badCertificate ||
          error.error is HandshakeException) {
        return ScopeCheckResult(
          statuses: statuses,
          reachable: false,
          fingerprint: tls.fingerprint,
          host: tls.host,
          message: '证书校验失败，请重新确认指纹。',
        );
      } else if (error.type == DioExceptionType.connectionError ||
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout) {
        reachable = false;
        failureMessage = '无法连接到 AstrBot 实例，请检查地址与网络。';
      } else {
        failureMessage = error.message ?? '登录态校验失败。';
      }
    }

    return ScopeCheckResult(
      statuses: statuses,
      reachable: reachable,
      fingerprint: tls.fingerprint,
      host: tls.host,
      message: failureMessage,
    );
  }

  // ---------------------------------------------------------------------------
  // Chat
  // ---------------------------------------------------------------------------

  Stream<ChatStreamEvent> streamChat({
    required String message,
    String? sessionId,
    String? configId,
    String? configName,
    String? selectedProvider,
    String? selectedModel,
    List<AttachmentRef> attachments = const [],
    bool enableReasoning = true,
    bool enableStreaming = true,
    CancelToken? cancelToken,
  }) {
    final messagePayload = buildChatMessagePayload(message, attachments);
    final body = <String, dynamic>{
      'message': messagePayload,
      'username': profile.username,
      'enable_streaming': enableStreaming,
      'flags': <String, dynamic>{
        'enable_streaming': enableStreaming,
        'enable_reasoning': enableReasoning,
        'enable_inline_genui': true,
        'enable_default_system_prompt': true,
      },
      if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
      if (configId != null && configId.isNotEmpty) 'config_id': configId,
      if (configName != null && configName.isNotEmpty)
        'config_name': configName,
      // Matches AstrBot WebChat: request-level model override. OpenAPI schema
      // allows additionalProperties; open_api_service forwards these extras.
      if (selectedProvider != null && selectedProvider.isNotEmpty)
        'selected_provider': selectedProvider,
      if (selectedModel != null && selectedModel.isNotEmpty)
        'selected_model': selectedModel,
    };
    return _postStream('/chat', body, cancelToken: cancelToken);
  }

  /// Builds the `message` payload expected by AstrBot's WebChat pipeline.
  ///
  /// AstrBot only forwards media that is embedded in the message as parts:
  /// a separate `attachments` field is ignored by the OpenAPI chat route.
  static Object buildChatMessagePayload(
    String message,
    List<AttachmentRef> attachments,
  ) {
    if (attachments.isEmpty) {
      return message;
    }
    return <Map<String, dynamic>>[
      if (message.trim().isNotEmpty) {'type': 'plain', 'text': message},
      for (final attachment in attachments)
        {
          'type': attachment.isImage ? 'image' : 'file',
          'attachment_id': attachment.id,
          'filename': attachment.name,
        },
    ];
  }

  Stream<ChatStreamEvent> resumeRun(
    String runId, {
    CancelToken? cancelToken,
  }) =>
      _getStream('/chat/runs/$runId/stream', cancelToken: cancelToken);

  Stream<ChatStreamEvent> regenerateMessage({
    required String sessionId,
    required String messageId,
    String? selectedProvider,
    String? selectedModel,
    bool enableStreaming = true,
    bool enableReasoning = true,
    CancelToken? cancelToken,
  }) {
    final body = <String, dynamic>{
      'enable_streaming': enableStreaming,
      if (selectedProvider != null) 'selected_provider': selectedProvider,
      if (selectedModel != null) 'selected_model': selectedModel,
      'flags': <String, dynamic>{
        'enable_streaming': enableStreaming,
        'enable_reasoning': enableReasoning,
        'enable_inline_genui': true,
      },
    };
    return _postStream(
      '/chat/sessions/$sessionId/messages/$messageId/regenerate',
      body,
      cancelToken: cancelToken,
    );
  }

  Future<void> stopGeneration(String sessionId) async {
    await _guard(() => _dio.post<dynamic>('/chat/sessions/$sessionId/stop'));
  }

  Future<void> editMessage({
    required String sessionId,
    required String messageId,
    required String content,
  }) async {
    await _guard(
      () => _dio.patch<dynamic>(
        '/chat/sessions/$sessionId/messages/$messageId',
        data: {
          'content': {'type': 'plain', 'text': content},
          'text': content,
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Sessions
  // ---------------------------------------------------------------------------

  Future<List<ChatSession>> listSessions() async {
    final response = await _guard(
      () => _dio.get<dynamic>(
        '/chat/sessions',
        queryParameters: {'username': profile.username},
      ),
    );
    final list = _extractList(response.data, const ['sessions', 'items']);
    final sessions = <ChatSession>[];
    for (final item in list) {
      if (item is Map) {
        final session = _parseSessionSummary(_asMap(item));
        if (session.id.isNotEmpty) {
          sessions.add(session);
        }
      }
    }
    sessions.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return sessions;
  }

  Future<ParsedSession> getSession(
    String sessionId, {
    int page = 1,
    int pageSize = 1000,
  }) async {
    final response = await _guard(
      () => _dio.get<dynamic>(
        '/chat/sessions/$sessionId',
        queryParameters: {
          'page': page,
          'page_size': pageSize,
          'username': profile.username,
        },
      ),
    );
    dynamic body = response.data;
    if (body is List) {
      body = <String, dynamic>{'messages': body};
    }
    if (body is Map) {
      final bodyMap = _asMap(body);
      final rawList = _extractList(
        bodyMap,
        const ['messages', 'history', 'items', 'data'],
      );
      if (rawList.length > 80) {
        return Isolate.run(
          () => ChatHistoryParser.parseSession(
            bodyMap,
            fallbackSessionId: sessionId,
          ),
        );
      }
      return ChatHistoryParser.parseSession(
        bodyMap,
        fallbackSessionId: sessionId,
      );
    }
    return ParsedSession(
      session: ChatSession(
        id: sessionId,
        title: '未命名对话',
        updatedAt: DateTime.now(),
      ),
      messages: const [],
    );
  }

  Future<ChatSession?> createSession() async {
    try {
      final response = await _guard(
        () => _dio.get<dynamic>('/chat/sessions/new'),
      );
      final map = _extractMap(response.data);
      if (map == null) {
        return null;
      }
      return _parseSessionSummary(map);
    } on ApiException {
      return null;
    }
  }

  Future<void> renameSession(String sessionId, String displayName) async {
    await _guard(
      () => _dio.patch<dynamic>(
        '/chat/sessions/$sessionId',
        data: {'display_name': displayName},
      ),
    );
  }

  Future<void> deleteSession(String sessionId) async {
    await _guard(() => _dio.delete<dynamic>('/chat/sessions/$sessionId'));
  }

  Future<void> batchDeleteSessions(List<String> sessionIds) async {
    await _guard(
      () => _dio.post<dynamic>(
        '/chat/sessions/batch-delete',
        data: {'session_ids': sessionIds},
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Chat commands
  // ---------------------------------------------------------------------------

  /// Lists the `/` commands AstrBot and its plugins register for WebChat.
  Future<List<ChatCommand>> fetchChatCommands() async {
    final response = await _guard(() => _dio.get<dynamic>('/commands'));
    final list = _extractList(response.data, const ['items', 'commands']);
    final commands = <ChatCommand>[];
    for (final raw in list) {
      if (raw is! Map) {
        continue;
      }
      final command = ChatCommand.fromJson(_asMap(raw));
      if (command.name.isEmpty || !command.enabled) {
        continue;
      }
      commands.add(command);
    }
    commands.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return commands;
  }

  // ---------------------------------------------------------------------------
  // Configuration / personas / providers
  // ---------------------------------------------------------------------------

  /// Config management pages must call `/config-profiles` only.
  Future<List<ChatConfigProfile>> fetchManagedConfigProfiles() async {
    final response = await _guard(() => _dio.get<dynamic>('/config-profiles'));
    return _parseConfigProfiles(response.data);
  }

  Future<ConfigProfileDetail> fetchConfigProfileSchema() async {
    final response =
        await _guard(() => _dio.get<dynamic>('/config-profiles/schema'));
    return _parseConfigProfileDetail(response.data);
  }

  Future<ConfigProfileDetail> fetchConfigProfile(String configId) async {
    final response = await _guard(
      () => _dio.get<dynamic>(
        '/config-profiles/${Uri.encodeComponent(configId)}',
      ),
    );
    return _parseConfigProfileDetail(response.data);
  }

  /// PUT body is the full config object, not `{config: ...}`.
  Future<String> updateConfigProfile(
    String configId,
    Map<String, dynamic> config, {
    String? totpCode,
  }) async {
    final response = await _guard(
      () => _dio.put<dynamic>(
        '/config-profiles/${Uri.encodeComponent(configId)}',
        data: config,
        options: _stepUpOptions(totpCode),
      ),
    );
    final map = response.data;
    if (map is Map && map['message'] != null) {
      return map['message'].toString();
    }
    return '配置已保存';
  }

  Future<PluginConfigPayload> fetchPluginConfig(String pluginId) async {
    final response = await _guard(
      () => _dio.get<dynamic>(
        '/plugins/config',
        queryParameters: {'plugin_id': pluginId},
      ),
    );
    return PluginConfigPayload.fromResponse(response.data);
  }

  Future<PluginConfigPayload> fetchPluginConfigSchema(String pluginId) async {
    final response = await _guard(
      () => _dio.get<dynamic>(
        '/plugins/config/schema',
        queryParameters: {'plugin_id': pluginId},
      ),
    );
    return PluginConfigPayload.fromResponse(response.data);
  }

  /// Canonical plugin save. The server persists and hot-reloads; do not call
  /// reload afterwards.
  Future<String> savePluginConfig({
    required String pluginId,
    required Map<String, dynamic> config,
  }) async {
    try {
      final response = await _guard(
        () => _dio.put<dynamic>(
          '/plugins/config',
          data: {
            'plugin_id': pluginId,
            'config': config,
          },
        ),
      );
      final map = response.data;
      if (map is Map && map['message'] != null) {
        return map['message'].toString();
      }
      return '插件配置已保存';
    } on ApiException catch (error) {
      if (isReloadFailedMessage(error.message)) {
        throw PluginReloadFailedException(error.message);
      }
      rethrow;
    }
  }

  Future<String?> updatePluginLogLevel(String pluginId, String? level) async {
    final response = await _guard(
      () => _dio.put<dynamic>(
        '/plugins/${Uri.encodeComponent(pluginId)}/log-level',
        data: {'level': level},
      ),
    );
    final map = _extractMap(response.data);
    return map?['log_level']?.toString();
  }

  Future<List<ModelInfo>> fetchProviderSourceModels(String sourceId) async {
    final response = await _guard(
      () => _dio.get<dynamic>(
        '/provider-sources/${Uri.encodeComponent(sourceId)}/models',
      ),
    );
    final list = _extractList(response.data, const ['models', 'items']);
    final models = <ModelInfo>[];
    for (final item in list) {
      if (item is Map) {
        models.add(ModelInfo.fromJson(_asMap(item)));
      } else if (item is String) {
        models.add(ModelInfo(id: item, name: item));
      }
    }
    return models;
  }

  Options _stepUpOptions(String? totpCode) {
    final code = totpCode?.trim();
    if (code == null || code.isEmpty) {
      return Options();
    }
    return Options(
      headers: {'X-2FA-Code': code},
      extra: const {'skipAuthRefresh': true},
    );
  }

  List<ChatConfigProfile> _parseConfigProfiles(dynamic data) {
    final list = _extractList(
      data,
      const [
        'info_list',
        'configs',
        'config_profiles',
        'profiles',
        'items',
      ],
    );
    final profiles = <ChatConfigProfile>[];
    for (final item in list) {
      if (item is Map) {
        final profile = ChatConfigProfile.fromJson(_asMap(item));
        if (profile.name.isNotEmpty) {
          profiles.add(profile);
        }
      }
    }
    return profiles;
  }

  ConfigProfileDetail _parseConfigProfileDetail(dynamic data) {
    final map = _extractMap(data) ?? const <String, dynamic>{};
    final configRaw = map['config'];
    final metadataRaw = map['metadata'];
    return ConfigProfileDetail(
      config: configRaw is Map
          ? Map<String, dynamic>.from(configRaw)
          : const <String, dynamic>{},
      metadata: metadataRaw is Map
          ? Map<String, dynamic>.from(metadataRaw)
          : const <String, dynamic>{},
    );
  }

  /// Existing chat catalog still falls back to `/chat/configs`. New config
  /// pages must call [fetchManagedConfigProfiles] instead.
  Future<List<ChatConfigProfile>> fetchConfigProfiles() async {
    final candidates = _workingConfigPath != null
        ? [_workingConfigPath!]
        : const ['/config-profiles', '/chat/configs'];
    Object? lastError;
    for (final path in candidates) {
      try {
        final response = await _guard(() => _dio.get<dynamic>(path));
        final list = _extractList(
          response.data,
          const [
            'info_list',
            'configs',
            'config_profiles',
            'profiles',
            'items',
          ],
        );
        final profiles = <ChatConfigProfile>[];
        for (final item in list) {
          if (item is Map) {
            final map = _asMap(item);
            final profile = ChatConfigProfile.fromJson(map);
            if (profile.name.isNotEmpty) {
              profiles.add(profile);
            }
          }
        }
        if (profiles.isNotEmpty) {
          _workingConfigPath = path;
          return profiles;
        }
        // Some servers return a map keyed by config name.
        final map = _extractMap(response.data);
        if (map != null) {
          for (final entry in map.entries) {
            final value = entry.value;
            if (value is Map) {
              final profile = ChatConfigProfile.fromJson({
                ..._asMap(value),
                'name': value['name'] ?? entry.key,
              });
              profiles.add(profile);
            }
          }
        }
        if (profiles.isNotEmpty) {
          _workingConfigPath = path;
          return profiles;
        }
      } on ApiException catch (error) {
        lastError = error;
        if (error.isUnauthorized) {
          rethrow;
        }
      }
    }
    if (lastError is ApiException) {
      throw lastError;
    }
    return const [];
  }

  Future<List<PersonaInfo>> fetchPersonas() async {
    final response = await _guard(
      () => _dio.get<dynamic>(
        '/personas',
        queryParameters: {'scope': 'persona'},
      ),
    );
    final list = _extractList(response.data, const ['personas', 'items']);
    final personas = <PersonaInfo>[];
    for (final item in list) {
      if (item is Map) {
        final persona = PersonaInfo.fromJson(_asMap(item));
        if (persona.name.isNotEmpty) {
          personas.add(persona);
        }
      }
    }
    return personas;
  }

  /// Probes whether this instance exposes persona write endpoints.
  ///
  /// Uses the OpenAPI document first because FastAPI's unregistered `OPTIONS`
  /// handler reports only the first route's methods (for example `Allow: GET`
  /// with 405) even when POST exists. Falls back to `OPTIONS /personas`.
  /// Returns `true` when write routes are confirmed, `false` when the instance
  /// is demonstrably read-only, and `null` when capability is unknown.
  Future<bool?> probePersonaWriteSupport() {
    final cached = _cachedPersonaWriteSupport;
    if (cached != null) {
      return Future<bool?>.value(cached);
    }
    final pending = _personaWriteProbeInFlight;
    if (pending != null) {
      return pending;
    }
    late final Future<bool?> future;
    future = _probePersonaWriteSupportUncached().then((result) {
      if (result != null) {
        _cachedPersonaWriteSupport = result;
      }
      return result;
    }).whenComplete(() {
      if (identical(_personaWriteProbeInFlight, future)) {
        _personaWriteProbeInFlight = null;
      }
    });
    _personaWriteProbeInFlight = future;
    return future;
  }

  Future<bool?> _probePersonaWriteSupportUncached() async {
    final fromSchema = await _probePersonaWriteSupportFromOpenApi();
    if (fromSchema != null) {
      return fromSchema;
    }
    return _probePersonaWriteSupportFromOptions();
  }

  Future<bool?> _probePersonaWriteSupportFromOpenApi() async {
    try {
      final response = await _dio.get<dynamic>(
        '/openapi.json',
        options: Options(
          validateStatus: (status) => status != null && status != 401,
        ),
      );
      if (response.statusCode != 200) {
        return null;
      }
      final payload = response.data;
      if (payload is! Map) {
        return null;
      }
      final paths = payload['paths'];
      if (paths is! Map) {
        return null;
      }
      Map? collection;
      Map? byId;
      Map? item;
      for (final entry in paths.entries) {
        final path = entry.key.toString().replaceFirst(_trailingSlashesPattern, '');
        final value = entry.value;
        if (value is! Map) {
          continue;
        }
        if (path == '/api/v1/personas' || path == '/personas') {
          collection = value;
        } else if (path == '/api/v1/personas/by-id' ||
            path == '/personas/by-id') {
          byId = value;
        } else if (path == '/api/v1/personas/{persona_id}' ||
            path == '/personas/{persona_id}' ||
            path == '/api/v1/personas/{persona_id:path}' ||
            path == '/personas/{persona_id:path}') {
          item = value;
        }
      }
      if (collection == null) {
        return null;
      }
      bool hasMethod(Map pathItem, String method) => pathItem.keys.any(
            (key) => key.toString().toLowerCase() == method,
          );
      if (!hasMethod(collection, 'post')) {
        return false;
      }
      final canUpdate = (byId != null && hasMethod(byId, 'put')) ||
          (item != null && hasMethod(item, 'put'));
      final canDelete = (byId != null && hasMethod(byId, 'delete')) ||
          (item != null && hasMethod(item, 'delete'));
      return canUpdate && canDelete;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        throw _mapDio(error);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<bool?> _probePersonaWriteSupportFromOptions() async {
    try {
      final response = await _dio.request<dynamic>(
        '/personas',
        options: Options(
          method: 'OPTIONS',
          validateStatus: (status) => status != null && status != 401,
        ),
      );
      final allow = (response.headers['allow'] ?? const <String>[])
          .expand((value) => value.split(','))
          .map((method) => method.trim().toUpperCase())
          .where((method) => method.isNotEmpty)
          .toSet();
      if (allow.contains('POST')) {
        return true;
      }
      final status = response.statusCode;
      if (status == 403 || status == 404) {
        return false;
      }
      if (status == 200 && allow.isNotEmpty) {
        return false;
      }
      return null;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 401) {
        throw _mapDio(error);
      }
      if (status == 403 || status == 404) {
        return false;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> createPersona(PersonaDraft draft) async {
    await _guard(
      () => _dio.post<dynamic>('/personas', data: draft.toJson()),
    );
  }

  /// Updates a persona via the dashboard's `by-id` route, falling back to the
  /// path-addressed route on older gateways that do not expose `by-id`.
  Future<void> updatePersona(PersonaDraft draft) async {
    final body = draft.toJson();
    try {
      await _guard(
        () => _dio.put<dynamic>('/personas/by-id', data: body),
      );
    } on ApiException catch (error) {
      if (error.statusCode != 404 && error.statusCode != 405) {
        rethrow;
      }
      await _guard(
        () => _dio.put<dynamic>(
          '/personas/${Uri.encodeComponent(draft.personaId)}',
          data: body,
        ),
      );
    }
  }

  Future<void> deletePersona(String personaId) async {
    try {
      await _guard(
        () => _dio.delete<dynamic>(
          '/personas/by-id',
          queryParameters: {'persona_id': personaId},
        ),
      );
    } on ApiException catch (error) {
      if (error.statusCode != 404 && error.statusCode != 405) {
        rethrow;
      }
      await _guard(
        () => _dio.delete<dynamic>(
          '/personas/${Uri.encodeComponent(personaId)}',
        ),
      );
    }
  }

  /// Loads selectable tool options exposed by the dashboard's `/tools` API.
  Future<List<PersonaCapabilityOption>> fetchPersonaToolOptions() async {
    final response = await _guard(() => _dio.get<dynamic>('/tools'));
    final list = _extractList(response.data, const ['tools', 'items']);
    final options = <PersonaCapabilityOption>[];
    for (final raw in list.whereType<Map>()) {
      final map = _asMap(raw);
      final origin = map['origin']?.toString();
      if (origin != 'plugin' && origin != 'mcp') {
        continue;
      }
      final rawResource = map['resource'];
      if (rawResource is! Map) {
        continue;
      }
      final resource = _asMap(rawResource);
      final source = _nonEmptyString(resource['source']) ?? origin!;
      final sourceId = _nonEmptyString(resource['source_id']);
      final legacyName = (map['name'] ?? '').toString();
      final name = _nonEmptyString(resource['name']) ?? legacyName;
      if (name.isEmpty) {
        continue;
      }
      final label = _nonEmptyString(map['origin_display_name']) ??
          _nonEmptyString(map['origin_name']) ??
          (source == 'mcp' ? 'MCP' : '插件');
      options.add(
        PersonaCapabilityOption(
          kind: 'tool',
          name: name,
          legacyName: legacyName.isEmpty ? name : legacyName,
          key: _nonEmptyString(resource['key']) ??
              'tool:$source:${sourceId ?? ''}:$name',
          source: source,
          sourceId: sourceId,
          label: label,
          description: _nonEmptyString(map['description']),
          active: map['active'] != false,
        ),
      );
    }
    return options;
  }

  Future<List<PersonaCapabilityOption>> fetchPersonaSkillOptions() async {
    final skills = await fetchSkills();
    final options = <PersonaCapabilityOption>[];
    for (final skill in skills) {
      final source = skill.source;
      if (source == null || (source != 'local' && source != 'plugin')) {
        continue;
      }
      final name = _nonEmptyString(skill.resourceName) ?? skill.name;
      if (name.isEmpty) {
        continue;
      }
      final label = _nonEmptyString(skill.pluginDisplayName) ??
          _nonEmptyString(skill.pluginName) ??
          (source == 'local' ? '本地技能' : '插件');
      options.add(
        PersonaCapabilityOption(
          kind: 'skill',
          name: name,
          legacyName: skill.name,
          key: _nonEmptyString(skill.resourceKey) ??
              'skill:$source:${skill.sourceId ?? ''}:$name',
          source: source,
          sourceId: skill.sourceId,
          label: label,
          description: _nonEmptyString(skill.description),
          active: skill.enabled && skill.pluginActive,
        ),
      );
    }
    return options;
  }

  static String? _nonEmptyString(dynamic value) {
    if (value == null) {
      return null;
    }
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  Future<List<ProviderInfo>> fetchProviders() async {
    final response = await _guard(
      () => _dio.get<dynamic>('/providers'),
    );
    final list = _extractList(response.data, const ['providers', 'items']);
    final providers = <ProviderInfo>[];
    for (final item in list) {
      if (item is Map) {
        final provider = ProviderInfo.fromJson(_asMap(item));
        if (provider.name.isNotEmpty) {
          providers.add(provider);
        }
      }
    }
    return providers;
  }

  Future<List<ModelInfo>> fetchProviderModels(ProviderInfo provider) async {
    if (provider.models.isNotEmpty) {
      return provider.models;
    }
    final sourceId =
        provider.sourceId.trim().isEmpty ? provider.id : provider.sourceId;
    final response = await _guard(
      () => _dio.get<dynamic>(
        '/provider-sources/${Uri.encodeComponent(sourceId)}/models',
      ),
    );
    final list = _extractList(response.data, const ['models', 'items']);
    final models = <ModelInfo>[];
    for (final item in list) {
      if (item is Map) {
        models.add(
          ModelInfo.fromJson(
            _asMap(item),
            providerId: provider.id,
            providerName: provider.catalogLabel,
          ),
        );
      } else if (item is String) {
        models.add(
          ModelInfo(
            id: item,
            name: item,
            providerId: provider.id,
            providerName: provider.catalogLabel,
          ),
        );
      }
    }
    return models;
  }

  Future<void> applyPersona({
    required String personaId,
    String? conversationId,
    String? umo,
    String? profileId,
  }) async {
    if (conversationId != null && conversationId.isNotEmpty) {
      final resolved = await _resolveConversationTarget(conversationId);
      if (resolved == null) {
        throw ApiException(message: '当前会话尚未建立，请先发送一条消息后再切换人格。');
      }
      await _guard(
        () => _dio.patch<dynamic>(
          '/conversations/${resolved.cid}',
          queryParameters: {'user_id': resolved.userId},
          data: {'persona_id': personaId},
        ),
      );
      return;
    }
    if (umo != null && umo.isNotEmpty) {
      await _guard(
        () => _dio.post<dynamic>(
          '/sessions/rules',
          data: {
            'umo': umo,
            'rule_key': 'persona_id',
            'rule_value': personaId,
            if (profileId != null) 'profile_id': profileId,
          },
        ),
      );
      return;
    }
    throw ApiException(message: '当前会话尚未建立，请先发送一条消息后再切换人格。');
  }

  /// Maps a chat session id or conversation cid to the PATCH target.
  ///
  /// Live webchat embeds the session id inside conversation `user_id`
  /// (`…!{session_id}`). Brand-new sessions have no conversation row yet.
  /// Conversation lists are paginated, so scan pages until the target appears
  /// or the server repeats/empties a page.
  Future<({String cid, String userId})?> _resolveConversationTarget(
    String id,
  ) async {
    const pageSize = 100;
    final seen = <String>{};
    for (var page = 1; page <= 100; page++) {
      final response = await _guard(
        () => _dio.get<dynamic>(
          '/conversations',
          queryParameters: {'page': page, 'page_size': pageSize},
        ),
      );
      final list =
          _extractList(response.data, const ['conversations', 'items']);
      if (list.isEmpty) {
        break;
      }
      Map<String, dynamic>? bySession;
      for (final item in list) {
        if (item is! Map) {
          continue;
        }
        final map = _asMap(item);
        final cid = '${map['cid'] ?? map['id'] ?? ''}';
        final userId = '${map['user_id'] ?? ''}';
        if (cid == id) {
          return _conversationTarget(map);
        }
        if (bySession == null && userId.contains('!$id')) {
          bySession = map;
        }
      }
      if (bySession != null) {
        return _conversationTarget(bySession);
      }
      var newEntries = 0;
      for (final item in list) {
        if (item is! Map) {
          continue;
        }
        final map = _asMap(item);
        final key = '${map['cid'] ?? map['id'] ?? ''}|'
            '${map['user_id'] ?? ''}|'
            '${map['session_id'] ?? ''}|'
            '${map['title'] ?? ''}';
        if (seen.add(key)) {
          newEntries++;
        }
      }
      if (newEntries == 0) {
        break;
      }
    }
    return null;
  }

  ({String cid, String userId})? _conversationTarget(
    Map<String, dynamic> match,
  ) {
    final cid = '${match['cid'] ?? match['id'] ?? ''}';
    if (cid.isEmpty) {
      return null;
    }
    final matchedUserId = '${match['user_id'] ?? ''}';
    final userId = matchedUserId.isNotEmpty ? matchedUserId : profile.username;
    return (cid: cid, userId: userId);
  }

  // ---------------------------------------------------------------------------
  // Files
  // ---------------------------------------------------------------------------

  Future<AttachmentRef> uploadAttachment(
    String path, {
    String? filename,
    String? mimeType,
  }) async {
    final name = filename ?? path.split(Platform.pathSeparator).last;
    final multipart = await MultipartFile.fromFile(path, filename: name);
    final form = FormData.fromMap({'file': multipart});
    try {
      final response = await _guard(
        () => _dio.post<dynamic>(
          '/file',
          data: form,
          options: Options(contentType: 'multipart/form-data'),
        ),
      );
      return _parseAttachment(response.data, fallbackName: name, path: path);
    } on ApiException catch (error) {
      if (error.statusCode == 404 || error.statusCode == 405) {
        final response = await _guard(
          () => _dio.post<dynamic>(
            '/files',
            data: form,
            options: Options(contentType: 'multipart/form-data'),
          ),
        );
        return _parseAttachment(response.data, fallbackName: name, path: path);
      }
      rethrow;
    }
  }

  Future<Uint8List> downloadAttachment(String attachmentId) async {
    final response = await _guard(
      () => _dio.get<List<int>>(
        '/files/$attachmentId/content',
        options: Options(responseType: ResponseType.bytes),
      ),
    );
    final data = response.data;
    if (data is List<int>) {
      return Uint8List.fromList(data);
    }
    return Uint8List(0);
  }

  // ---------------------------------------------------------------------------
  // Ops panel
  // ---------------------------------------------------------------------------

  Future<List<BotInfo>> fetchBots() async {
    final response = await _guard(() => _dio.get<dynamic>('/bots'));
    final list = _extractList(response.data, const ['bots', 'items']);
    return list.whereType<Map>().map((raw) {
      final map = Map<String, dynamic>.from(raw);
      final status = (map['status'] ?? '').toString().toLowerCase();
      final name = map['name'] ??
          map['bot_name'] ??
          map['display_name'] ??
          map['type'] ??
          map['id'];
      return BotInfo(
        id: (map['id'] ?? map['bot_id'] ?? map['name'] ?? '').toString(),
        name: (name ?? 'Bot').toString(),
        platform:
            (map['platform'] ?? map['type'] ?? map['adapter'])?.toString(),
        enabled: (map['enabled'] ?? map['enable']) != false,
        online: map['online'] == true ||
            map['running'] == true ||
            status == 'online' ||
            status == 'running',
        messageCount: _intValue(map['message_count'] ?? map['today_messages']),
        lastOnlineText: map['last_online']?.toString(),
      );
    }).toList();
  }

  Future<List<McpServerInfo>> fetchMcpServers() async {
    final response = await _guard(() => _dio.get<dynamic>('/mcp/servers'));
    final list = _extractList(response.data, const ['servers', 'items']);
    return list.whereType<Map>().map((raw) {
      final map = Map<String, dynamic>.from(raw);
      final status = (map['status'] ?? '').toString().toLowerCase();
      final tools = map['tools'] ?? map['tool_count'];
      return McpServerInfo(
        name: (map['name'] ?? map['server_name'] ?? 'MCP').toString(),
        enabled: (map['enabled'] ?? map['active']) != false,
        online: map['online'] == true ||
            map['connected'] == true ||
            status == 'online' ||
            status == 'connected',
        toolCount: tools is List ? tools.length : _intValue(tools),
        statusText: (map['status'] ?? map['transport'])?.toString(),
        averageResponse: map['average_response']?.toString(),
        lastError: map['last_error']?.toString(),
      );
    }).toList();
  }

  Future<List<PluginInfo>> fetchPlugins() async {
    final response = await _guard(() => _dio.get<dynamic>('/plugins'));
    final list = _extractList(response.data, const ['plugins', 'items']);
    return list.whereType<Map>().map((raw) {
      final map = Map<String, dynamic>.from(raw);
      final displayName = map['display_name']?.toString().trim();
      final installSource = map['install_source'];
      final source = installSource is Map
          ? Map<String, dynamic>.from(installSource)
          : null;
      return PluginInfo(
        id: (map['id'] ?? map['plugin_id'] ?? map['name'] ?? '').toString(),
        name: displayName != null && displayName.isNotEmpty
            ? displayName
            : (map['name'] ?? map['plugin_name'] ?? 'Plugin').toString(),
        pluginName: map['name']?.toString(),
        version: map['version']?.toString(),
        enabled: (map['enabled'] ?? map['activated']) != false,
        failed: map['failed'] == true ||
            map['error'] != null ||
            (map['status'] ?? '').toString().toLowerCase() == 'failed',
        description: (map['description'] ?? map['desc'])?.toString(),
        repo: map['repo']?.toString(),
        author: map['author']?.toString(),
        rootDirName: map['root_dir_name']?.toString(),
        marketPluginId: source?['market_plugin_id']?.toString() ??
            map['marketplace_name']?.toString(),
        installMethod: source?['install_method']?.toString(),
        updatesEnabled: map['updates_enabled'] == true,
        updateDisabledReason: map['update_disabled_reason']?.toString(),
        installedAt: _date(map['installed_at']),
        logoUrl: _networkUrl(map['logo']),
        supportPlatforms: _stringList(map['support_platforms']),
        astrbotVersion: map['astrbot_version']?.toString(),
      );
    }).toList();
  }

  /// Downloads the market registry and parses it off the UI isolate.
  ///
  /// The production payload is ~3.6 MB, so JSON decoding must not run on the
  /// main isolate. The raw bytes are returned for the per-instance cache.
  Future<MarketFetch> fetchPluginMarket({
    bool forceRefresh = false,
    String? customRegistry,
  }) async {
    final Response<dynamic> response;
    try {
      response = await _dio
          .get<dynamic>(
            '/plugins/market',
            queryParameters: {
              'force_refresh': forceRefresh ? 'true' : 'false',
              if (customRegistry != null && customRegistry.trim().isNotEmpty)
                'custom_registry': customRegistry.trim(),
            },
            options: Options(
              responseType: ResponseType.bytes,
              receiveTimeout: const Duration(seconds: 90),
              sendTimeout: const Duration(seconds: 30),
            ),
          )
          .timeout(
            const Duration(seconds: 90),
            onTimeout: () => throw ApiException(
              message: '网络连接失败，请检查实例地址与网络状态。',
              isNetworkError: true,
            ),
          );
    } on DioException catch (error) {
      throw _mapDio(error);
    }
    final bytes = _bytesOf(response.data);
    final result = await MarketCatalog.parseAsync(bytes);
    final catalog = result.catalog;
    if (catalog == null) {
      throw ApiException(message: result.error ?? '获取插件市场失败。');
    }
    return MarketFetch(
      catalog: catalog,
      bytes: bytes,
      fetchedAt: DateTime.now(),
    );
  }

  /// Installs a market plugin on the instance.
  ///
  /// The server installs synchronously, so this call uses a 120 s timeout
  /// instead of the client-wide receive timeout.
  Future<void> installMarketPlugin(
    MarketPlugin plugin, {
    String? registryUrl,
  }) async {
    final repository = plugin.repo?.trim();
    if (repository == null || repository.isEmpty) {
      throw ApiException(message: '该插件没有可用的仓库地址，暂时无法安装。');
    }
    await _guard(
      () => _dio.post<dynamic>(
        '/plugins/install/github',
        data: {
          'repository': repository,
          'download_url': plugin.downloadUrl ?? '',
          'market_plugin_id': plugin.key,
          'install_method': 'market',
          if (registryUrl != null && registryUrl.trim().isNotEmpty)
            'registry_url': registryUrl.trim(),
        },
        options: _longWriteOptions,
      ),
    );
  }

  Future<void> updatePlugin(String pluginName) async {
    await _guard(
      () => _dio.post<dynamic>(
        '/plugins/${Uri.encodeComponent(pluginName)}/update',
        options: _longWriteOptions,
      ),
    );
  }

  Future<void> uninstallPlugin(
    String pluginName, {
    bool deleteConfig = false,
    bool deleteData = false,
  }) async {
    await _guard(
      () => _dio.delete<dynamic>(
        '/plugins/${Uri.encodeComponent(pluginName)}',
        data: {
          'delete_config': deleteConfig,
          'delete_data': deleteData,
        },
      ),
    );
  }

  Future<String?> fetchPluginReadme(String pluginName) =>
      _fetchPluginText(pluginName, 'readme');

  Future<String?> fetchPluginChangelog(String pluginName) =>
      _fetchPluginText(pluginName, 'changelog');

  Future<String?> _fetchPluginText(String pluginName, String kind) async {
    final response = await _guard(
      () => _dio.get<dynamic>(
        '/plugins/${Uri.encodeComponent(pluginName)}/$kind',
      ),
    );
    final map = _extractMap(response.data);
    if (map == null) {
      return null;
    }
    for (final key in ['content', 'markdown', 'text', kind]) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) {
        return value;
      }
    }
    return null;
  }

  static Options get _longWriteOptions => Options(
        sendTimeout: const Duration(seconds: 120),
        receiveTimeout: const Duration(seconds: 120),
      );

  static Uint8List _bytesOf(dynamic data) {
    if (data is Uint8List) {
      return data;
    }
    if (data is List<int>) {
      return Uint8List.fromList(data);
    }
    if (data is String) {
      return Uint8List.fromList(utf8.encode(data));
    }
    if (data is Map) {
      return Uint8List.fromList(utf8.encode(jsonEncode(data)));
    }
    throw ApiException(message: '插件市场数据格式异常，请稍后重试。');
  }

  static String? _networkUrl(dynamic value) {
    final text = value?.toString().trim();
    if (text == null || text.isEmpty) {
      return null;
    }
    return text.startsWith('http') || text.startsWith('/') ? text : null;
  }

  static List<String> _stringList(dynamic value) {
    if (value is! List) {
      return const [];
    }
    return [
      for (final item in value)
        if (item?.toString().trim().isNotEmpty == true) item.toString().trim(),
    ];
  }

  Future<List<SkillInfo>> fetchSkills() async {
    final response = await _guard(() => _dio.get<dynamic>('/skills'));
    final list = _extractList(response.data, const ['skills', 'items']);
    return list.whereType<Map>().map((raw) {
      final map = Map<String, dynamic>.from(raw);
      final resource = map['resource'] is Map
          ? Map<String, dynamic>.from(map['resource'] as Map)
          : const <String, dynamic>{};
      return SkillInfo(
        name: (map['name'] ?? map['skill_name'] ?? 'Skill').toString(),
        enabled: (map['enabled'] ?? map['active']) != false,
        description: (map['description'] ?? map['desc'])?.toString(),
        source: (resource['source'] ?? map['source'])?.toString(),
        sourceId:
            (resource['source_id'] ?? map['plugin_id'] ?? map['source_id'])
                ?.toString(),
        resourceName: (resource['name'] ?? map['resource_name'])?.toString(),
        resourceKey: (resource['key'] ?? map['resource_key'])?.toString(),
        sourceType: map['source_type']?.toString(),
        sourceLabel: map['source_label']?.toString(),
        pluginName: map['plugin_name']?.toString(),
        pluginDisplayName: map['plugin_display_name']?.toString(),
        pluginActive: map['plugin_active'] != false,
      );
    }).toList();
  }

  Future<List<ImBotInfo>> fetchImBots() async {
    final response = await _guard(() => _dio.get<dynamic>('/im/bots'));
    final list =
        _extractList(response.data, const ['bots', 'items', 'bot_ids']);
    final bots = <ImBotInfo>[];
    for (final raw in list) {
      if (raw is String) {
        if (raw.isNotEmpty) {
          bots.add(ImBotInfo(id: raw, name: raw));
        }
        continue;
      }
      if (raw is Map) {
        final map = Map<String, dynamic>.from(raw);
        bots.add(
          ImBotInfo(
            id: (map['id'] ?? map['bot_id'] ?? map['umo'] ?? '').toString(),
            name: (map['name'] ?? map['bot_name'] ?? map['id'] ?? 'IM Bot')
                .toString(),
            platform: (map['platform'] ?? map['type'])?.toString(),
            enabled: (map['enabled'] ?? map['enable']) != false,
          ),
        );
      }
    }
    return bots;
  }

  Future<Map<String, dynamic>> fetchBotStats() async {
    final response = await _guard(() => _dio.get<dynamic>('/bots/stats'));
    return _extractMap(response.data) ?? const {};
  }

  Future<void> setBotEnabled(String botId, bool enabled) async {
    await _guard(
      () => _dio.patch<dynamic>(
        '/bots/$botId/enabled',
        data: {'enabled': enabled},
      ),
    );
  }

  Future<void> testBot(String botId) async {
    await _guard(() => _dio.post<dynamic>('/bots/$botId/test'));
  }

  Future<void> setMcpEnabled(String serverName, bool enabled) async {
    await _guard(
      () => _dio.patch<dynamic>(
        '/mcp/servers/$serverName/enabled',
        data: {'enabled': enabled},
      ),
    );
  }

  Future<void> testMcp(String serverName) async {
    await _guard(
      () => _dio.post<dynamic>('/mcp/servers/$serverName/test'),
    );
  }

  Future<void> setPluginEnabled(String pluginId, bool enabled) async {
    await _guard(
      () => _dio.patch<dynamic>(
        '/plugins/$pluginId/enabled',
        data: {'enabled': enabled},
      ),
    );
  }

  Future<void> reloadPlugin(String pluginId) async {
    await _guard(
      () => _dio.post<dynamic>('/plugins/$pluginId/reload'),
    );
  }

  Future<void> setSkillEnabled(String skillName, bool enabled) async {
    await _guard(
      () => _dio.patch<dynamic>(
        '/skills/$skillName',
        data: {'enabled': enabled, 'active': enabled},
      ),
    );
  }

  Future<void> sendImMessage({
    required String umo,
    required String message,
    String type = 'text',
  }) async {
    await _guard(
      () => _dio.post<dynamic>(
        '/im/messages',
        data: {'umo': umo, 'message': message, 'type': type},
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Streams
  // ---------------------------------------------------------------------------

  Stream<ChatStreamEvent> _postStream(
    String path,
    Map<String, dynamic> body, {
    CancelToken? cancelToken,
  }) async* {
    Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        path,
        data: body,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: {'Accept': 'text/event-stream'},
          receiveTimeout: const Duration(minutes: 10),
        ),
      );
    } on DioException catch (error) {
      final bodyText = await _readErrorBody(error.response?.data);
      if (bodyText != null) {
        throw ApiException.fromStatus(error.response?.statusCode, bodyText);
      }
      throw _mapDio(error);
    }
    final data = response.data;
    if (data is! ResponseBody) {
      throw ApiException(message: '服务器未返回流式响应。');
    }
    yield* SseParser.parse(data.stream).map(ChatStreamEventMapper.fromSse);
  }

  Stream<ChatStreamEvent> _getStream(
    String path, {
    CancelToken? cancelToken,
  }) async* {
    Response<dynamic> response;
    try {
      response = await _dio.get<dynamic>(
        path,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: {'Accept': 'text/event-stream'},
          receiveTimeout: const Duration(minutes: 10),
        ),
      );
    } on DioException catch (error) {
      final bodyText = await _readErrorBody(error.response?.data);
      if (bodyText != null) {
        throw ApiException.fromStatus(error.response?.statusCode, bodyText);
      }
      throw _mapDio(error);
    }
    final data = response.data;
    if (data is! ResponseBody) {
      throw ApiException(message: '服务器未返回流式响应。');
    }
    yield* SseParser.parse(data.stream).map(ChatStreamEventMapper.fromSse);
  }

  // ---------------------------------------------------------------------------
  // Plumbing
  // ---------------------------------------------------------------------------

  Future<Response<T>> _guard<T>(Future<Response<T>> Function() request) async {
    try {
      final response = await request();
      final message = errorMessageFromPayload(response.data);
      if (message != null) {
        throw ApiException(message: message, statusCode: response.statusCode);
      }
      return response;
    } on DioException catch (error) {
      throw _mapDio(error);
    }
  }

  /// AstrBot reports business errors with HTTP 200 and a `status: error`
  /// envelope, so HTTP status alone cannot distinguish success from failure.
  static String? errorMessageFromPayload(dynamic data) {
    if (data is! Map) {
      return null;
    }
    final status = data['status']?.toString().toLowerCase();
    final success = data['success'];
    if (status != 'error' && success != false) {
      return null;
    }
    final message = data['message'] ?? data['error'] ?? data['detail'];
    if (message is Map) {
      return (message['message'] ?? message['detail'] ?? '请求失败').toString();
    }
    return message?.toString() ?? '请求失败';
  }

  ApiException _mapDio(DioException error) {
    if (error.type == DioExceptionType.cancel) {
      return ApiException(message: '已停止生成。');
    }
    final authError = error.error;
    if (authError is AuthException) {
      return ApiException(
        message: authError.message,
        statusCode:
            authError.statusCode ?? (authError.requiresLogin ? 401 : null),
        isNetworkError: authError.isNetworkError,
        isTlsError: authError.isTlsError,
      );
    }
    if (error.type == DioExceptionType.badCertificate ||
        error.error is HandshakeException) {
      return ApiException(
        message: 'TLS 证书校验失败。若为自签名证书，请重新确认指纹。',
        isTlsError: true,
        host: profile.host,
      );
    }
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.connectionError) {
      return ApiException(
        message: '网络连接失败，请检查实例地址与网络状态。',
        isNetworkError: true,
      );
    }
    final response = error.response;
    if (response != null) {
      final mapped =
          ApiException.fromStatus(response.statusCode, response.data);
      final totp = mapped.totpRequired ||
          ApiException.parseEnvelopeData(response.data)?['totp_required'] ==
              true ||
          AstrBotAuthService.dataMap(response.data)?['totp_required'] == true;
      if (totp && !mapped.totpRequired) {
        return ApiException(
          message: mapped.message,
          statusCode: mapped.statusCode,
          totpRequired: true,
        );
      }
      return mapped;
    }
    return ApiException(
      message: error.message ?? '请求失败',
      isNetworkError: true,
    );
  }

  static Future<String?> _readErrorBody(dynamic data) async {
    try {
      if (data is ResponseBody) {
        final bytes = await data.stream.toList();
        final flattened = <int>[];
        for (final chunk in bytes) {
          flattened.addAll(chunk);
        }
        final text = utf8.decode(flattened, allowMalformed: true);
        return text.trim().isEmpty ? null : text;
      }
      if (data is String) {
        return data;
      }
      if (data is List<int>) {
        return utf8.decode(data, allowMalformed: true);
      }
      if (data is Map || data is List) {
        return jsonEncode(data);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  ChatSession _parseSessionSummary(Map<String, dynamic> map) {
    final id = (map['id'] ?? map['session_id'] ?? map['conversation_id'] ?? '')
        .toString();
    final title = (map['display_name'] ??
            map['title'] ??
            map['name'] ??
            map['summary'] ??
            '未命名对话')
        .toString();
    final preview = (map['preview'] ??
            map['last_message'] ??
            map['last_message_preview'] ??
            map['description'] ??
            '')
        .toString();
    return ChatSession(
      id: id,
      title: title,
      preview: preview,
      modelName: (map['model'] ?? map['model_name'] ?? map['display_model'])
          ?.toString(),
      updatedAt: _date(map['updated_at'] ??
              map['updatedAt'] ??
              map['last_message_at'] ??
              map['created_at']) ??
          DateTime.now(),
      createdAt: _date(map['created_at'] ?? map['createdAt']),
      messageCount:
          _intValue(map['message_count'] ?? map['messages_count']) ?? 0,
    );
  }

  AttachmentRef _parseAttachment(
    dynamic body, {
    required String fallbackName,
    required String path,
  }) {
    final map = _extractMap(body) ?? const <String, dynamic>{};
    final nested = map['file'] ?? map['attachment'];
    final source =
        nested is Map ? {...map, ...Map<String, dynamic>.from(nested)} : map;
    final id = (source['id'] ??
            source['attachment_id'] ??
            source['file_id'] ??
            source['name'] ??
            fallbackName)
        .toString();
    return AttachmentRef(
      id: id,
      name: (source['name'] ?? source['filename'] ?? fallbackName).toString(),
      mimeType: (source['mime_type'] ?? source['content_type'])?.toString(),
      localPath: path,
      remoteUrl: (source['url'] ?? source['download_url'])?.toString(),
      size: _intValue(source['size'] ?? source['file_size']),
    );
  }

  static List<dynamic> _extractList(dynamic body, List<String> keys) {
    dynamic current = body;
    for (var depth = 0; depth < 5; depth++) {
      if (current is List) {
        return current;
      }
      if (current is! Map) {
        return const [];
      }
      for (final key in keys) {
        final value = current[key];
        if (value is List) {
          return value;
        }
      }
      for (final key in const ['data', 'items', 'results', 'list', 'records']) {
        final value = current[key];
        if (value is List) {
          return value;
        }
      }
      final next = current['data'] ?? current['result'];
      if (next == null || identical(next, current)) {
        return const [];
      }
      current = next;
    }
    return const [];
  }

  static Map<String, dynamic>? _extractMap(dynamic body) {
    dynamic current = body;
    for (var depth = 0; depth < 5; depth++) {
      if (current is Map) {
        final map = _asMap(current);
        final data = map['data'];
        if (data is Map && !map.containsKey('id') && !map.containsKey('name')) {
          current = data;
          continue;
        }
        return map;
      }
      if (current is List) {
        return null;
      }
      return null;
    }
    return null;
  }

  static DateTime? _date(dynamic value) {
    if (value is String) {
      return DateTime.tryParse(value);
    }
    if (value is num) {
      final milliseconds = value > 1000000000000 ? value : value * 1000;
      return DateTime.fromMillisecondsSinceEpoch(milliseconds.toInt());
    }
    return null;
  }

  static int? _intValue(dynamic value) {
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value);
    }
    return null;
  }
}

/// Injects the dashboard JWT and transparently re-logs in once when the
/// server rejects it.
class _AuthInterceptor extends Interceptor {
  _AuthInterceptor(this._client, this._provider);

  static const _retryKey = 'astrbot_auth_retried';

  final AstrBotApiClient _client;
  final AccessTokenProvider _provider;

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) {
    _authorize(options, handler);
  }

  Future<void> _authorize(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    // The retry path already installed a freshly refreshed token.
    if (options.extra[_retryKey] == true) {
      handler.next(options);
      return;
    }
    try {
      final token = await _provider.accessToken();
      options.headers['Authorization'] = 'Bearer $token';
      handler.next(options);
    } on AuthException catch (error) {
      handler.reject(
        DioException(
          requestOptions: options,
          error: error,
          message: error.message,
          type: DioExceptionType.unknown,
        ),
        true,
      );
    } catch (error) {
      handler.reject(
        DioException(
          requestOptions: options,
          error: error,
          message: error.toString(),
          type: DioExceptionType.unknown,
        ),
        true,
      );
    }
  }

  @override
  void onError(DioException error, ErrorInterceptorHandler handler) {
    _retryAfterUnauthorized(error, handler);
  }

  Future<void> _retryAfterUnauthorized(
    DioException error,
    ErrorInterceptorHandler handler,
  ) async {
    final isUnauthorized = error.response?.statusCode == 401;
    final alreadyRetried = error.requestOptions.extra[_retryKey] == true;
    final has2faHeader = error.requestOptions.headers.keys.any(
      (key) => key.toLowerCase() == 'x-2fa-code',
    );
    final skipRefresh =
        error.requestOptions.extra['skipAuthRefresh'] == true || has2faHeader;
    final totpRequired = ApiException.totpRequiredFromBody(
          error.response?.data,
        ) ||
        AstrBotAuthService.dataMap(error.response?.data)?['totp_required'] ==
            true;
    if (!isUnauthorized || alreadyRetried || skipRefresh || totpRequired) {
      handler.next(error);
      return;
    }

    try {
      final token = await _provider.accessToken(forceRefresh: true);
      final options = error.requestOptions;
      options.headers['Authorization'] = 'Bearer $token';
      options.extra[_retryKey] = true;
      final response = await _client._dio.fetch<dynamic>(options);
      handler.resolve(response);
    } on AuthException catch (authError) {
      handler.reject(
        DioException(
          requestOptions: error.requestOptions,
          response: error.response,
          error: authError,
          message: authError.message,
          type: error.type,
        ),
      );
    } catch (_) {
      handler.next(error);
    }
  }
}
