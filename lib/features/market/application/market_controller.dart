import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';
import 'package:oh_my_astrbot/core/models/plugin_market_models.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:oh_my_astrbot/features/ops_panel/application/ops_controller.dart';

enum MarketSort { popular, stars, name }

extension MarketSortLabel on MarketSort {
  String get label => switch (this) {
        MarketSort.popular => '热门',
        MarketSort.stars => 'Star',
        MarketSort.name => '名称',
      };
}

enum MarketSessionKind { install, update }

enum MarketSessionPhase { running, success, failed, unknown }

/// One install or update request. The session survives closing the progress
/// sheet so the market page can keep showing progress in its top strip.
class MarketSession {
  const MarketSession({
    required this.kind,
    required this.plugin,
    required this.startedAt,
    required this.phase,
    this.previous,
    this.result,
    this.message,
    this.enableOnSuccess = false,
    this.enabling = false,
    this.enableError,
  });

  final MarketSessionKind kind;
  final MarketPlugin plugin;
  final DateTime startedAt;
  final MarketSessionPhase phase;
  final PluginInfo? previous;
  final PluginInfo? result;
  final String? message;
  final bool enableOnSuccess;
  final bool enabling;
  final String? enableError;

  bool get isRunning => phase == MarketSessionPhase.running;

  bool get isTerminal => phase != MarketSessionPhase.running;

  String get title => kind == MarketSessionKind.update ? '更新插件' : '安装插件';

  String get progressTitle =>
      kind == MarketSessionKind.update ? '正在更新' : '正在安装';

  MarketSession copyWith({
    MarketSessionPhase? phase,
    PluginInfo? previous,
    PluginInfo? result,
    String? message,
    bool? enableOnSuccess,
    bool? enabling,
    String? enableError,
    bool clearEnableError = false,
  }) =>
      MarketSession(
        kind: kind,
        plugin: plugin,
        startedAt: startedAt,
        phase: phase ?? this.phase,
        previous: previous ?? this.previous,
        result: result ?? this.result,
        message: message ?? this.message,
        enableOnSuccess: enableOnSuccess ?? this.enableOnSuccess,
        enabling: enabling ?? this.enabling,
        enableError:
            clearEnableError ? null : (enableError ?? this.enableError),
      );
}

class MarketState {
  const MarketState({
    this.catalog,
    this.filtered = const [],
    this.installed = const [],
    this.linksByInstalledId = const {},
    this.linksByKey = const {},
    this.fetchedAt,
    this.fromCache = false,
    this.loading = false,
    this.refreshing = false,
    this.error,
    this.unsupported = false,
    this.query = '',
    this.category,
    this.sort = MarketSort.popular,
    this.visibleCount = 20,
    this.session,
    this.installSheetOpen = false,
    this.writeBusy = false,
    this.highlightKey,
    this.loadedProfileId,
  });

  final MarketCatalog? catalog;
  final List<MarketPlugin> filtered;
  final List<PluginInfo> installed;
  final Map<String, InstalledMarketLink> linksByInstalledId;
  final Map<String, InstalledMarketLink> linksByKey;
  final DateTime? fetchedAt;
  final bool fromCache;
  final bool loading;
  final bool refreshing;
  final String? error;
  final bool unsupported;
  final String query;
  final String? category;
  final MarketSort sort;
  final int visibleCount;
  final MarketSession? session;
  final bool installSheetOpen;
  final bool writeBusy;
  final String? highlightKey;
  final String? loadedProfileId;

  List<MarketPlugin> get visible => filtered.length <= visibleCount
      ? filtered
      : filtered.take(visibleCount).toList();

  bool get hasMore => filtered.length > visibleCount;

  int get installedCount => installed.length;

  int get updateCount =>
      linksByInstalledId.values.where((link) => link.updateAvailable).length;

  bool get cacheIsOld {
    final stamp = fetchedAt;
    return fromCache &&
        stamp != null &&
        DateTime.now().difference(stamp) > const Duration(hours: 24);
  }

  MarketPlugin? pluginByKey(String key) => catalog?[key];

  InstalledMarketLink? linkFor(PluginInfo plugin) =>
      linksByInstalledId[plugin.id];

  InstalledMarketLink? linkByKey(String key) => linksByKey[key];

  MarketState copyWith({
    MarketCatalog? catalog,
    List<MarketPlugin>? filtered,
    List<PluginInfo>? installed,
    Map<String, InstalledMarketLink>? linksByInstalledId,
    Map<String, InstalledMarketLink>? linksByKey,
    DateTime? fetchedAt,
    bool? fromCache,
    bool? loading,
    bool? refreshing,
    String? error,
    bool clearError = false,
    bool? unsupported,
    String? query,
    String? category,
    bool clearCategory = false,
    MarketSort? sort,
    int? visibleCount,
    MarketSession? session,
    bool clearSession = false,
    bool? installSheetOpen,
    bool? writeBusy,
    String? highlightKey,
    bool clearHighlight = false,
    String? loadedProfileId,
  }) =>
      MarketState(
        catalog: catalog ?? this.catalog,
        filtered: filtered ?? this.filtered,
        installed: installed ?? this.installed,
        linksByInstalledId: linksByInstalledId ?? this.linksByInstalledId,
        linksByKey: linksByKey ?? this.linksByKey,
        fetchedAt: fetchedAt ?? this.fetchedAt,
        fromCache: fromCache ?? this.fromCache,
        loading: loading ?? this.loading,
        refreshing: refreshing ?? this.refreshing,
        error: clearError ? null : (error ?? this.error),
        unsupported: unsupported ?? this.unsupported,
        query: query ?? this.query,
        category: clearCategory ? null : (category ?? this.category),
        sort: sort ?? this.sort,
        visibleCount: visibleCount ?? this.visibleCount,
        session: clearSession ? null : (session ?? this.session),
        installSheetOpen: installSheetOpen ?? this.installSheetOpen,
        writeBusy: writeBusy ?? this.writeBusy,
        highlightKey:
            clearHighlight ? null : (highlightKey ?? this.highlightKey),
        loadedProfileId: loadedProfileId ?? this.loadedProfileId,
      );
}

class MarketController extends StateNotifier<MarketState> {
  MarketController(this._ref) : super(const MarketState());

  static const _staleAfter = Duration(hours: 24);
  static const _refreshThrottle = Duration(seconds: 60);

  final Ref _ref;
  bool _loading = false;
  String? _loadingProfileId;
  int _loadEpoch = 0;
  DateTime? _lastFetchAt;
  String? _lastFetchProfileId;

  bool _isActiveProfile(String profileId) =>
      mounted && _ref.read(activeProfileProvider)?.id == profileId;

  Future<void> load({bool forceRefresh = false}) async {
    final profile = _ref.read(activeProfileProvider);
    if (profile == null) {
      state = state.copyWith(
        loading: false,
        error: '尚未配置可用的 AstrBot 实例。',
      );
      return;
    }
    if (_loading && _loadingProfileId == profile.id) {
      return;
    }
    final profileId = profile.id;
    final epoch = ++_loadEpoch;
    _loading = true;
    _loadingProfileId = profileId;
    bool isCurrent() =>
        mounted && epoch == _loadEpoch && _isActiveProfile(profileId);
    try {
      final client = await _ref.read(apiClientProvider.future);
      if (!isCurrent()) {
        return;
      }
      if (client == null) {
        state = state.copyWith(
          loading: false,
          error: '尚未配置可用的 AstrBot 实例。',
        );
        return;
      }
      if (state.loadedProfileId != profileId) {
        state = MarketState(loadedProfileId: profileId);
      }
      if (state.catalog == null) {
        final cached = await _readCache(profileId);
        if (!isCurrent()) {
          return;
        }
        if (cached != null) {
          state = state.copyWith(
            catalog: cached.catalog,
            fetchedAt: cached.fetchedAt,
            fromCache: true,
            filtered: _filter(
              cached.catalog,
              state.query,
              state.category,
              state.sort,
            ),
          );
          _recomputeLinks();
        }
      }
      if (!isCurrent()) {
        return;
      }
      state = state.copyWith(
        loading: state.catalog == null,
        clearError: true,
      );

      await _loadInstalled(client, profileId: profileId);
      if (!isCurrent()) {
        return;
      }

      final stale = state.fetchedAt == null ||
          DateTime.now().difference(state.fetchedAt!) > _staleAfter;
      final recentlyFetched = _lastFetchAt != null &&
          _lastFetchProfileId == profileId &&
          DateTime.now().difference(_lastFetchAt!) < _refreshThrottle;
      final shouldFetch = forceRefresh ||
          state.catalog == null ||
          (state.fromCache && stale) ||
          (state.fromCache && !recentlyFetched);
      if (shouldFetch) {
        await _fetch(
          client,
          profileId,
          forceRefresh: forceRefresh,
          epoch: epoch,
        );
      }
    } finally {
      if (epoch == _loadEpoch) {
        _loading = false;
        _loadingProfileId = null;
        if (mounted) {
          state = state.copyWith(loading: false, refreshing: false);
        }
      }
    }
  }

  Future<void> refresh() async {
    final profileId = _ref.read(activeProfileProvider)?.id;
    final last = _lastFetchAt;
    if (profileId != null &&
        last != null &&
        _lastFetchProfileId == profileId &&
        DateTime.now().difference(last) < _refreshThrottle &&
        !state.unsupported &&
        state.error == null) {
      await load();
      return;
    }
    await load(forceRefresh: true);
  }

  Future<void> _fetch(
    AstrBotApiClient client,
    String profileId, {
    required bool forceRefresh,
    required int epoch,
  }) async {
    bool isCurrent() =>
        mounted && epoch == _loadEpoch && _isActiveProfile(profileId);
    if (!isCurrent()) {
      return;
    }
    _lastFetchAt = DateTime.now();
    _lastFetchProfileId = profileId;
    state = state.copyWith(
      loading: state.catalog == null,
      refreshing: state.catalog != null,
      clearError: true,
    );
    try {
      final fetch = await client.fetchPluginMarket(forceRefresh: forceRefresh);
      if (!isCurrent()) {
        return;
      }
      state = state.copyWith(
        catalog: fetch.catalog,
        filtered: _filter(
          fetch.catalog,
          state.query,
          state.category,
          state.sort,
        ),
        fetchedAt: fetch.fetchedAt,
        fromCache: false,
        unsupported: false,
        loading: false,
        refreshing: false,
        clearError: true,
      );
      _recomputeLinks();
      unawaited(
        _ref
            .read(pluginMarketCacheProvider)
            .write(profileId, fetch.bytes, fetch.fetchedAt),
      );
    } on ApiException catch (error) {
      if (!isCurrent()) {
        return;
      }
      final unsupported = error.statusCode == 404;
      state = state.copyWith(
        loading: false,
        refreshing: false,
        unsupported: unsupported || state.unsupported,
        error: unsupported ? null : error.message,
      );
    } catch (error) {
      if (!isCurrent()) {
        return;
      }
      state = state.copyWith(
        loading: false,
        refreshing: false,
        error: error.toString(),
      );
    }
  }

  Future<_CachedCatalog?> _readCache(String profileId) async {
    final entry = await _ref.read(pluginMarketCacheProvider).read(profileId);
    if (entry == null) {
      return null;
    }
    final parsed = await MarketCatalog.parseAsync(entry.bytes);
    if (parsed.catalog == null) {
      return null;
    }
    return _CachedCatalog(parsed.catalog!, entry.fetchedAt);
  }

  Future<void> _loadInstalled(
    AstrBotApiClient client, {
    String? profileId,
  }) async {
    try {
      final plugins = await client.fetchPlugins();
      if (!mounted) {
        return;
      }
      if (profileId != null && !_isActiveProfile(profileId)) {
        return;
      }
      state = state.copyWith(installed: plugins);
      _recomputeLinks();
    } on ApiException {
      // Keep the previous installed snapshot; market browsing still works.
    } catch (_) {
      // Ignore unexpected parse errors so the market itself still loads.
    }
  }

  void _recomputeLinks() {
    final catalog = state.catalog;
    if (catalog == null) {
      return;
    }
    final byId = <String, InstalledMarketLink>{};
    final byKey = <String, InstalledMarketLink>{};
    for (final installed in state.installed) {
      final market = catalog.matchInstalled(installed);
      if (market == null) {
        continue;
      }
      final link = buildMarketLink(market, installed);
      byId[installed.id] = link;
      byKey[market.key] = link;
    }
    state = state.copyWith(
      linksByInstalledId: byId,
      linksByKey: byKey,
    );
  }

  void setQuery(String query) {
    final filtered = _filter(state.catalog, query, state.category, state.sort);
    state = state.copyWith(query: query, filtered: filtered, visibleCount: 20);
  }

  void setCategory(String? category) {
    final filtered = _filter(state.catalog, state.query, category, state.sort);
    state = state.copyWith(
      category: category,
      clearCategory: category == null,
      filtered: filtered,
      visibleCount: 20,
    );
  }

  void setSort(MarketSort sort) {
    final filtered = _filter(state.catalog, state.query, state.category, sort);
    state = state.copyWith(sort: sort, filtered: filtered, visibleCount: 20);
  }

  void loadMore() {
    if (!state.hasMore) {
      return;
    }
    state = state.copyWith(visibleCount: state.visibleCount + 20);
  }

  void clearFilters() {
    final filtered = _filter(state.catalog, '', null, state.sort);
    state = state.copyWith(
      query: '',
      clearCategory: true,
      filtered: filtered,
      visibleCount: 20,
    );
  }

  void clearError() => state = state.copyWith(clearError: true);

  void setInstallSheetOpen(bool open) =>
      state = state.copyWith(installSheetOpen: open);

  void clearSession() =>
      state = state.copyWith(clearSession: true, installSheetOpen: false);

  Future<void> startInstall(MarketPlugin plugin, {bool enable = true}) async {
    if (state.session != null || state.writeBusy) {
      return;
    }
    if (!plugin.isCompatible) {
      return;
    }
    var session = MarketSession(
      kind: MarketSessionKind.install,
      plugin: plugin,
      startedAt: DateTime.now(),
      phase: MarketSessionPhase.running,
      enableOnSuccess: enable,
    );
    state = state.copyWith(session: session, clearHighlight: true);
    final client = await _ref.read(apiClientProvider.future);
    if (client == null) {
      state = state.copyWith(
        session: session.copyWith(
          phase: MarketSessionPhase.failed,
          message: '尚未配置可用的 AstrBot 实例。',
        ),
      );
      return;
    }
    try {
      await client.installMarketPlugin(plugin);
      final match = await _reconcile(client, plugin);
      if (match == null) {
        session = session.copyWith(
          phase: MarketSessionPhase.unknown,
          message: '安装已提交，插件列表尚未刷新。稍后在插件列表查看即可。',
        );
      } else {
        var result = match;
        String? enableError;
        if (enable && !match.enabled) {
          try {
            await client.setPluginEnabled(match.id, true);
            result = match.copyWith(enabled: true);
            await _loadInstalled(client);
          } on ApiException catch (error) {
            enableError = error.message;
          }
        }
        session = session.copyWith(
          phase: MarketSessionPhase.success,
          result: result,
          enableError: enableError,
        );
      }
      if (mounted) {
        state = state.copyWith(
          session: session,
          highlightKey: plugin.key,
        );
      }
      unawaited(_reloadOps());
    } on ApiException catch (error) {
      final phase = error.isNetworkError
          ? MarketSessionPhase.unknown
          : MarketSessionPhase.failed;
      if (mounted) {
        state = state.copyWith(
          session: session.copyWith(
            phase: phase,
            message: _mutationMessage(error),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        state = state.copyWith(
          session: session.copyWith(
            phase: MarketSessionPhase.failed,
            message: error.toString(),
          ),
        );
      }
    }
  }

  Future<void> startUpdate(MarketPlugin market, PluginInfo installed) async {
    if (state.session != null || state.writeBusy) {
      return;
    }
    var session = MarketSession(
      kind: MarketSessionKind.update,
      plugin: market,
      previous: installed,
      startedAt: DateTime.now(),
      phase: MarketSessionPhase.running,
    );
    state = state.copyWith(session: session);
    final client = await _ref.read(apiClientProvider.future);
    if (client == null) {
      state = state.copyWith(
        session: session.copyWith(
          phase: MarketSessionPhase.failed,
          message: '尚未配置可用的 AstrBot 实例。',
        ),
      );
      return;
    }
    try {
      await client.updatePlugin(installed.apiHandle);
      final match = await _reconcile(client, market);
      session = session.copyWith(
        phase: match == null
            ? MarketSessionPhase.unknown
            : MarketSessionPhase.success,
        result: match ?? installed,
        message: match == null ? '更新已提交，插件列表尚未刷新。稍后在插件列表查看即可。' : null,
      );
      if (mounted) {
        state = state.copyWith(session: session);
      }
      unawaited(_reloadOps());
    } on ApiException catch (error) {
      final phase = error.isNetworkError
          ? MarketSessionPhase.unknown
          : MarketSessionPhase.failed;
      if (mounted) {
        state = state.copyWith(
          session: session.copyWith(
            phase: phase,
            message: _mutationMessage(error),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        state = state.copyWith(
          session: session.copyWith(
            phase: MarketSessionPhase.failed,
            message: error.toString(),
          ),
        );
      }
    }
  }

  Future<void> setSessionEnabled(bool enabled) async {
    final session = state.session;
    final result = session?.result;
    if (session == null || result == null || session.enabling) {
      return;
    }
    final client = await _ref.read(apiClientProvider.future);
    if (client == null) {
      return;
    }
    state = state.copyWith(
      session: session.copyWith(
        enabling: true,
        enableOnSuccess: enabled,
        clearEnableError: true,
      ),
    );
    try {
      await client.setPluginEnabled(result.id, enabled);
      final next = state.session?.copyWith(
        enabling: false,
        result: result.copyWith(enabled: enabled),
        clearEnableError: true,
      );
      if (mounted && next != null) {
        state = state.copyWith(session: next);
      }
      await _loadInstalled(client);
      unawaited(_reloadOps());
    } on ApiException catch (error) {
      final next = state.session?.copyWith(
        enabling: false,
        enableError: error.message,
      );
      if (mounted && next != null) {
        state = state.copyWith(session: next);
      }
    }
  }

  Future<String?> setInstalledEnabled(PluginInfo plugin, bool enabled) async {
    final client = await _ref.read(apiClientProvider.future);
    if (client == null) {
      return '尚未配置可用的 AstrBot 实例。';
    }
    try {
      await client.setPluginEnabled(plugin.id, enabled);
      await _loadInstalled(client);
      unawaited(_reloadOps());
      return null;
    } on ApiException catch (error) {
      return _mutationMessage(error);
    }
  }

  Future<String?> reloadInstalled(PluginInfo plugin) async {
    final client = await _ref.read(apiClientProvider.future);
    if (client == null) {
      return '尚未配置可用的 AstrBot 实例。';
    }
    try {
      await client.reloadPlugin(plugin.id);
      await _loadInstalled(client);
      final session = state.session;
      if (session?.result?.id == plugin.id) {
        for (final refreshed in state.installed) {
          if (refreshed.id == plugin.id) {
            state = state.copyWith(
              session: session!.copyWith(result: refreshed),
            );
            break;
          }
        }
      }
      return null;
    } on ApiException catch (error) {
      return _mutationMessage(error);
    }
  }

  Future<String?> uninstall(
    PluginInfo plugin, {
    bool deleteConfig = false,
    bool deleteData = false,
  }) async {
    if (state.writeBusy) {
      return '另一个操作正在进行，请稍候。';
    }
    final client = await _ref.read(apiClientProvider.future);
    if (client == null) {
      return '尚未配置可用的 AstrBot 实例。';
    }
    state = state.copyWith(writeBusy: true, clearError: true);
    try {
      await client.uninstallPlugin(
        plugin.apiHandle,
        deleteConfig: deleteConfig,
        deleteData: deleteData,
      );
      await _loadInstalled(client);
      unawaited(_reloadOps());
      return null;
    } on ApiException catch (error) {
      return _mutationMessage(error);
    } finally {
      if (mounted) {
        state = state.copyWith(writeBusy: false);
      }
    }
  }

  Future<String?> readmeFor(PluginInfo plugin) async {
    final client = await _ref.read(apiClientProvider.future);
    if (client == null) {
      throw ApiException(message: '尚未配置可用的 AstrBot 实例。');
    }
    return client.fetchPluginReadme(plugin.apiHandle);
  }

  Future<String?> changelogFor(PluginInfo plugin) async {
    final client = await _ref.read(apiClientProvider.future);
    if (client == null) {
      throw ApiException(message: '尚未配置可用的 AstrBot 实例。');
    }
    return client.fetchPluginChangelog(plugin.apiHandle);
  }

  Future<PluginInfo?> _reconcile(
    AstrBotApiClient client,
    MarketPlugin market,
  ) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(
          Duration(milliseconds: attempt == 1 ? 800 : 1600),
        );
      }
      try {
        final plugins = await client.fetchPlugins();
        if (!mounted) {
          return null;
        }
        state = state.copyWith(installed: plugins);
        _recomputeLinks();
        final catalog = state.catalog;
        if (catalog == null) {
          return null;
        }
        for (final plugin in plugins) {
          if (catalog.matchInstalled(plugin)?.key == market.key) {
            return plugin;
          }
        }
      } catch (_) {
        // Retry while the server finishes writing the plugin directory.
      }
    }
    return null;
  }

  Future<void> _reloadOps() async {
    try {
      await _ref.read(opsControllerProvider.notifier).load(silent: true);
    } catch (_) {
      // Ops refresh is best-effort; the market keeps its own installed view.
    }
  }

  static String _mutationMessage(ApiException error) {
    if (error.statusCode == 404) {
      return '当前 AstrBot 版本不支持此操作，请升级实例后重试。';
    }
    return error.message;
  }

  static List<MarketPlugin> _filter(
    MarketCatalog? catalog,
    String query,
    String? category,
    MarketSort sort,
  ) {
    if (catalog == null) {
      return const [];
    }
    final trimmed = query.trim();
    final items = catalog.plugins.where((plugin) {
      if (category != null && plugin.category != category) {
        return false;
      }
      if (trimmed.isNotEmpty && !plugin.matches(trimmed)) {
        return false;
      }
      return true;
    }).toList();
    items.sort(switch (sort) {
      MarketSort.popular => (MarketPlugin a, MarketPlugin b) {
          final byDownload = b.downloads.compareTo(a.downloads);
          if (byDownload != 0) {
            return byDownload;
          }
          return a.displayName.toLowerCase().compareTo(
                b.displayName.toLowerCase(),
              );
        },
      MarketSort.stars => (MarketPlugin a, MarketPlugin b) {
          final byStars = b.stars.compareTo(a.stars);
          if (byStars != 0) {
            return byStars;
          }
          return b.downloads.compareTo(a.downloads);
        },
      MarketSort.name => (MarketPlugin a, MarketPlugin b) =>
          a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
    });
    return items;
  }
}

final marketControllerProvider =
    StateNotifierProvider<MarketController, MarketState>((ref) {
  return MarketController(ref);
});

class _CachedCatalog {
  const _CachedCatalog(this.catalog, this.fetchedAt);

  final MarketCatalog catalog;
  final DateTime fetchedAt;
}
