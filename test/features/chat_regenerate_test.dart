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

Map<String, dynamic> _message(String role, String text, {required String id}) => {
      'id': id,
      'content': {
        'type': role == 'user' ? 'user' : 'bot',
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
      'chat_activity_display_v1': 'hidden',
    });
    bootstrap = await AppBootstrap.load();
  });

  tearDown(() {
    container.dispose();
  });

  test('regenerate respects hidden mode and restores the right question',
      () async {
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'GET' && options.path == '/chat/sessions/s1') {
        return _json(
          200,
          _sessionBody(
            [
              _message('user', '第一条问题', id: 'u1'),
              _message('bot', '旧回答', id: 'm1'),
              _message('user', '第二条问题', id: 'u2'),
              _message('bot', '旧回答2', id: 'm2'),
            ],
            running: true,
          ),
        );
      }
      if (options.method == 'POST' &&
          options.path == '/chat/sessions/s1/messages/m2/regenerate') {
        return _sse(_droppedRegenerateStream());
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
    await controller.regenerate(container.read(chatControllerProvider).messages.last);

    final regenerate = adapter.requests.firstWhere(
      (request) => request.method == 'POST' && request.path.contains('/regenerate'),
    );
    final flags = (regenerate.data as Map)['flags'] as Map;
    expect(flags['enable_reasoning'], isFalse);

    final pending = bootstrap.pendingRuns.read('p1');
    expect(pending, isNotNull);
    expect(pending!.userText, '第二条问题');
    expect(pending.runId, isNull);
  });
}

Stream<List<int>> _droppedRegenerateStream() async* {
  yield utf8.encode('data: {"type":"plain","data":"新的部分"}\n\n');
  throw const SocketException('Connection closed while receiving data');
}
