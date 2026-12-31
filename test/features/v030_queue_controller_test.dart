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
import 'package:oh_my_astrbot/core/storage/pending_run_store.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/chat/domain/queued_prompt.dart';
import 'package:oh_my_astrbot/features/persona_model/application/model_catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'token';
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

Future<AppBootstrap> _bootstrap() async {
  SharedPreferences.setMockInitialValues({
    'astrbot_profiles_v1': jsonEncode([_profile.toJson()]),
    'astrbot_active_profile_v1': 'p1',
  });
  return AppBootstrap.load();
}

AstrBotApiClient _client(_FakeAdapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
  dio.httpClientAdapter = adapter;
  return AstrBotApiClient(
    profile: _profile,
    tokenProvider: _TokenProvider(),
    dio: dio,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('enqueue rejects unfinished attachments and keeps FIFO isolation',
      () async {
    final bootstrap = await _bootstrap();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider
            .overrideWith((ref) async => _client(_FakeAdapter((_) async {
                  return _json(200, {'status': 'ok', 'data': {}});
                }))),
      ],
    );
    addTearDown(container.dispose);
    final chat = container.read(chatControllerProvider.notifier);

    await chat.enqueuePrompt(
      text: 'blocked',
      attachments: const [AttachmentRef(id: '', name: 'pending.png')],
    );
    expect(container.read(chatControllerProvider).queue, isEmpty);

    await chat.enqueuePrompt(
      text: 'first',
      attachments: const [AttachmentRef(id: 'a1', name: 'a.png')],
    );
    await chat.enqueuePrompt(text: 'second', attachments: const []);
    final queue = container.read(chatControllerProvider).queue;
    expect(queue.map((item) => item.text), ['first', 'second']);
    expect(queue.first.attachments.single.id, 'a1');
  });

  test('cold start restores the session queue paused', () async {
    final bootstrap = await _bootstrap();
    await bootstrap.queuedPrompts.write('p1', 's1', [
      QueuedPrompt(
        id: 'q-1',
        profileId: 'p1',
        sessionId: 's1',
        text: 'later',
        attachments: const [],
        createdAt: DateTime.utc(2026, 12, 30),
        seq: 1,
      ),
    ]);
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider
            .overrideWith((ref) async => _client(_FakeAdapter((options) async {
                  return _json(200, {
                    'status': 'ok',
                    'data': {
                      'session': {'session_id': 's1', 'display_name': '对话'},
                      'history': [],
                    },
                  });
                }))),
      ],
    );
    addTearDown(container.dispose);
    final chat = container.read(chatControllerProvider.notifier);
    await chat.openSession(
      ChatSession(id: 's1', title: '对话', updatedAt: DateTime.utc(2026, 12, 30)),
    );
    chat.restoreQueueForCurrentSession(coldStart: true);
    final state = container.read(chatControllerProvider);
    expect(state.queue.single.text, 'later');
    expect(state.queuePhase, QueuePhase.paused);
  });

  test('send does not reenter while createSession is in flight', () async {
    final bootstrap = await _bootstrap();
    final started = Completer<void>();
    final release = Completer<void>();
    var createCalls = 0;
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/chat/sessions/new') {
        createCalls += 1;
        if (!started.isCompleted) {
          started.complete();
        }
        await release.future;
        return _json(200, {
          'status': 'ok',
          'data': {'session_id': 's-new'},
        });
      }
      if (options.path == '/chat') {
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
    final first = chat.send('one');
    await started.future;
    await chat.send('two');
    expect(createCalls, 1);
    expect(container.read(chatControllerProvider).preparingSend, isTrue);
    await chat
        .enqueuePrompt(text: 'queued-during-prepare', attachments: const []);
    expect(
      container.read(chatControllerProvider).queue.single.text,
      'queued-during-prepare',
    );
    release.complete();
    await first;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(createCalls, 1);
    expect(container.read(chatControllerProvider).queue, isEmpty);
  });

  test('successful send auto-advances one queued head after commit', () async {
    final bootstrap = await _bootstrap();
    final sent = <String>[];
    final firstStarted = Completer<void>();
    final releaseFirst = Completer<void>();
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/chat/sessions/new') {
        return _json(200, {
          'status': 'ok',
          'data': {'session_id': 's1'},
        });
      }
      if (options.path == '/chat') {
        final body = options.data;
        final message = body is Map ? body['message']?.toString() ?? '' : '';
        sent.add(message);
        if (message == 'one') {
          if (!firstStarted.isCompleted) {
            firstStarted.complete();
          }
          await releaseFirst.future;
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
    final first = chat.send('one');
    await firstStarted.future;
    await chat.enqueuePrompt(text: 'two', attachments: const []);
    expect(container.read(chatControllerProvider).sendOrigin, SendOrigin.user);
    releaseFirst.complete();
    await first;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(sent, ['one', 'two']);
    expect(container.read(chatControllerProvider).queue, isEmpty);
    expect(container.read(chatControllerProvider).sendOrigin,
        SendOrigin.queueAuto);
  });

  test('stop pauses the queue and keeps the head', () async {
    final bootstrap = await _bootstrap();
    final started = Completer<void>();
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/chat/sessions/new') {
        return _json(200, {
          'status': 'ok',
          'data': {'session_id': 's1'},
        });
      }
      if (options.path.endsWith('/stop')) {
        return _json(200, {'status': 'ok', 'data': {}});
      }
      if (options.path == '/chat') {
        if (!started.isCompleted) {
          started.complete();
        }
        await Future<void>.delayed(const Duration(seconds: 5));
        return _sse('data: [DONE]\n\n');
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
    final sending = chat.send('one');
    await started.future;
    await chat.enqueuePrompt(text: 'two', attachments: const []);
    await chat.stop();
    await sending;
    final state = container.read(chatControllerProvider);
    expect(state.queue.single.text, 'two');
    expect(state.queuePhase, QueuePhase.paused);
  });

  test('stale current model blocks send and continueQueue', () async {
    final bootstrap = await _bootstrap();
    ChatConfigCatalogCache.debugReset();
    ChatConfigCatalogCache.bind(await SharedPreferences.getInstance());
    ChatConfigCatalogCache.writeModels(
      'p1',
      const [ModelInfo(id: 'keep', name: 'Keep', providerId: 'prov')],
    );
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider
            .overrideWith((ref) async => _client(_FakeAdapter((_) async {
                  return _json(200, {
                    'status': 'ok',
                    'data': {
                      'providers': [
                        {'id': 'prov', 'provider': 'prov', 'model': 'keep'},
                      ],
                    },
                  });
                }))),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(ChatConfigCatalogCache.debugReset);
    await container
        .read(modelCatalogProvider.notifier)
        .refresh(bypassTtl: true);
    final chat = container.read(chatControllerProvider.notifier);
    await chat.applySelection(
      const ChatSelection(
        providerId: 'prov',
        modelId: 'missing',
        modelName: 'Gone',
      ),
    );
    await chat.send('hello');
    expect(
      container.read(chatControllerProvider).error,
      contains('当前模型不可用'),
    );
    await chat.enqueuePrompt(text: 'queued', attachments: const []);
    await chat.continueQueue();
    expect(container.read(chatControllerProvider).queue, isNotEmpty);
    expect(
        container.read(chatControllerProvider).queuePhase, QueuePhase.paused);
  });

  test('manual catalog refresh bypasses TTL and shares one in-flight future',
      () async {
    final bootstrap = await _bootstrap();
    var providerHits = 0;
    final started = Completer<void>();
    final release = Completer<void>();
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/providers') {
        providerHits += 1;
        if (!started.isCompleted) {
          started.complete();
        }
        await release.future;
        return _json(200, {
          'status': 'ok',
          'data': {
            'providers': [
              {
                'id': 'prov',
                'provider': 'prov',
                'model': 'keep',
                'provider_source_id': 'src',
              },
            ],
          },
        });
      }
      if (options.path.contains('/provider-sources/')) {
        return _json(200, {
          'status': 'ok',
          'data': {
            'models': [
              {'id': 'keep', 'name': 'Keep'},
            ],
          },
        });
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
    ChatConfigCatalogCache.debugReset();
    ChatConfigCatalogCache.bind(await SharedPreferences.getInstance());
    addTearDown(ChatConfigCatalogCache.debugReset);
    ChatConfigCatalogCache.writeModels(
      'p1',
      const [ModelInfo(id: 'old', name: 'Old', providerId: 'prov')],
    );
    final catalog = container.read(modelCatalogProvider.notifier);
    await catalog.ensureLoaded();
    expect(providerHits, 0);
    final first = catalog.refresh(bypassTtl: true);
    await started.future;
    final second = catalog.refresh(bypassTtl: true);
    expect(container.read(modelCatalogProvider).refreshing, isTrue);
    expect(container.read(modelCatalogProvider).models.single.id, 'old');
    release.complete();
    await Future.wait([first, second]);
    expect(providerHits, 1);
    expect(container.read(modelCatalogProvider).models.single.id, 'keep');
  });

  test('queue head stays queued when the first stream event is an error',
      () async {
    final bootstrap = await _bootstrap();
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/chat/sessions/new') {
        return _json(200, {
          'status': 'ok',
          'data': {'session_id': 's1'},
        });
      }
      if (options.path == '/chat') {
        final body = options.data;
        final message = body is Map ? body['message']?.toString() ?? '' : '';
        if (message == 'queued') {
          return _sse(
            'data: {"error":"attachment rejected"}\n\n',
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
    await chat.send('one');
    await chat.enqueuePrompt(text: 'queued', attachments: const []);
    await chat.continueQueue();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final state = container.read(chatControllerProvider);
    expect(state.queue.single.text, 'queued');
    expect(state.queuePhase, QueuePhase.paused);
    expect(
      state.messages.where(
        (message) => message.parts.any(
          (part) => part is TextPart && part.text.contains('queued'),
        ),
      ),
      isEmpty,
    );
  });

  test('newChat restores leftover queue paused', () async {
    final bootstrap = await _bootstrap();
    await bootstrap.queuedPrompts.write('p1', 'new', [
      QueuedPrompt(
        id: 'q-1',
        profileId: 'p1',
        sessionId: 'new',
        text: 'later',
        attachments: const [],
        createdAt: DateTime.utc(2026, 12, 30),
        seq: 1,
      ),
    ]);
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider
            .overrideWith((ref) async => _client(_FakeAdapter((_) async {
                  return _json(200, {'status': 'ok', 'data': {}});
                }))),
      ],
    );
    addTearDown(container.dispose);
    final chat = container.read(chatControllerProvider.notifier);
    chat.newChat();
    final state = container.read(chatControllerProvider);
    expect(state.queue.single.text, 'later');
    expect(state.queuePhase, QueuePhase.paused);
  });

  test('background completion does not auto-send the next queue head',
      () async {
    final bootstrap = await _bootstrap();
    final sent = <String>[];
    final firstStarted = Completer<void>();
    final releaseFirst = Completer<void>();
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/chat/sessions/new') {
        return _json(200, {
          'status': 'ok',
          'data': {'session_id': 's1'},
        });
      }
      if (options.path == '/chat') {
        final body = options.data;
        final message = body is Map ? body['message']?.toString() ?? '' : '';
        sent.add(message);
        if (message == 'one') {
          if (!firstStarted.isCompleted) {
            firstStarted.complete();
          }
          await releaseFirst.future;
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
    final first = chat.send('one');
    await firstStarted.future;
    await chat.enqueuePrompt(text: 'two', attachments: const []);
    await chat.handleAppPaused();
    releaseFirst.complete();
    await first;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(sent, ['one']);
    expect(container.read(chatControllerProvider).queue.single.text, 'two');
    expect(
        container.read(chatControllerProvider).queuePhase, QueuePhase.paused);
  });

  test('starting a new chat does not wipe another session pending run',
      () async {
    final bootstrap = await _bootstrap();
    await bootstrap.pendingRuns.write(
      PendingRun(
        profileId: 'p1',
        sessionId: 's-old',
        assistantId: 'a-old',
        startedAt: DateTime.utc(2026, 12, 30),
      ),
    );
    final started = Completer<void>();
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/chat/sessions/new') {
        return _json(200, {
          'status': 'ok',
          'data': {'session_id': 's-new'},
        });
      }
      if (options.path == '/chat') {
        if (!started.isCompleted) {
          started.complete();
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
    final sending = chat.send('one');
    await started.future;
    expect(bootstrap.pendingRuns.read('p1', 's-old')?.assistantId, 'a-old');
    await sending;
  });
}
