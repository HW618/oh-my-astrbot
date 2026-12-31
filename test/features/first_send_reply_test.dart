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

const _replyTurn = '''
data: {"type":"session_id","data":null,"session_id":"s-new"}

data: {"type":"plain","data":"收到","streaming":true,"message_id":"run-1"}

data: {"type":"complete","data":"收到","streaming":true,"message_id":"run-1"}

data: {"type":"end","data":"","streaming":false,"message_id":"run-1"}

''';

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

  test('first /chat JSON error is shown instead of a silent empty turn',
      () async {
    final bootstrap = await _bootstrap();
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/chat/sessions/new') {
        return _json(200, {
          'status': 'ok',
          'data': {'session_id': 's-new', 'platform_id': 'webchat'},
        });
      }
      if (options.path == '/chat') {
        return _json(200, {
          'status': 'error',
          'message': 'Missing key: session_id or conversation_id',
        });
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

    await container.read(chatControllerProvider.notifier).send('请只回复：收到');
    final state = container.read(chatControllerProvider);
    final hasErrorPart = state.messages.any(
      (item) => item.parts.any((part) => part is ErrorPart),
    );

    expect(state.messages.where((item) => item.isUser), isNotEmpty);
    expect(
      (state.error ?? '').contains('session_id') || hasErrorPart,
      isTrue,
      reason:
          'error=${state.error} interrupted=${state.interrupted} messages=${state.messages.length}',
    );
    expect(state.sending, isFalse);
  });

  test('first send reloads history when the stream ends without reply text',
      () async {
    final bootstrap = await _bootstrap();
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/chat/sessions/new') {
        return _json(200, {
          'status': 'ok',
          'data': {'session_id': 's-new', 'platform_id': 'webchat'},
        });
      }
      if (options.path == '/chat') {
        return _sse('''
data: {"type":"session_id","data":null,"session_id":"s-new"}

data: {"type":"user_message_saved","data":{"id":11}}

data: {"type":"end","data":"","streaming":false}

''');
      }
      if (options.method == 'GET' && options.path == '/chat/sessions/s-new') {
        return _json(200, {
          'status': 'ok',
          'data': {
            'session': {'session_id': 's-new', 'display_name': '请只回复：收到'},
            'history': [
              {
                'id': 1,
                'content': {
                  'type': 'user',
                  'message': [
                    {'type': 'plain', 'text': '请只回复：收到'},
                  ],
                },
              },
              {
                'id': 2,
                'content': {
                  'type': 'bot',
                  'message': [
                    {'type': 'plain', 'text': '收到'},
                  ],
                },
              },
            ],
            'is_running': false,
          },
        });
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

    await container.read(chatControllerProvider.notifier).send('请只回复：收到');
    final state = container.read(chatControllerProvider);
    expect(
      state.messages.where((item) => item.isAssistant).last.text,
      '收到',
    );
  });

  test('follow-up send still shows the assistant reply', () async {
    final bootstrap = await _bootstrap();
    var chatCalls = 0;
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/chat/sessions/new') {
        return _json(200, {
          'status': 'ok',
          'data': {'session_id': 's-new', 'platform_id': 'webchat'},
        });
      }
      if (options.path == '/chat') {
        chatCalls += 1;
        return _sse(_replyTurn);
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
    final chat = container.read(chatControllerProvider.notifier);

    await chat.send('第一条');
    await chat.send('追问');
    final state = container.read(chatControllerProvider);
    expect(chatCalls, 2);
    expect(state.messages.where((item) => item.isAssistant).last.text, '收到');
  });

  test('stop during first-send session creation does not start chat', () async {
    final bootstrap = await _bootstrap();
    final created = Completer<void>();
    final releaseCreate = Completer<void>();
    var chatCalls = 0;
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/chat/sessions/new') {
        if (!created.isCompleted) {
          created.complete();
        }
        await releaseCreate.future;
        return _json(200, {
          'status': 'ok',
          'data': {'session_id': 's-new', 'platform_id': 'webchat'},
        });
      }
      if (options.path == '/chat') {
        chatCalls += 1;
        return _sse(_replyTurn);
      }
      if (options.path.contains('/stop')) {
        return _json(200, {'status': 'ok', 'data': {}});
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
    final chat = container.read(chatControllerProvider.notifier);

    final sendFuture = chat.send('请只回复：收到');
    await created.future;
    await chat.stop();
    releaseCreate.complete();
    await sendFuture;

    expect(chatCalls, 0);
    expect(container.read(chatControllerProvider).sending, isFalse);
  });
}
