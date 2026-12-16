import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';
import 'package:oh_my_astrbot/core/models/plugin_market_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/core/storage/plugin_market_cache.dart';
import 'package:oh_my_astrbot/features/market/application/market_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'test-token';
}

class _MemoryMarketCache extends PluginMarketCache {
  final Map<String, MarketCacheEntry> entries = {};

  @override
  Future<MarketCacheEntry?> read(String profileId) async => entries[profileId];

  @override
  Future<void> write(
    String profileId,
    Uint8List bytes,
    DateTime fetchedAt,
  ) async {
    entries[profileId] = MarketCacheEntry(bytes: bytes, fetchedAt: fetchedAt);
  }
}

class _MarketTestClient extends AstrBotApiClient {
  _MarketTestClient({
    required String profileId,
    required this.catalog,
    this.fetchGate,
    this.fetchStarted,
  }) : super(
          profile: ServerProfile(
            id: profileId,
            name: profileId,
            baseUrl: 'http://127.0.0.1:6185',
            username: 'admin',
          ),
          tokenProvider: _TokenProvider(),
        );

  final MarketCatalog catalog;
  Completer<void>? fetchGate;
  Completer<void>? fetchStarted;
  int fetchCount = 0;
  int installCount = 0;

  @override
  Future<MarketFetch> fetchPluginMarket({
    bool forceRefresh = false,
    String? customRegistry,
  }) async {
    fetchCount += 1;
    if (fetchStarted != null && !fetchStarted!.isCompleted) {
      fetchStarted!.complete();
    }
    if (fetchGate != null) {
      await fetchGate!.future;
    }
    return MarketFetch(
      catalog: catalog,
      bytes: Uint8List(0),
      fetchedAt: DateTime.now(),
    );
  }

  @override
  Future<List<PluginInfo>> fetchPlugins() async => const [];

  @override
  Future<void> installMarketPlugin(
    MarketPlugin plugin, {
    String? registryUrl,
  }) async {
    installCount += 1;
  }

  @override
  Future<void> updatePlugin(String pluginName) async {}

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

MarketCatalog _catalog(String key, String displayName) => MarketCatalog(
      plugins: [
        MarketPlugin(
          key: key,
          author: 'author',
          name: key.split('/').last,
          displayName: displayName,
          version: '1.0.0',
          repo: 'https://github.com/$key',
        ),
      ],
      categories: const [],
    );

const _profile1 = ServerProfile(
  id: 'p1',
  name: 'Home',
  baseUrl: 'http://127.0.0.1:6185',
  username: 'admin',
);
const _profile2 = ServerProfile(
  id: 'p2',
  name: 'Work',
  baseUrl: 'http://127.0.0.1:6186',
  username: 'admin',
);

Future<AppBootstrap> _bootstrap() async {
  SharedPreferences.setMockInitialValues({
    'astrbot_profiles_v1': jsonEncode([
      _profile1.toJson(),
      _profile2.toJson(),
    ]),
    'astrbot_active_profile_v1': 'p1',
  });
  return AppBootstrap.load();
}

ProviderContainer _container(
  AppBootstrap bootstrap,
  PluginMarketCache cache,
  AstrBotApiClient Function(String profileId) clientFor,
) {
  return ProviderContainer(
    overrides: [
      bootstrapProvider.overrideWithValue(bootstrap),
      pluginMarketCacheProvider.overrideWithValue(cache),
      apiClientProvider.overrideWith((ref) async {
        final activeId = ref.watch(
          profilesControllerProvider.select((state) => state.active?.id),
        );
        return activeId == null ? null : clientFor(activeId);
      }),
    ],
  );
}

void main() {
  test('profile switch during in-flight load keeps the new profile catalog',
      () async {
    final bootstrap = await _bootstrap();
    final gate = Completer<void>();
    final started = Completer<void>();
    final client1 = _MarketTestClient(
      profileId: 'p1',
      catalog: _catalog('author/p1', 'P1'),
      fetchGate: gate,
      fetchStarted: started,
    );
    final client2 = _MarketTestClient(
      profileId: 'p2',
      catalog: _catalog('author/p2', 'P2'),
    );
    final container = _container(
      bootstrap,
      _MemoryMarketCache(),
      (id) => id == 'p1' ? client1 : client2,
    );
    addTearDown(container.dispose);

    final controller = container.read(marketControllerProvider.notifier);
    final firstLoad = controller.load();
    await started.future;

    await container.read(profilesControllerProvider.notifier).setActive('p2');
    await controller.load();
    expect(
      container
          .read(marketControllerProvider)
          .catalog
          ?.plugins
          .single
          .displayName,
      'P2',
    );

    gate.complete();
    await firstLoad;

    final state = container.read(marketControllerProvider);
    expect(state.loadedProfileId, 'p2');
    expect(state.catalog?.plugins.single.displayName, 'P2');
    expect(client2.fetchCount, 1);
  });

  test('refresh throttle is scoped to the active profile', () async {
    final bootstrap = await _bootstrap();
    final cache = _MemoryMarketCache();
    final cachedBytes = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'status': 'ok',
          'data': {
            'author/p2': {
              'name': 'p2',
              'display_name': 'P2 Cached',
              'version': '1.0.0',
            },
          },
        }),
      ),
    );
    cache.entries['p2'] = MarketCacheEntry(
      bytes: cachedBytes,
      fetchedAt: DateTime.now(),
    );
    final client1 = _MarketTestClient(
      profileId: 'p1',
      catalog: _catalog('author/p1', 'P1'),
    );
    final client2 = _MarketTestClient(
      profileId: 'p2',
      catalog: _catalog('author/p2', 'P2 Fresh'),
    );
    final container = _container(
      bootstrap,
      cache,
      (id) => id == 'p1' ? client1 : client2,
    );
    addTearDown(container.dispose);

    final controller = container.read(marketControllerProvider.notifier);
    await controller.load();
    expect(client1.fetchCount, 1);

    await container.read(profilesControllerProvider.notifier).setActive('p2');
    await controller.load();

    expect(client2.fetchCount, 1);
    expect(
      container
          .read(marketControllerProvider)
          .catalog
          ?.plugins
          .single
          .displayName,
      'P2 Fresh',
    );
  });

  test('unconfirmed install is not marked successful', () async {
    final bootstrap = await _bootstrap();
    final client = _MarketTestClient(
      profileId: 'p1',
      catalog: _catalog('author/meme', 'Meme'),
    );
    final container = _container(
      bootstrap,
      _MemoryMarketCache(),
      (_) => client,
    );
    addTearDown(container.dispose);

    final plugin = client.catalog.plugins.single;
    final controller = container.read(marketControllerProvider.notifier);
    await controller.startInstall(plugin);

    final session = container.read(marketControllerProvider).session;
    expect(client.installCount, 1);
    expect(session?.phase, MarketSessionPhase.unknown);
    expect(session?.message, contains('尚未刷新'));
  });
}
