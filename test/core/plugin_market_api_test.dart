import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';
import 'package:oh_my_astrbot/core/models/plugin_market_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';

import '../support/fixture_loader.dart';

class _TokenProvider implements AccessTokenProvider {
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

void main() {
  const profile = ServerProfile(
    id: 'profile-market',
    name: 'Market',
    baseUrl: 'http://127.0.0.1:6185',
    username: 'admin',
  );

  AstrBotApiClient clientWith(_FakeAdapter adapter) {
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = adapter;
    return AstrBotApiClient(
      profile: profile,
      tokenProvider: _TokenProvider(),
      dio: dio,
    );
  }

  test('fetches and parses the market registry off the UI isolate', () async {
    final adapter = _FakeAdapter(
      (_) async => _json(200, FixtureLoader().readJson('plugin_market.json')),
    );
    final client = clientWith(adapter);

    final fetch = await client.fetchPluginMarket(
      forceRefresh: true,
      customRegistry: 'https://registry.example.com/plugins.json',
    );

    expect(fetch.catalog.length, 5);
    expect(fetch.bytes, isNotEmpty);
    expect(fetch.fetchedAt, isNotNull);

    final request = adapter.requests.single;
    expect(request.path, '/plugins/market');
    expect(request.queryParameters['force_refresh'], 'true');
    expect(
      request.queryParameters['custom_registry'],
      'https://registry.example.com/plugins.json',
    );
  });

  test('surfaces business errors from the market envelope', () async {
    final adapter = _FakeAdapter(
      (_) async => _json(
        200,
        {'status': 'error', 'message': '插件市场暂时不可用'},
      ),
    );
    final client = clientWith(adapter);

    await expectLater(
      client.fetchPluginMarket(),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          '插件市场暂时不可用',
        ),
      ),
    );
  });

  test('reports a missing market endpoint as HTTP 404', () async {
    final adapter =
        _FakeAdapter((_) async => _json(404, {'message': 'missing'}));
    final client = clientWith(adapter);

    await expectLater(
      client.fetchPluginMarket(),
      throwsA(
        isA<ApiException>().having(
          (error) => error.statusCode,
          'statusCode',
          404,
        ),
      ),
    );
  });

  test('installs a market plugin with a 120 second timeout', () async {
    final adapter = _FakeAdapter((_) async => _json(200, {'status': 'ok'}));
    final client = clientWith(adapter);
    final plugin = MarketPlugin(
      key: 'anka/astrbot_plugin_meme_manager',
      author: 'anka',
      name: 'astrbot_plugin_meme_manager',
      displayName: '表情包管理器',
      version: '5.5.4',
      repo: 'https://github.com/anka/astrbot_plugin_meme_manager',
      downloadUrl: 'https://example.com/meme.zip',
    );

    await client.installMarketPlugin(plugin);

    final request = adapter.requests.single;
    expect(request.path, '/plugins/install/github');
    expect(request.method, 'POST');
    final body = request.data as Map<String, dynamic>;
    expect(body['repository'], plugin.repo);
    expect(body['download_url'], 'https://example.com/meme.zip');
    expect(body['market_plugin_id'], plugin.key);
    expect(body['install_method'], 'market');
    expect(request.receiveTimeout, const Duration(seconds: 120));
  });

  test('refuses to install entries without a repository', () async {
    final adapter = _FakeAdapter((_) async => _json(200, {'status': 'ok'}));
    final client = clientWith(adapter);
    final plugin = MarketPlugin(
      key: 'author/no-repo',
      author: 'author',
      name: 'no-repo',
      displayName: 'No Repo',
    );

    await expectLater(
      client.installMarketPlugin(plugin),
      throwsA(isA<ApiException>()),
    );
    expect(adapter.requests, isEmpty);
  });

  test('throws the server message when the install reports status error',
      () async {
    final adapter = _FakeAdapter(
      (_) async => _json(
        200,
        {'status': 'error', 'message': '仓库下载失败'},
      ),
    );
    final client = clientWith(adapter);
    final plugin = MarketPlugin(
      key: 'a/b',
      author: 'a',
      name: 'b',
      displayName: 'B',
      repo: 'https://github.com/a/b',
    );

    await expectLater(
      client.installMarketPlugin(plugin),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          '仓库下载失败',
        ),
      ),
    );
  });

  test('updates plugins using the server-side name', () async {
    final adapter = _FakeAdapter((_) async => _json(200, {'status': 'ok'}));
    final client = clientWith(adapter);

    await client.updatePlugin('astrbot_plugin_meme_manager');

    final request = adapter.requests.single;
    expect(request.path, '/plugins/astrbot_plugin_meme_manager/update');
    expect(request.receiveTimeout, const Duration(seconds: 120));
  });

  test('uninstalls with keep-config and keep-data semantics', () async {
    final adapter = _FakeAdapter((_) async => _json(200, {'status': 'ok'}));
    final client = clientWith(adapter);

    await client.uninstallPlugin(
      'astrbot_plugin_meme_manager',
      deleteConfig: true,
      deleteData: false,
    );

    final request = adapter.requests.single;
    expect(request.path, '/plugins/astrbot_plugin_meme_manager');
    expect(request.method, 'DELETE');
    final body = request.data as Map<String, dynamic>;
    expect(body['delete_config'], isTrue);
    expect(body['delete_data'], isFalse);
  });

  test('reads installed README content', () async {
    final adapter = _FakeAdapter(
      (_) async => _json(
        200,
        {
          'status': 'ok',
          'data': {'content': '# 使用说明\n\n发送 /meme 试试。'}
        },
      ),
    );
    final client = clientWith(adapter);

    final readme =
        await client.fetchPluginReadme('astrbot_plugin_meme_manager');

    expect(readme, contains('/meme'));
    expect(
      adapter.requests.single.path,
      '/plugins/astrbot_plugin_meme_manager/readme',
    );
  });

  test('maps installed plugin metadata used by market matching', () {
    final plugin = PluginInfo(
      id: 'meme',
      name: '表情包管理器',
      pluginName: 'astrbot_plugin_meme_manager',
      marketPluginId: 'anka/astrbot_plugin_meme_manager',
      rootDirName: 'astrbot_plugin_meme_manager',
      repo: 'https://github.com/anka/astrbot_plugin_meme_manager',
      installedAt: DateTime.utc(2026, 12, 2),
    );

    expect(plugin.apiHandle, 'astrbot_plugin_meme_manager');
    expect(plugin.copyWith(enabled: false).apiHandle, plugin.apiHandle);
  });
}
