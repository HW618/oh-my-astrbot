import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';

import '../support/fixture_loader.dart';

class _TokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async =>
      'fixture-token';
}

class _FixtureAdapter implements HttpClientAdapter {
  _FixtureAdapter(this.loader, [this.overrides = const {}]);

  final FixtureLoader loader;
  final Map<String, dynamic> overrides;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = overrides[options.path] ?? _bodyFor(options.path);
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  dynamic _bodyFor(String path) {
    if (path == '/chat/sessions') {
      return loader.readJson('sessions_list.json');
    }
    if (path == '/chat/sessions/new') {
      return loader.readJson('chat_session_new.json');
    }
    if (path.startsWith('/chat/sessions/')) {
      return loader.readJson('session_detail.json');
    }
    if (path == '/commands') {
      return loader.readJson('commands.json');
    }
    if (path == '/config-profiles') {
      return loader.readJson('config_profiles.json');
    }
    if (path == '/personas') {
      return loader.readJson('personas.json');
    }
    if (path == '/providers') {
      return loader.readJson('providers.json');
    }
    if (path == '/bots/stats') {
      return loader.readJson('bots_stats.json');
    }
    if (path == '/bots') {
      return loader.readJson('bots.json');
    }
    if (path == '/mcp/servers') {
      return loader.readJson('mcp_servers.json');
    }
    if (path == '/plugins') {
      return loader.readJson('plugins.json');
    }
    if (path == '/skills') {
      return loader.readJson('skills.json');
    }
    if (path == '/im/bots') {
      return loader.readJson('im_bots.json');
    }
    throw StateError('Unexpected fixture path: $path');
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const profile = ServerProfile(
    id: 'profile-fixture',
    name: 'Fixture',
    baseUrl: 'http://127.0.0.1:6185',
    username: 'admin',
  );

  AstrBotApiClient clientFor(
    FixtureLoader loader, {
    Map<String, dynamic> overrides = const {},
  }) {
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = _FixtureAdapter(loader, overrides);
    return AstrBotApiClient(
      profile: profile,
      tokenProvider: _TokenProvider(),
      dio: dio,
    );
  }

  late AstrBotApiClient client;

  setUp(() {
    client = clientFor(FixtureLoader());
  });

  test('parses the real session list shape', () async {
    final sessions = await client.listSessions();

    expect(sessions, hasLength(10));
    expect(sessions.first.id, '<session_id>-5');
    expect(sessions.first.displayTitle, '未命名对话');
    expect(sessions[1].title, '<display_name>');
  });

  test('parses the real session history shape', () async {
    final parsed = await client.getSession('<session_id>-5');

    expect(parsed.session.id, '<session_id>-5');
    expect(parsed.session.title, '<text>');
    expect(parsed.messages, hasLength(2));
    expect(parsed.messages.first.role, ChatRole.user);
    expect(parsed.messages.first.text, '<text>');
    expect(parsed.messages.last.role, ChatRole.assistant);
    expect(parsed.messages.last.text, '<text>');
    expect(parsed.messages.last.reasoningText, '<reasoning>');
    expect(
      parsed.messages.last.parts.whereType<ReasoningPart>(),
      hasLength(1),
    );
  });

  test('creates a webchat session before the first message', () async {
    final session = await client.createSession();

    expect(session, isNotNull);
    expect(session!.id, '<session_id>');
  });

  test('parses the real command catalogue', () async {
    final commands = await client.fetchChatCommands();

    expect(commands, hasLength(3));
    expect(
      commands.map((command) => command.name),
      containsAll(<String>['B站登录', 'help', 'name']),
    );
    final login = commands.firstWhere((command) => command.name == 'B站登录');
    expect(login.pluginLabel, 'biliVideo 视频总结');
    expect(login.aliases, contains('bili_login'));
    expect(login.isAdminOnly, isFalse);

    final name = commands.firstWhere((command) => command.name == 'name');
    expect(name.pluginLabel, '内置命令');
    expect(name.isAdminOnly, isTrue);
    expect(name.matches('改名'), isTrue);
    expect(name.matches('display name'), isTrue);
  });

  test('parses config profiles from data.info_list', () async {
    final profiles = await client.fetchConfigProfiles();

    expect(profiles, hasLength(1));
    expect(profiles.single.id, '<id>-37');
    expect(profiles.single.name, '<name>');
  });

  test('parses personas that only expose persona_id and system_prompt',
      () async {
    final personas = await client.fetchPersonas();

    expect(personas, hasLength(1));
    expect(personas.single.id, '<persona_id>-38');
    expect(personas.single.name, '<persona_id>-38');
    expect(personas.single.systemPrompt, '<system_prompt>');
    expect(personas.single.description, isNull);
    expect(personas.single.promptPreview, '<system_prompt>');
  });

  test('parses real providers with provider and model fields', () async {
    final providers = await client.fetchProviders();

    expect(providers, hasLength(7));
    expect(providers.first.id, '<id>-16');
    expect(providers.first.sourceId, '<provider_source_id>-17');
    expect(providers.first.name, contains('openai'));
    expect(providers.first.name, contains('agnes-3.0-flash'));
  });

  test('parses real bots using enable and type', () async {
    final bots = await client.fetchBots();

    expect(bots, hasLength(2));
    expect(bots.first.id, '<id>-4');
    expect(bots.first.name, 'lark');
    expect(bots.first.platform, 'lark');
    expect(bots.first.enabled, isTrue);
    expect(bots[1].name, 'weixin_oc');
  });

  test('parses real MCP servers using active and connected', () async {
    final servers = await client.fetchMcpServers();

    expect(servers, hasLength(1));
    expect(servers.single.name, '<name>');
    expect(servers.single.enabled, isTrue);
    expect(servers.single.online, isTrue);
    expect(servers.single.toolCount, 12);
    expect(servers.single.statusText, 'streamable_http');
  });

  test('parses real plugins using activated', () async {
    final plugins = await client.fetchPlugins();

    expect(plugins, hasLength(3));
    expect(plugins.first.name, '<name>');
    expect(plugins.first.enabled, isTrue);
    expect(plugins.first.version, '<version>');
    expect(plugins.first.description, '<desc>');
    expect(plugins.first.pluginName, '<name>');
    expect(plugins.first.rootDirName, '<root_dir_name>');
    expect(plugins.first.marketPluginId, '<marketplace_name>');
    expect(plugins.first.installedAt, isNotNull);
    expect(plugins.first.updatesEnabled, isFalse);
  });

  test('parses real skills using active', () async {
    final skills = await client.fetchSkills();

    expect(skills, hasLength(4));
    expect(skills.first.name, '<name>');
    expect(skills.first.enabled, isTrue);
    expect(skills.first.description, '<description>');
  });

  test('parses real IM bot ids', () async {
    final bots = await client.fetchImBots();

    expect(bots, hasLength(2));
    expect(bots.first.id, '<bot_ids>');
    expect(bots.first.name, '<bot_ids>');
  });

  test('applies platform running status and reads the stats summary', () async {
    final bots = await client.fetchBots();
    final stats = await client.fetchBotStats();
    final withStatus = applyPlatformStatus(bots, stats);

    expect(withStatus, hasLength(2));
    expect(withStatus.every((bot) => bot.online), isTrue);
    expect(stats['summary'], containsPair('running', 3));
    expect(stats['summary'], containsPair('total_errors', 0));
  });

  test('honours false enable, active and activated flags', () async {
    final custom = clientFor(
      FixtureLoader(),
      overrides: {
        '/bots': {
          'status': 'ok',
          'data': {
            'bots': [
              {'id': 'bot-off', 'type': 'lark', 'enable': false},
            ],
          },
        },
        '/mcp/servers': {
          'status': 'ok',
          'data': [
            {'name': 'mcp-off', 'active': false},
          ],
        },
        '/plugins': {
          'status': 'ok',
          'data': [
            {
              'id': 'plugin-off',
              'name': 'raw-plugin',
              'display_name': 'Pretty Plugin',
              'activated': false,
            },
          ],
        },
        '/skills': {
          'status': 'ok',
          'data': {
            'skills': [
              {'name': 'skill-off', 'active': false},
            ],
          },
        },
      },
    );

    final bots = await custom.fetchBots();
    expect(bots.single.enabled, isFalse);

    final servers = await custom.fetchMcpServers();
    expect(servers.single.enabled, isFalse);

    final plugins = await custom.fetchPlugins();
    expect(plugins.single.name, 'Pretty Plugin');
    expect(plugins.single.enabled, isFalse);

    final skills = await custom.fetchSkills();
    expect(skills.single.enabled, isFalse);
  });
}
