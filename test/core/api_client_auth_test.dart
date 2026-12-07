import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';

class _RotatingTokenProvider implements AccessTokenProvider {
  int calls = 0;

  @override
  Future<String> accessToken({bool forceRefresh = false}) async {
    calls += 1;
    return forceRefresh ? 'fresh-token' : 'stale-token';
  }
}

class _FailingTokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async {
    if (forceRefresh) {
      throw const AuthException(
        '登录凭据已失效，请重新输入面板密码。',
        statusCode: 401,
        requiresLogin: true,
      );
    }
    return 'stale-token';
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

void main() {
  const profile = ServerProfile(
    id: 'profile-1',
    name: 'Home',
    baseUrl: 'http://127.0.0.1:6185',
    username: 'admin',
  );

  AstrBotApiClient clientWith(
    AccessTokenProvider provider,
    _FakeAdapter adapter,
  ) {
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = adapter;
    return AstrBotApiClient(
      profile: profile,
      tokenProvider: provider,
      dio: dio,
    );
  }

  test('sends the token supplied by the provider', () async {
    final adapter = _FakeAdapter(
      (_) async => _json(200, {
        'status': 'ok',
        'data': {'bot_count': 0},
      }),
    );

    await clientWith(_RotatingTokenProvider(), adapter).fetchBotStats();

    expect(adapter.requests, hasLength(1));
    expect(
      adapter.requests.single.headers['Authorization'],
      'Bearer stale-token',
    );
  });

  test('refreshes the token once and retries a 401', () async {
    final provider = _RotatingTokenProvider();
    final adapter = _FakeAdapter((options) async {
      if (options.headers['Authorization'] == 'Bearer stale-token') {
        return _json(401, {
          'status': 'error',
          'message': 'Invalid token',
        });
      }
      return _json(200, {
        'status': 'ok',
        'data': {'bot_count': 0},
      });
    });

    final stats = await clientWith(provider, adapter).fetchBotStats();

    expect(stats['bot_count'], 0);
    expect(provider.calls, 2);
    expect(adapter.requests, hasLength(2));
    expect(
      adapter.requests.last.headers['Authorization'],
      'Bearer fresh-token',
    );
  });

  test('surfaces a login requirement when the refresh fails', () async {
    final adapter = _FakeAdapter(
      (_) async => _json(401, {
        'status': 'error',
        'message': 'Invalid token',
      }),
    );

    await expectLater(
      clientWith(_FailingTokenProvider(), adapter).fetchBotStats(),
      throwsA(
        isA<ApiException>()
            .having((error) => error.isUnauthorized, 'isUnauthorized', isTrue)
            .having((error) => error.message, 'message', contains('登录凭据')),
      ),
    );
    expect(adapter.requests, hasLength(1));
  });
}
