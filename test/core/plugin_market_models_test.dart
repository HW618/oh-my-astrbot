import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';
import 'package:oh_my_astrbot/core/models/plugin_market_models.dart';

import '../support/fixture_loader.dart';

void main() {
  MarketCatalog loadCatalog() {
    final bytes = Uint8List.fromList(
      FixtureLoader().readBytes('plugin_market.json'),
    );
    final result = MarketCatalog.parseResponse(bytes);
    expect(result.error, isNull);
    return result.catalog!;
  }

  group('MarketCatalog parsing', () {
    test('parses \$meta categories and author/name entries', () {
      final catalog = loadCatalog();

      expect(catalog.length, 5);
      expect(catalog.categories, hasLength(2));
      expect(catalog.categories.first.label, '实用工具');

      final meme = catalog['anka/astrbot_plugin_meme_manager']!;
      expect(meme.displayName, '表情包管理器');
      expect(meme.author, 'anka');
      expect(meme.version, 'v5.5.4');
      expect(meme.downloads, 220116);
      expect(meme.stars, 120);
      expect(meme.tags, contains('表情包'));
      expect(meme.logoUrl, 'https://cdn.example.com/market/meme.png');
      expect(meme.changelogUrl, isNotNull);
      expect(meme.installDirectory, 'plugins/astrbot_plugin_meme_manager');
    });

    test('defaults missing compatibility to supported', () {
      final catalog = loadCatalog();

      expect(
          catalog['soulter/astrbot_plugin_livingmemory']!.isCompatible, isTrue);
      expect(catalog['legacy/astrbot_plugin_old']!.isCompatible, isFalse);
      expect(
        catalog['legacy/astrbot_plugin_old']!.supportMessage,
        contains('4.28.2'),
      );
    });

    test('rejects error envelopes and malformed payloads', () {
      MarketParseResult parse(String json) => MarketCatalog.parseResponse(
            Uint8List.fromList(utf8.encode(json)),
          );

      final businessError = parse('{"status":"error","message":"boom"}');
      expect(businessError.catalog, isNull);
      expect(businessError.error, 'boom');

      final malformed = parse('not-json');
      expect(malformed.catalog, isNull);
      expect(malformed.error, contains('格式'));
    });
  });

  group('market <-> installed matching', () {
    test('prefers the install source market id', () {
      final catalog = loadCatalog();
      const installed = PluginInfo(
        id: 'meme',
        name: '表情包管理器',
        pluginName: 'astrbot_plugin_meme_manager',
        marketPluginId: 'anka/astrbot_plugin_meme_manager',
        version: '5.5.4',
        repo: 'https://github.com/anka/astrbot_plugin_meme_manager',
      );

      final market = catalog.matchInstalled(installed);
      expect(market?.key, 'anka/astrbot_plugin_meme_manager');
      expect(buildMarketLink(market!, installed).updateAvailable, isFalse);
    });

    test('falls back to normalized repository URLs', () {
      final catalog = loadCatalog();
      const installed = PluginInfo(
        id: 'memory',
        name: 'LivingMemory',
        pluginName: 'astrbot_plugin_livingmemory',
        version: '2.15.0',
        repo: 'https://GitHub.com/Soulter/AstrBot_Plugin_LivingMemory.git/',
      );

      final market = catalog.matchInstalled(installed);
      expect(market?.key, 'soulter/astrbot_plugin_livingmemory');
      final link = buildMarketLink(market!, installed);
      expect(link.updateAvailable, isTrue);
      expect(link.localNewer, isFalse);
    });

    test('never matches duplicate display names by root dir', () {
      final catalog = loadCatalog();
      const installed = PluginInfo(
        id: 'helper',
        name: '重复插件',
        pluginName: 'helper',
        rootDirName: 'helper',
      );

      expect(catalog.matchInstalled(installed), isNull);
    });

    test('matches a unique root dir when repo is missing', () {
      final catalog = loadCatalog();
      const installed = PluginInfo(
        id: 'meme',
        name: '表情包管理器',
        pluginName: 'astrbot_plugin_meme_manager',
        rootDirName: 'astrbot_plugin_meme_manager',
        version: '5.4.0',
      );

      final market = catalog.matchInstalled(installed);
      expect(market?.key, 'anka/astrbot_plugin_meme_manager');
      expect(buildMarketLink(market!, installed).updateAvailable, isTrue);
    });

    test('does not offer updates for incompatible entries', () {
      final catalog = loadCatalog();
      const installed = PluginInfo(
        id: 'old',
        name: '旧版插件',
        pluginName: 'astrbot_plugin_old',
        version: '0.0.1',
      );

      final market = catalog.matchInstalled(installed);
      expect(market, isNotNull);
      expect(buildMarketLink(market!, installed).updateAvailable, isFalse);
    });
  });

  group('semver comparison', () {
    test('treats v prefixes and build metadata as equal', () {
      expect(compareSemver('v5.5.4', '5.5.4+build.7'), 0);
      expect(compareSemver('1.2', '1.2.0'), 0);
    });

    test('orders releases above prereleases', () {
      expect(compareSemver('1.0.0', '1.0.0-beta.2'), greaterThan(0));
      expect(compareSemver('1.0.0-beta.2', '1.0.0-beta.10'), lessThan(0));
      expect(compareSemver('2.16.2', '2.15.0'), greaterThan(0));
    });

    test('returns null when either version cannot be parsed', () {
      expect(compareSemver('latest', '1.0.0'), isNull);
      expect(compareSemver(null, '1.0.0'), isNull);
      expect(compareSemver('1.0.0.0', '1.0.0'), isNull);
    });
  });

  group('repo normalization', () {
    test('normalizes scheme, case, trailing slash and .git suffix', () {
      expect(
        normalizeRepoUrl('https://GitHub.com/Alliance/Repo.git/'),
        'github.com/alliance/repo',
      );
      expect(
        normalizeRepoUrl('http://github.com/Alliance/Repo'),
        'github.com/alliance/repo',
      );
      expect(
        normalizeRepoUrl('git@github.com:Alliance/Repo.git'),
        'github.com/alliance/repo',
      );
      expect(normalizeRepoUrl('  '), isNull);
    });
  });

  test('search matches Chinese descriptions and lower-cases latin input', () {
    final catalog = loadCatalog();

    expect(catalog['anka/astrbot_plugin_meme_manager']!.matches('表情'), isTrue);
    expect(
      catalog['soulter/astrbot_plugin_livingmemory']!.matches('LIVINGMEMORY'),
      isTrue,
    );
    expect(
        catalog['anka/astrbot_plugin_meme_manager']!.matches('不存在'), isFalse);
  });
}
