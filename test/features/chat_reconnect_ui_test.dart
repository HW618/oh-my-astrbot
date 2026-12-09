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
      },
    };

const _profile = ServerProfile(
  id: 'p1',
  name: 'Home',
  baseUrl: 'http://127.0.0.1:6185',
  username: 'admin',
);

void main() {
  late AppBootstrap bootstrap;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([_profile.toJson()]),
      'astrbot_active_profile_v1': 'p1',
    });
    bootstrap = await AppBootstrap.load();
  });

  tearDown(() {
    container.dispose();
  });

  ProviderContainer containerWith(
    _FakeAdapter adapter, {
    Duration hintDelay = const Duration(seconds: 5),
  }) {
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = adapter;
    final client = AstrBotApiClient(
      profile: _profile,
      tokenProvider: _FakeTokenProvider(),
      dio: dio,
    );
    final created = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
        chatControllerProvider.overrideWith(
          (ref) => ChatController(
            ref,
            bootstrap,
            recoveryHintDelay: hintDelay,
          ),
        ),
      ],
    );
    container = created;
    return created;
  }

  ChatController controllerOf(ProviderContainer scope) =>
      scope.read(chatControllerProvider.notifier);

  test('a dropped run reconnects and keeps streaming the process', () async {
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'POST' && options.path == '/chat') {
        return _sse(_interruptedStream());
      }
      if (options.method == 'GET' &&
          options.path == '/chat/runs/run-1/stream') {
        return _sse(_resumedStream());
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
    expect(
      adapter.requests.map((request) => '${request.method} ${request.path}'),
      contains('GET /chat/runs/run-1/stream'),
    );
    expect(state.messages.last.reasoningText, contains('再想一下'));
    expect(
      state.messages.last.reasoningParts
          .every((part) => part.durationMs != null),
      isTrue,
    );
    expect(state.messages.last.toolParts, hasLength(1));
    expect(state.messages.last.toolParts.single.call.name, 'search');
    expect(state.messages.last.text, '最终回答');
    expect(state.recoveryPhase, ChatRecoveryPhase.none);
    expect(state.sending, isFalse);
    expect(state.error, isNull);
    expect(bootstrap.pendingRuns.read('p1'), isNull);
  });

  test('recovery stays silent for five seconds, then exposes the hint',
      () async {
    final adapter = _FakeAdapter((options) async {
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
      if (options.method == 'GET' && options.path == '/chat/sessions/s1') {
        return _json(
          200,
          _sessionBody([_message('user', '新问题')], running: true),
        );
      }
      throw StateError('unexpected ${options.method} ${options.path}');
    });
    final scope = containerWith(
      adapter,
      hintDelay: const Duration(milliseconds: 200),
    );
    final controller = controllerOf(scope);

    await controller.openSession(
      ChatSession(id: 's1', title: '对话', updatedAt: DateTime(2026, 12, 9)),
    );
    await controller.send('新问题');

    var state = scope.read(chatControllerProvider);
    expect(state.recoveryPhase, ChatRecoveryPhase.silent);
    expect(state.error, isNull);

    await Future<void>.delayed(const Duration(milliseconds: 260));

    state = scope.read(chatControllerProvider);
    expect(state.recoveryPhase, ChatRecoveryPhase.visible);
    expect(state.error, isNull);
    expect(state.sending, isFalse);
  });

  test('a delta that is a prefix of the accumulated text is still appended',
      () async {
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'POST' && options.path == '/chat') {
        return _sse(_prefixDeltaStream());
      }
      throw StateError('unexpected ${options.method} ${options.path}');
    });
    final scope = containerWith(adapter);
    final controller = controllerOf(scope);

    await controller.openSession(
      ChatSession(id: 's1', title: '对话', updatedAt: DateTime(2026, 12, 9)),
    );
    await controller.send('新问题');

    expect(scope.read(chatControllerProvider).messages.last.text, 'abcab');
  });

  test('a business error on send is shown instead of being polled away',
      () async {
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'POST' && options.path == '/chat') {
        return _json(400, {'message': 'Missing key: session_id'});
      }
      if (options.method == 'GET' && options.path == '/chat/sessions/s1') {
        return _json(200, _sessionBody([]));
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
    expect(state.sending, isFalse);
    expect(state.error, contains('Missing key'));
    expect(state.recoveryPhase, ChatRecoveryPhase.none);
    final sessionFetches = adapter.requests
        .where((request) =>
            request.method == 'GET' && request.path == '/chat/sessions/s1')
        .length;
    expect(sessionFetches, 1);
  });

  test('an event-level session id rewrite does not leave the turn stuck',
      () async {
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'POST' && options.path == '/chat') {
        return _sse(_conversationIdStream());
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
    expect(state.sending, isFalse);
    expect(state.messages.last.text, 'hi');
    expect(state.interrupted, isFalse);
  });

  test('a process restart announces the cold-start recovery immediately',
      () async {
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
          _sessionBody([_message('user', '新问题')], running: true),
        );
      }
      throw StateError('unexpected ${options.method} ${options.path}');
    });
    final scope = containerWith(
      adapter,
      hintDelay: const Duration(milliseconds: 200),
    );
    final controller = controllerOf(scope);

    await controller.restorePendingRun();
    await Future<void>.delayed(const Duration(milliseconds: 260));

    expect(
      scope.read(chatControllerProvider).recoveryPhase,
      ChatRecoveryPhase.coldStart,
    );
  });
}

Stream<List<int>> _interruptedStream() async* {
  yield utf8.encode(
    'data: {"type":"reasoning","content":"先想一下","run_id":"run-1"}\n\n',
  );
  throw const SocketException('Connection closed while receiving data');
}

Stream<List<int>> _resumedStream() async* {
  yield utf8.encode('data: {"type":"reasoning","content":"再想一下"}\n\n');
  yield utf8.encode(
    'data: {"type":"tool_call","tool_call":{"id":"call_1",'
    '"function":{"name":"search","arguments":"{\\"q\\":\\"x\\"}"}}}\n\n',
  );
  yield utf8.encode('data: {"type":"plain","data":"最终回答"}\n\n');
  yield utf8.encode('data: [DONE]\n\n');
}

Stream<List<int>> _prefixDeltaStream() async* {
  yield utf8.encode('data: {"type":"plain","data":"abc"}\n\n');
  yield utf8.encode('data: {"type":"plain","data":"ab"}\n\n');
  yield utf8.encode('data: [DONE]\n\n');
}

Stream<List<int>> _conversationIdStream() async* {
  yield utf8.encode(
    'data: {"type":"plain","data":"hi","conversation_id":"conv-1"}\n\n',
  );
  yield utf8.encode('data: [DONE]\n\n');
}
