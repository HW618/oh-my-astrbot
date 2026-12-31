import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:oh_my_astrbot/features/config_manager/domain/config_draft.dart';
import 'package:oh_my_astrbot/features/config_manager/domain/config_json.dart';
import 'package:oh_my_astrbot/features/config_manager/domain/plugin_config_draft.dart';
import 'package:oh_my_astrbot/features/config_manager/presentation/config_nav.dart';
import 'package:oh_my_astrbot/features/config_manager/presentation/schema_form.dart';

class _TokenProvider implements AccessTokenProvider {
  int refreshCalls = 0;

  @override
  Future<String> accessToken({bool forceRefresh = false}) async {
    if (forceRefresh) {
      refreshCalls += 1;
    }
    return forceRefresh ? 'fresh' : 'token';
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

Map<String, dynamic> _fixture(String name) => jsonDecode(
      File('test/fixtures/sanitized/$name').readAsStringSync(),
    ) as Map<String, dynamic>;

void main() {
  const profile = ServerProfile(
    id: 'p1',
    name: 'Home',
    baseUrl: 'http://127.0.0.1:6185',
    username: 'admin',
  );

  AstrBotApiClient clientWith(_TokenProvider tokens, _FakeAdapter adapter) {
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = adapter;
    return AstrBotApiClient(
      profile: profile,
      tokenProvider: tokens,
      dio: dio,
    );
  }

  test('AI selectors come from ai_group dotted paths and skip follow_up_mode',
      () {
    final schema = _fixture('config_profile_schema.json')['data'] as Map;
    final metadata = Map<String, dynamic>.from(schema['metadata'] as Map);
    final selectors = collectAiGroupSelectors(metadata);
    expect(selectors, contains('provider_settings.enable'));
    expect(selectors, contains('agent.runtime'));
    expect(selectors, contains('agent.config.model.provider_id'));
    expect(selectors, isNot(contains('agent.config.misc.follow_up_mode')));
    expect(selectors, isNot(contains('dashboard.username')));
    final fields = fieldsFromAiMetadata(metadata);
    expect(fields.any((field) => field.path.contains('temperature')), isFalse);
    final provider = fields.singleWhere(
      (field) => field.path == 'agent.config.model.provider_id',
    );
    expect(provider.special, 'select_provider');
    expect(provider.readOnly, isFalse);
  });

  test('dict and object schema fields stay read-only', () {
    final fields = fieldsFromPluginMetadata({
      'extra': {'type': 'dict', 'description': '扩展'},
      'nested': {'type': 'object', 'description': '对象'},
    });
    expect(fields.every((field) => field.readOnly), isTrue);
  });

  test('full-config PUT keeps non-AI fields and original secrets', () {
    final current = Map<String, dynamic>.from(
      (_fixture('config_profile_detail.json')['data'] as Map)['config'] as Map,
    );
    final schemaData = _fixture('config_profile_schema.json')['data'] as Map;
    final draft = ConfigDraft.fromLoaded(
      configId: 'default',
      currentConfig: current,
      schema: ConfigSchemaSnapshot(
        config: Map<String, dynamic>.from(schemaData['config'] as Map),
        metadata: Map<String, dynamic>.from(schemaData['metadata'] as Map),
      ),
    );
    writeDotted(draft.draftConfig, 'provider_settings.enable', false);
    writeDotted(
      draft.draftConfig,
      'provider_settings.websearch_tavily_key',
      ['********'],
    );
    draft.recomputeDirty();
    final payload = draft.payloadForSave();
    expect(payload.containsKey('config'), isFalse);
    expect(payload['provider_sources'], current['provider_sources']);
    expect(payload['platform'], current['platform']);
    expect(payload['dashboard'], current['dashboard']);
    expect(
      readDotted(payload, 'provider_settings.websearch_tavily_key'),
      ['tvly-REDACTED'],
    );
    expect(readDotted(payload, 'provider_settings.enable'), isFalse);
    expect(
      readDotted(payload, 'agent.config.misc.follow_up_mode'),
      'steer',
    );
  });

  test(
      'runtime cancel leaves draft unchanged; confirm applies runtime_defaults',
      () {
    final current = Map<String, dynamic>.from(
      (_fixture('config_profile_detail.json')['data'] as Map)['config'] as Map,
    );
    final schemaData = _fixture('config_profile_schema.json')['data'] as Map;
    final draft = ConfigDraft.fromLoaded(
      configId: 'default',
      currentConfig: current,
      schema: ConfigSchemaSnapshot(
        config: Map<String, dynamic>.from(schemaData['config'] as Map),
        metadata: Map<String, dynamic>.from(schemaData['metadata'] as Map),
      ),
    );
    final before = deepCopyConfig(draft.draftConfig);
    expect(readDotted(draft.draftConfig, 'agent.runtime'), 'astrbot');
    expect(draft.draftConfig, before);

    final defaults = runtimeDefaultsFor(draft.schema, 'dify');
    expect(defaults, isA<Map>());
    writeDotted(draft.draftConfig, 'agent.runtime', 'dify');
    writeDotted(
      draft.draftConfig,
      'agent.config',
      Map<String, dynamic>.from(defaults as Map),
    );
    expect(readDotted(draft.draftConfig, 'agent.runtime'), 'dify');
    expect(readDotted(draft.draftConfig, 'agent.config.timeout'), 60);
    expect(readDotted(before, 'agent.runtime'), 'astrbot');
  });

  test('managed config pages call /config-profiles only and PUT full object',
      () async {
    final tokens = _TokenProvider();
    late Object? putBody;
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/config-profiles') {
        return _json(200, {
          'status': 'ok',
          'data': {
            'info_list': [
              {
                'id': 'default',
                'name': 'Default',
                'path': 'data/cmd_config.json'
              },
            ],
          },
        });
      }
      if (options.path == '/config-profiles/schema') {
        return _json(200, _fixture('config_profile_schema.json'));
      }
      if (options.path == '/config-profiles/default' &&
          options.method == 'GET') {
        return _json(200, _fixture('config_profile_detail.json'));
      }
      if (options.path == '/config-profiles/default' &&
          options.method == 'PUT') {
        putBody = options.data;
        return _json(200, {'status': 'ok', 'message': 'saved', 'data': {}});
      }
      fail('unexpected ${options.method} ${options.path}');
    });
    final client = clientWith(tokens, adapter);
    final profiles = await client.fetchManagedConfigProfiles();
    expect(profiles.single.path, 'data/cmd_config.json');
    final detail = await client.fetchConfigProfile('default');
    await client.updateConfigProfile('default', detail.config);
    expect(putBody, isA<Map>());
    expect((putBody as Map).containsKey('config'), isFalse);
    expect((putBody as Map)['dashboard'], isNotNull);
    expect(
      adapter.requests.any((request) => request.path == '/chat/configs'),
      isFalse,
    );
  });

  test('plugin save uses canonical PUT /plugins/config and reload-failed type',
      () async {
    final tokens = _TokenProvider();
    Object? putBody;
    var reloadCalls = 0;
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/plugins/config' && options.method == 'GET') {
        expect(options.queryParameters['plugin_id'], 'astrbot_plugin_demo');
        return _json(200, _fixture('plugin_config.json'));
      }
      if (options.path == '/plugins/config/schema') {
        return _json(200, _fixture('plugin_config.json'));
      }
      if (options.path == '/plugins/config' && options.method == 'PUT') {
        putBody = options.data;
        return _json(400, {
          'status': 'error',
          'message': '插件 astrbot_plugin_demo 配置已保存，但重载失败: boom',
        });
      }
      if (options.path.contains('/reload')) {
        reloadCalls += 1;
      }
      if (options.path.endsWith('/log-level')) {
        return _json(500, {'status': 'error', 'message': 'log failed'});
      }
      fail('unexpected ${options.method} ${options.path}');
    });
    final client = clientWith(tokens, adapter);
    final payload = await client.fetchPluginConfig('astrbot_plugin_demo');
    expect(payload.hasConfigurableItems, isTrue);
    await expectLater(
      client.savePluginConfig(
        pluginId: 'astrbot_plugin_demo',
        config: payload.config!,
      ),
      throwsA(isA<PluginReloadFailedException>()),
    );
    expect(putBody, {
      'plugin_id': 'astrbot_plugin_demo',
      'config': payload.config,
    });
    expect(reloadCalls, 0);
    await expectLater(
      client.updatePluginLogLevel('astrbot_plugin_demo', 'DEBUG'),
      throwsA(isA<ApiException>()),
    );
  });

  test('empty plugin metadata is an empty state', () {
    expect(
      pluginHasConfigurableItems(metadata: null, config: null),
      isFalse,
    );
    final fields = fieldsFromPluginMetadata({
      'payload': {'type': 'file', 'description': '配置文件'},
    });
    expect(fields.single.readOnly, isTrue);
    expect(fields.single.type, 'file');
  });

  test(
      'totp_required 401 does not silent-refresh; 2FA retry skip stays skipped',
      () async {
    final tokens = _TokenProvider();
    var hits = 0;
    final adapter = _FakeAdapter((options) async {
      hits += 1;
      if (options.headers['X-2FA-Code'] == '123456') {
        return _json(401, {
          'status': 'error',
          'message': '验证码错误',
        });
      }
      return _json(401, {
        'status': 'error',
        'message': 'need totp',
        'data': {'totp_required': true},
      });
    });
    final client = clientWith(tokens, adapter);
    try {
      await client.updateConfigProfile('default', {'agent': {}});
      fail('expected totp challenge');
    } on ApiException catch (error) {
      expect(error.totpRequired, isTrue);
    }
    expect(tokens.refreshCalls, 0);

    try {
      await client.updateConfigProfile(
        'default',
        {'agent': {}},
        totpCode: '123456',
      );
      fail('expected wrong-code 401');
    } on ApiException catch (error) {
      expect(error.isUnauthorized, isTrue);
    }
    expect(tokens.refreshCalls, 0);
    expect(hits, 2);
  });

  test('ordinary AI save 401 without totp_required still refreshes', () async {
    final tokens = _TokenProvider();
    final adapter = _FakeAdapter((options) async {
      if (options.headers['Authorization'] == 'Bearer token') {
        return _json(401, {'status': 'error', 'message': 'expired'});
      }
      return _json(200, {'status': 'ok', 'message': 'saved', 'data': {}});
    });
    final message = await clientWith(tokens, adapter)
        .updateConfigProfile('default', {'agent': {}});
    expect(message, 'saved');
    expect(tokens.refreshCalls, 1);
  });

  test('config return paths follow the source page', () {
    expect(configReturnPath('config-manager'), '/config-manager');
    expect(configReturnPath('settings'), '/settings');
    expect(configReturnPath('ops'), '/ops?tab=plugin');
  });

  test('ChatConfigProfile exposes path from info_list', () {
    final profile = ChatConfigProfile.fromJson({
      'id': 'abc',
      'name': 'Coding',
      'path': 'abconf_abc.json',
    });
    expect(profile.path, 'abconf_abc.json');
  });
}
