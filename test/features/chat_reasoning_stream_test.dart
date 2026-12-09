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

class _FakeTokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'test-token';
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

ResponseBody _sse(Stream<List<int>> bytes) => ResponseBody(
      bytes.map(Uint8List.fromList),
      200,
      headers: {
        Headers.contentTypeHeader: ['text/event-stream'],
      },
    );

String _frame(Map<String, dynamic> payload) => 'data: ${jsonEncode(payload)}\n\n';

/// The frames AstrBot actually emits: reasoning and tool activity travel as
/// `plain` frames discriminated by `chain_type`, and the final `complete`
/// frame carries the accumulated answer plus the reasoning aggregate.
Stream<List<int>> _astrbotTurn() async* {
  yield utf8.encode(_frame({
    'type': 'plain',
    'data': '让我先想一想。',
    'streaming': true,
    'chain_type': 'reasoning',
  }));
  yield utf8.encode(_frame({
    'type': 'plain',
    'data': jsonEncode({
      'id': 'c1',
      'name': 'search',
      'args': {'q': 'astrbot'},
      'ts': 1,
    }),
    'streaming': true,
    'chain_type': 'tool_call',
  }));
  yield utf8.encode(_frame({
    'type': 'plain',
    'data': jsonEncode({'id': 'c1', 'result': 'ok', 'ts': 2}),
    'streaming': true,
    'chain_type': 'tool_call_result',
  }));
  yield utf8.encode(_frame({
    'type': 'plain',
    'data': '这是答案。',
    'streaming': true,
  }));
  yield utf8.encode(_frame({
    'type': 'complete',
    'data': '这是答案。',
    'reasoning': '让我先想一想。',
    'streaming': true,
  }));
  yield utf8.encode(_frame({'type': 'end', 'data': '', 'streaming': false}));
}

Map<String, dynamic> _historyMessage(
  String id,
  String role,
  List<Map<String, dynamic>> parts,
) =>
    {
      'id': id,
      'content': {'type': role, 'message': parts},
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
      'chat_activity_display_v1': 'autoCollapse',
    });
    bootstrap = await AppBootstrap.load();
  });

  tearDown(() {
    container.dispose();
  });

  test('AstrBot reasoning and tool frames stay out of the answer body',
      () async {
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'GET' && options.path == '/chat/sessions/s1') {
        return _json(200, {
          'status': 'ok',
          'data': {
            'session': {
              'session_id': 's1',
              'display_name': '对话',
              'created_at': '2026-12-09T09:00:00+00:00',
              'updated_at': '2026-12-09T09:03:00+00:00',
            },
            'history': [
              _historyMessage('u1', 'user', [
                {'type': 'plain', 'text': '问题'},
              ]),
              _historyMessage('m1', 'bot', [
                {'type': 'plain', 'text': '旧回答'},
              ]),
            ],
            'is_running': false,
          },
        });
      }
      if (options.method == 'POST' && options.path == '/chat') {
        return _sse(_astrbotTurn());
      }
      throw StateError('unexpected ${options.method} ${options.path}');
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = adapter;
    final client = AstrBotApiClient(
      profile: _profile,
      tokenProvider: _FakeTokenProvider(),
      dio: dio,
    );
    container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    final controller = container.read(chatControllerProvider.notifier);

    await controller.openSession(
      ChatSession(id: 's1', title: '对话', updatedAt: DateTime(2026, 12, 9)),
    );
    await controller.send('问题');

    final assistant = container.read(chatControllerProvider).messages.last;
    expect(assistant.role, ChatRole.assistant);
    expect(assistant.text, '这是答案。');
    expect(assistant.text, isNot(contains('让我先想一想')));
    expect(assistant.text, isNot(contains('search')));
    expect(assistant.reasoningText, '让我先想一想。');
    final tool = assistant.toolParts.single.call;
    expect(tool.name, 'search');
    expect(tool.resultText, 'ok');
    expect(tool.status, ToolCallStatus.success);
  });
}
