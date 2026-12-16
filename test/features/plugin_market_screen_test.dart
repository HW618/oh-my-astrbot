import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';
import 'package:oh_my_astrbot/core/models/plugin_market_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/core/storage/plugin_market_cache.dart';
import 'package:oh_my_astrbot/features/market/presentation/plugin_market_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixture_loader.dart';

class _TokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'token';
}

class _NoopCache extends PluginMarketCache {
  @override
  Future<MarketCacheEntry?> read(String profileId) async => null;

  @override
  Future<void> write(
    String profileId,
    Uint8List bytes,
    DateTime fetchedAt,
  ) async {}
}

class _FakeMarketClient extends AstrBotApiClient {
  _FakeMarketClient(this.catalog)
      : super(
          profile: const ServerProfile(
            id: 'profile-market',
            name: 'Market',
            baseUrl: 'http://127.0.0.1:6185',
            username: 'admin',
          ),
          tokenProvider: _TokenProvider(),
        );

  final MarketCatalog catalog;
  bool installed = false;
  int installCalls = 0;

  @override
  Future<MarketFetch> fetchPluginMarket({
    bool forceRefresh = false,
    String? customRegistry,
  }) async =>
      MarketFetch(
        catalog: catalog,
        bytes: Uint8List(0),
        fetchedAt: DateTime(2026, 12, 11, 10),
      );

  @override
  Future<List<PluginInfo>> fetchPlugins() async => [
        if (installed)
          const PluginInfo(
            id: 'meme',
            name: '表情包管理器',
            pluginName: 'astrbot_plugin_meme_manager',
            marketPluginId: 'anka/astrbot_plugin_meme_manager',
            version: '5.5.4',
            enabled: true,
          ),
        const PluginInfo(
          id: 'memory',
          name: 'LivingMemory',
          pluginName: 'astrbot_plugin_livingmemory',
          repo: 'github.com/soulter/astrbot_plugin_livingmemory',
          version: '2.15.0',
        ),
      ];

  @override
  Future<void> installMarketPlugin(
    MarketPlugin plugin, {
    String? registryUrl,
  }) async {
    installCalls += 1;
    installed = true;
  }

  @override
  Future<void> setPluginEnabled(String pluginId, bool enabled) async {}

  @override
  Future<List<BotInfo>> fetchBots() async => const [];

  @override
  Future<List<McpServerInfo>> fetchMcpServers() async => const [];

  @override
  Future<List<SkillInfo>> fetchSkills() async => const [];

  @override
  Future<List<ImBotInfo>> fetchImBots() async => const [];

  @override
  Future<Map<String, dynamic>> fetchBotStats() async => const {};
}

void main() {
  testWidgets('lists, searches and installs a market plugin', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final bootstrap = await AppBootstrap.load();
    await bootstrap.profiles.saveProfiles([
      const ServerProfile(
        id: 'profile-market',
        name: 'Market',
        baseUrl: 'http://127.0.0.1:6185',
        username: 'admin',
      ),
    ]);
    await bootstrap.profiles.saveActiveId('profile-market');

    final catalog = MarketCatalog.parseResponse(
      Uint8List.fromList(FixtureLoader().readBytes('plugin_market.json')),
    ).catalog!;
    final client = _FakeMarketClient(catalog);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bootstrapProvider.overrideWithValue(bootstrap),
          pluginMarketCacheProvider.overrideWithValue(_NoopCache()),
          apiClientProvider.overrideWith((ref) async => client),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const PluginMarketScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump(const Duration(milliseconds: 80));

    expect(find.text('插件市场'), findsOneWidget);
    expect(find.text('表情包管理器'), findsOneWidget);
    expect(find.text('不兼容'), findsWidgets);

    await tester.enterText(find.byType(TextField), '表情');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(find.text('表情包管理器'), findsOneWidget);
    expect(find.text('LivingMemory'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, '安装'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    expect(find.text('确认安装'), findsOneWidget);
    expect(find.textContaining('第三方代码'), findsOneWidget);

    await tester.tap(find.text('确认安装'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump(const Duration(milliseconds: 80));

    expect(client.installCalls, 1);
    expect(find.text('安装成功'), findsOneWidget);
    expect(find.text('立即启用插件'), findsOneWidget);

    await tester.tap(find.text('完成'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(find.text('已安装'), findsWidgets);
  });
}
