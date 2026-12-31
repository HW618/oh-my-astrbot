import 'dart:async';
import 'dart:convert';
import 'dart:io';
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
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'test-token';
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

ResponseBody _sse(Stream<List<int>> bytes) => ResponseBody(
      bytes.map(Uint8List.fromList),
      200,
      headers: {
        Headers.contentTypeHeader: ['text/event-stream'],
      },
    );

Map<String, dynamic> _message(String type, String text, {String? id}) => {
      'id': id ?? '$type-${text.hashCode}',
      'content': {
        'type': type,
        'message': [
          {'type': 'plain', 'text': text},
        ],
      },
    };

Map<String, dynamic> _sessionBody(
  List<Map<String, dynamic>> history, {
  bool running = false,
  List<Object> activeRuns = const [],
}) =>
    {
      'status': 'ok',
      'data': {
        'session': {
          'session_id': 's1',
          'display_name': '对话',
          'created_at': '2026-12-09T09:00:00+00:00',
          'updated_at': '2026-12-09T09:03:00+00:00',
        },
        'history': history,
        'is_running': running,
        'active_runs': activeRuns,
      },
    };

Stream<List<int>> _interruptedStream({bool sendRunId = true}) async* {
  if (sendRunId) {
    yield utf8.encode(
      'data: {"type":"plain","data":"部分回答","run_id":"run-1"}\n\n',
    );
  } else {
    yield utf8.encode('data: {"type":"plain","data":"部分回答"}\n\n');
  }
  throw const SocketException('Connection closed while receiving data');
}

void main() {
  const profile = ServerProfile(
    id: 'p1',
    name: 'Home',
    baseUrl: 'http://127.0.0.1:6185',
    username: 'admin',
  );

  late AppBootstrap bootstrap;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([profile.toJson()]),
      'astrbot_active_profile_v1': 'p1',
    });
    bootstrap = await AppBootstrap.load();
  });

  tearDown(() {
    container.dispose();
  });

  ProviderContainer containerWith(_FakeAdapter adapter) {
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = adapter;
    final client = AstrBotApiClient(
      profile: profile,
      tokenProvider: _FakeTokenProvider(),
      dio: dio,
    );
    final created = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    container = created;
    return created;
  }

  ChatController controllerOf(ProviderContainer scope) =>
      scope.read(chatControllerProvider.notifier);

  test('a dropped stream recovers the saved answer from session history',
      () async {
    var sessionFetches = 0;
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'GET' && options.path == '/chat/sessions/s1') {
        sessionFetches++;
        if (sessionFetches == 1) {
          return _json(
              200,
              _sessionBody([
                _message('user', '旧问题'),
                _message('bot', '旧回答'),
              ]));
        }
        return _json(
            200,
            _sessionBody([
              _message('user', '旧问题'),
              _message('bot', '旧回答'),
              _message('user', '新问题'),
              _message('bot', '完整回答'),
            ]));
      }
      if (options.method == 'POST' && options.path == '/chat') {
        return _sse(_interruptedStream());
      }
      throw StateError('unexpected ${options.method} ${options.path}');
    });
    final scope = containerWith(adapter);
    final controller = controllerOf(scope);

    await controller.openSession(
      ChatSession(
        id: 's1',
        title: '旧对话',
        updatedAt: DateTime(2026, 12, 9),
      ),
    );
    await controller.send('新问题');

    final state = scope.read(chatControllerProvider);
    expect(
      state.messages.map((message) => message.text),
      containsAllInOrder(['新问题', '完整回答']),
    );
    expect(state.messages.last.text, '完整回答');
    expect(state.messages.last.parts.whereType<ErrorPart>(), isEmpty);
    expect(state.interrupted, isFalse);
    expect(state.error, isNull);
    expect(bootstrap.pendingRuns.read('p1'), isNull);
  });

  test('an automatic resume the server no longer knows falls back to history',
      () async {
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'GET' && options.path == '/chat/sessions/s1') {
        return _json(
            200,
            _sessionBody([
              _message('user', '新问题'),
              _message('bot', '完整回答'),
            ]));
      }
      if (options.method == 'POST' && options.path == '/chat') {
        return _sse(_interruptedStream());
      }
      if (options.method == 'GET' &&
          options.path == '/chat/runs/run-1/stream') {
        return _json(404, {
          'status': 'error',
          'message': 'Chat run is unavailable',
        });
      }
      throw StateError('unexpected ${options.method} ${options.path}');
    });
    final scope = containerWith(adapter);
    final controller = controllerOf(scope);

    await controller.openSession(
      ChatSession(id: 's1', title: '对话', updatedAt: DateTime(2026, 12, 9)),
    );
    await controller.send('新问题');

    final state = scope.read(chatControllerProvider);
    expect(state.messages.last.text, '完整回答');
    expect(state.messages.last.parts.whereType<ErrorPart>(), isEmpty);
    expect(state.resumable, isFalse);
    expect(state.interrupted, isFalse);
    expect(bootstrap.pendingRuns.read('p1'), isNull);
  });

  test('restores an unfinished generation after a process restart', () async {
    await bootstrap.pendingRuns.write(
      PendingRun(
        profileId: 'p1',
        sessionId: 's1',
        assistantId: 'local-assistant-1',
        runId: 'run-1',
        userText: '新问题',
        text: '部分',
        startedAt: DateTime.utc(2026, 12, 9, 9, 3),
      ),
    );
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'GET' && options.path == '/chat/sessions/s1') {
        return _json(
          200,
          _sessionBody(
            [
              _message('user', '新问题'),
              _message('bot', '完整回答'),
            ],
            running: false,
          ),
        );
      }
      throw StateError('unexpected ${options.method} ${options.path}');
    });
    final scope = containerWith(adapter);
    final controller = controllerOf(scope);

    final restored = await controller.restorePendingRun();

    expect(restored, isTrue);
    final state = scope.read(chatControllerProvider);
    expect(state.session?.id, 's1');
    expect(state.messages.last.text, '完整回答');
    expect(state.interrupted, isFalse);
    expect(bootstrap.pendingRuns.read('p1'), isNull);
  });

  test('reloadCurrentSession refetches even when messages are present',
      () async {
    var sessionFetches = 0;
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'GET' && options.path == '/chat/sessions/s1') {
        sessionFetches++;
        return _json(
          200,
          _sessionBody(
            sessionFetches == 1
                ? [_message('user', '问题')]
                : [
                    _message('user', '问题'),
                    _message('bot', '服务端已完成的回答'),
                  ],
          ),
        );
      }
      throw StateError('unexpected ${options.method} ${options.path}');
    });
    final scope = containerWith(adapter);
    final controller = controllerOf(scope);

    await controller.openSession(
      ChatSession(id: 's1', title: '对话', updatedAt: DateTime(2026, 12, 9)),
    );
    expect(scope.read(chatControllerProvider).messages, hasLength(2));
    expect(
      scope.read(chatControllerProvider).messages.last.text,
      isEmpty,
    );

    await controller.reloadCurrentSession();

    expect(sessionFetches, 2);
    expect(
      scope.read(chatControllerProvider).messages.last.text,
      '服务端已完成的回答',
    );
  });
}
