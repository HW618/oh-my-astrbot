import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/chat/domain/queued_prompt.dart';
import 'package:oh_my_astrbot/features/config_manager/domain/config_draft.dart';
import 'package:oh_my_astrbot/features/config_manager/domain/config_json.dart';
import 'package:oh_my_astrbot/features/persona_model/application/model_catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TokenProvider implements AccessTokenProvider {
  int refreshCalls = 0;

  @override
  Future<String> accessToken({bool forceRefresh = false}) async {
    if (forceRefresh) {
      refreshCalls += 1;
    }
    return 'token';
  }
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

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

ResponseBody _sse(String payload) => ResponseBody.fromString(
      payload,
      200,
      headers: {
        Headers.contentTypeHeader: ['text/event-stream'],
      },
    );

const _profile = ServerProfile(
  id: 'p1',
  name: 'Home',
  baseUrl: 'http://127.0.0.1:6185',
  username: 'admin',
);

AstrBotApiClient _client(_FakeAdapter adapter, {_TokenProvider? tokens}) {
  final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
  dio.httpClientAdapter = adapter;
  return AstrBotApiClient(
    profile: _profile,
    tokenProvider: tokens ?? _TokenProvider(),
    dio: dio,
  );
}

Future<AppBootstrap> _bootstrap() async {
  SharedPreferences.setMockInitialValues({
    'astrbot_profiles_v1': jsonEncode([_profile.toJson()]),
    'astrbot_active_profile_v1': 'p1',
  });
  return AppBootstrap.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('writeConfigs does not mark cached models fresh', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    ChatConfigCatalogCache.debugReset();
    ChatConfigCatalogCache.bind(prefs);
    addTearDown(ChatConfigCatalogCache.debugReset);

    ChatConfigCatalogCache.writeModelsKeepingStamp(
      'p1',
      const [ModelInfo(id: 'm1', name: 'M1', providerId: 'prov')],
      fetchedAt: DateTime.now().subtract(const Duration(minutes: 30)),
    );
    expect(ChatConfigCatalogCache.areModelsFresh('p1'), isFalse);

    ChatConfigCatalogCache.writeConfigs(
      'p1',
      const [ChatConfigProfile(id: 'default', name: 'Default')],
    );
    expect(ChatConfigCatalogCache.areConfigsFresh('p1'), isTrue);
    expect(ChatConfigCatalogCache.areModelsFresh('p1'), isFalse);
  });

  test('all sources failing returns failed status even with previous cache',
      () async {
    final adapter = _FakeAdapter((options) async {
      if (options.path.contains('/provider-sources/')) {
        return _json(500, {'status': 'error', 'message': 'boom'});
      }
      return _json(200, {'status': 'ok', 'data': {}});
    });
    final result = await loadProviderModelsDetailed(
      _client(adapter),
      providers: const [
        ProviderInfo(id: 'p1', name: 'P1', sourceId: 's1'),
      ],
      previousBySource: const {
        'src:s1': [ModelInfo(id: 'old', name: 'Old')],
        'src:removed': [ModelInfo(id: 'gone', name: 'Gone')],
      },
    );
    expect(result.status, ModelRefreshStatus.failed);
    expect(result.modelsBySource.containsKey('src:removed'), isFalse);
    expect(result.modelsBySource['src:s1']?.single.id, 'old');
  });

  test('ModelCatalogController calls /providers once when it fails', () async {
    final bootstrap = await _bootstrap();
    ChatConfigCatalogCache.debugReset();
    ChatConfigCatalogCache.bind(bootstrap.preferences);
    addTearDown(ChatConfigCatalogCache.debugReset);

    var providerCalls = 0;
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/providers') {
        providerCalls += 1;
        return _json(500, {'status': 'error', 'message': 'down'});
      }
      return _json(200, {'status': 'ok', 'data': {}});
    });
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => _client(adapter)),
      ],
    );
    addTearDown(container.dispose);

    final result = await container
        .read(modelCatalogProvider.notifier)
        .refresh(bypassTtl: true);
    expect(result.status, ModelRefreshStatus.failed);
    expect(providerCalls, 1);
  });

  test('fetchProviderSourceModels URL-encodes sourceId', () async {
    String? requestedPath;
    final adapter = _FakeAdapter((options) async {
      requestedPath = options.path;
      return _json(200, {
        'status': 'ok',
        'data': {'models': []},
      });
    });
    await _client(adapter).fetchProviderSourceModels('org/source 1');
    expect(requestedPath, '/provider-sources/org%2Fsource%201/models');
  });

  test('ConfigDraft skips untouched absent fields and preserves runtime reset',
      () {
    const schema = ConfigSchemaSnapshot(
      config: {
        'agent': {
          'runtime_defaults': {
            'dify': {'dify_api_key': '', 'timeout': 60},
          },
        },
      },
      metadata: {
        'ai_group': {
          'metadata': {
            'agent': {
              'items': {
                'provider_settings.enable': {'type': 'bool'},
                'agent.runtime': {
                  'type': 'string',
                  '_special': 'agent_runtime',
                },
                'agent.config.model.provider_id': {'type': 'string'},
                'agent.config.unused_field': {'type': 'string'},
              },
            },
          },
        },
      },
    );
    final original = {
      'provider_settings': {'enable': true},
      'agent': {
        'runtime': 'astrbot',
        'config': {
          'model': {'provider_id': 'openai'},
        },
      },
      'dashboard': {'username': 'admin'},
    };

    final untouched = ConfigDraft.fromLoaded(
      configId: 'default',
      currentConfig: original,
      schema: schema,
    );
    untouched.recomputeDirty();
    expect(untouched.payloadForSave().containsKey('agent'), isTrue);
    expect(
      hasDotted(untouched.payloadForSave(), 'agent.config.unused_field'),
      isFalse,
    );

    final switched = ConfigDraft.fromLoaded(
      configId: 'default',
      currentConfig: original,
      schema: schema,
    );
    writeDotted(switched.draftConfig, 'agent.runtime', 'dify');
    writeDotted(
      switched.draftConfig,
      'agent.config',
      deepCopyConfig(
        Map<String, dynamic>.from(
          runtimeDefaultsFor(schema, 'dify') as Map,
        ),
      ),
    );
    switched.recomputeDirty();
    final payload = switched.payloadForSave();
    expect(readDotted(payload, 'agent.runtime'), 'dify');
    expect(readDotted(payload, 'agent.config.timeout'), 60);
    expect(hasDotted(payload, 'agent.config.model.provider_id'), isFalse);
    expect(payload['dashboard'], {'username': 'admin'});
  });

  test('lowercase x-2fa-code header prevents silent refresh on 401', () async {
    final tokens = _TokenProvider();
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = _FakeAdapter(
      (_) async => _json(401, {'status': 'error', 'message': 'bad code'}),
    );
    final client = AstrBotApiClient(
      profile: _profile,
      tokenProvider: tokens,
      dio: dio,
    );
    // Drive the interceptor directly through dio with a lowercase header.
    await expectLater(
      dio.put<dynamic>(
        '/config-profiles/default',
        data: const {},
        options: Options(headers: {'x-2fa-code': '123456'}),
      ),
      throwsA(isA<DioException>()),
    );
    expect(client, isNotNull);
    expect(tokens.refreshCalls, 0);
  });

  test('manual send does not silently unpause a paused queue', () async {
    final bootstrap = await _bootstrap();
    await bootstrap.queuedPrompts.write('p1', 's1', [
      QueuedPrompt(
        id: 'q-1',
        profileId: 'p1',
        sessionId: 's1',
        text: 'queued',
        attachments: const [],
        createdAt: DateTime.utc(2026, 12, 30),
        seq: 1,
      ),
    ]);
    final sent = <String>[];
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/chat/sessions/s1') {
        return _json(200, {
          'status': 'ok',
          'data': {
            'session': {'session_id': 's1', 'display_name': 'S1'},
            'history': [],
          },
        });
      }
      if (options.path == '/chat') {
        final body = options.data;
        sent.add(body is Map ? body['message']?.toString() ?? '' : '');
        return _sse('data: {"type":"plain","data":"ok"}\n\ndata: [DONE]\n\n');
      }
      return _json(200, {'status': 'ok', 'data': []});
    });
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => _client(adapter)),
      ],
    );
    addTearDown(container.dispose);
    final chat = container.read(chatControllerProvider.notifier);
    await chat.openSession(
      ChatSession(id: 's1', title: 'S1', updatedAt: DateTime.utc(2026, 12, 30)),
    );
    expect(container.read(chatControllerProvider).queuePhase, QueuePhase.paused);

    await chat.send('manual');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(sent, ['manual']);
    expect(container.read(chatControllerProvider).queue.single.text, 'queued');
    expect(container.read(chatControllerProvider).queuePhase, QueuePhase.paused);
  });

  test('openSession clears stale queuePauseReason when queue is empty',
      () async {
    final bootstrap = await _bootstrap();
    await bootstrap.queuedPrompts.write('p1', 's1', [
      QueuedPrompt(
        id: 'q-1',
        profileId: 'p1',
        sessionId: 's1',
        text: 'queued',
        attachments: const [],
        createdAt: DateTime.utc(2026, 12, 30),
        seq: 1,
      ),
    ]);
    final adapter = _FakeAdapter((options) async {
      return _json(200, {
        'status': 'ok',
        'data': {
          'session': {'session_id': options.path.split('/').last},
          'history': [],
        },
      });
    });
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => _client(adapter)),
      ],
    );
    addTearDown(container.dispose);
    final chat = container.read(chatControllerProvider.notifier);
    await chat.openSession(
      ChatSession(id: 's1', title: 'S1', updatedAt: DateTime.utc(2026, 12, 30)),
    );
    expect(container.read(chatControllerProvider).queuePauseReason, isNotNull);

    await chat.openSession(
      ChatSession(id: 's2', title: 'S2', updatedAt: DateTime.utc(2026, 12, 30)),
    );
    final nextState = container.read(chatControllerProvider);
    expect(nextState.queue, isEmpty);
    expect(nextState.queuePhase, QueuePhase.idle);
    expect(nextState.queuePauseReason, isNull);
  });

  test('background pause during first frame stays paused after commit',
      () async {
    final bootstrap = await _bootstrap();
    final sent = <String>[];
    final controller = StreamController<Uint8List>();
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/chat/sessions/new') {
        return _json(200, {
          'status': 'ok',
          'data': {'session_id': 's1'},
        });
      }
      if (options.path == '/chat') {
        final body = options.data;
        final msg = body is Map ? body['message']?.toString() ?? '' : '';
        sent.add(msg);
        if (msg == 'first') {
          return ResponseBody(
            controller.stream,
            200,
            headers: {
              Headers.contentTypeHeader: ['text/event-stream'],
            },
          );
        }
        return _sse('data: {"type":"plain","data":"ok"}\n\ndata: [DONE]\n\n');
      }
      return _json(200, {'status': 'ok', 'data': []});
    });
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => _client(adapter)),
      ],
    );
    addTearDown(container.dispose);
    final chat = container.read(chatControllerProvider.notifier);
    final sending = chat.send('first');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await chat.enqueuePrompt(text: 'second', attachments: const []);
    await chat.enqueuePrompt(text: 'third', attachments: const []);
    await chat.handleAppPaused();
    controller.add(
      utf8.encode('data: {"type":"plain","data":"hi"}\n\ndata: [DONE]\n\n'),
    );
    await controller.close();
    await sending;
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(sent, ['first']);
    expect(container.read(chatControllerProvider).queue.length, 2);
    expect(container.read(chatControllerProvider).queuePhase, QueuePhase.paused);
  });
}
