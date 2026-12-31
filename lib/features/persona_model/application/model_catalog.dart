import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueChanged;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/models/capability_status.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Chat-config snapshot shared by the config sheet, regenerate sheet, and
/// background prefetch.
class ChatConfigSnapshot {
  const ChatConfigSnapshot({
    required this.configs,
    required this.models,
  });

  final List<ChatConfigProfile> configs;
  final List<ModelInfo> models;

  Map<String, dynamic> toJson() => {
        'configs': configs.map((item) => item.toJson()).toList(),
        'models': models.map((item) => item.toJson()).toList(),
      };

  factory ChatConfigSnapshot.fromJson(Map<String, dynamic> json) {
    final configsRaw = json['configs'];
    final modelsRaw = json['models'];
    return ChatConfigSnapshot(
      configs: configsRaw is List
          ? [
              for (final item in configsRaw)
                if (item is Map)
                  ChatConfigProfile.fromJson(Map<String, dynamic>.from(item)),
            ]
          : const [],
      models: modelsRaw is List
          ? [
              for (final item in modelsRaw)
                if (item is Map)
                  _normalizeCachedModel(
                    ModelInfo.fromJson(Map<String, dynamic>.from(item)),
                  ),
            ]
          : const [],
    );
  }
}

class _CacheEntry {
  const _CacheEntry({
    required this.snapshot,
    required this.fetchedAt,
    DateTime? configsFetchedAt,
    DateTime? modelsFetchedAt,
  })  : configsFetchedAt = configsFetchedAt ?? fetchedAt,
        modelsFetchedAt = modelsFetchedAt ?? fetchedAt;

  final ChatConfigSnapshot snapshot;
  final DateTime fetchedAt;
  final DateTime configsFetchedAt;
  final DateTime modelsFetchedAt;

  Map<String, dynamic> toJson() => {
        'fetchedAt': fetchedAt.toIso8601String(),
        'configsFetchedAt': configsFetchedAt.toIso8601String(),
        'modelsFetchedAt': modelsFetchedAt.toIso8601String(),
        'snapshot': snapshot.toJson(),
      };

  factory _CacheEntry.fromJson(Map<String, dynamic> json) {
    final fetchedRaw = json['fetchedAt']?.toString();
    final fallback = fetchedRaw == null || fetchedRaw.isEmpty
        ? DateTime.fromMillisecondsSinceEpoch(0)
        : (DateTime.tryParse(fetchedRaw) ??
            DateTime.fromMillisecondsSinceEpoch(0));
    final configsRaw = json['configsFetchedAt']?.toString();
    final modelsRaw = json['modelsFetchedAt']?.toString();
    final snapshotRaw = json['snapshot'];
    return _CacheEntry(
      fetchedAt: fallback,
      configsFetchedAt: configsRaw == null || configsRaw.isEmpty
          ? fallback
          : (DateTime.tryParse(configsRaw) ?? fallback),
      modelsFetchedAt: modelsRaw == null || modelsRaw.isEmpty
          ? fallback
          : (DateTime.tryParse(modelsRaw) ?? fallback),
      snapshot: snapshotRaw is Map
          ? ChatConfigSnapshot.fromJson(Map<String, dynamic>.from(snapshotRaw))
          : const ChatConfigSnapshot(configs: [], models: []),
    );
  }
}

/// Profile-scoped catalog cache that survives process death.
///
/// Memory alone was cleared on every app restart, so opening 对话配置 always
/// waited on provider-source round-trips. Disk-backed entries paint instantly
/// on cold start; [isFresh] still gates whether a silent network refresh is
/// skipped.
class ChatConfigCatalogCache {
  ChatConfigCatalogCache._();

  /// Skip network when the entry is newer than this.
  static const Duration ttl = Duration(minutes: 15);

  /// Drop disk entries older than this so a dead catalog cannot linger forever.
  static const Duration maxAge = Duration(days: 7);

  static const String _prefsKey = 'chat_config_catalog_v1';

  static final Map<String, _CacheEntry> _byProfile = {};
  static SharedPreferences? _prefs;
  static bool _diskHydrated = false;

  /// Wire [SharedPreferences] during [AppBootstrap.load] so reads hydrate
  /// lazily on first access without blocking frame 1 on JSON decoding.
  static void bind(SharedPreferences preferences) {
    if (!identical(_prefs, preferences)) {
      _prefs = preferences;
      _diskHydrated = false;
    }
  }

  static void _hydrateFromDisk() {
    final prefs = _prefs;
    if (prefs == null || _diskHydrated) {
      return;
    }
    _diskHydrated = true;
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) {
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return;
      }
      decoded.forEach((key, value) {
        if (value is! Map) {
          return;
        }
        final entry = _CacheEntry.fromJson(Map<String, dynamic>.from(value));
        if (_isExpired(entry)) {
          return;
        }
        _byProfile.putIfAbsent(key.toString(), () => entry);
      });
    } catch (_) {
      // Ignore corrupted cache; next write will replace it.
    }
  }

  static bool _isFresh(_CacheEntry entry) =>
      DateTime.now().difference(entry.fetchedAt) <= ttl;

  static bool _isExpired(_CacheEntry entry) =>
      DateTime.now().difference(entry.fetchedAt) > maxAge;

  static ChatConfigSnapshot? read(String profileId, {bool allowStale = true}) {
    _hydrateFromDisk();
    final entry = _byProfile[profileId];
    if (entry == null || _isExpired(entry)) {
      if (entry != null) {
        _byProfile.remove(profileId);
      }
      return null;
    }
    if (!allowStale && !_isFresh(entry)) {
      return null;
    }
    return entry.snapshot;
  }

  static bool isFresh(String profileId) {
    _hydrateFromDisk();
    final entry = _byProfile[profileId];
    if (entry == null || _isExpired(entry)) {
      return false;
    }
    return _isFresh(entry);
  }

  static bool areConfigsFresh(String profileId) {
    _hydrateFromDisk();
    final entry = _byProfile[profileId];
    if (entry == null || _isExpired(entry)) {
      return false;
    }
    return entry.snapshot.configs.isNotEmpty &&
        DateTime.now().difference(entry.configsFetchedAt) <= ttl;
  }

  static bool areModelsFresh(String profileId) {
    _hydrateFromDisk();
    final entry = _byProfile[profileId];
    if (entry == null || _isExpired(entry)) {
      return false;
    }
    return entry.snapshot.models.isNotEmpty &&
        DateTime.now().difference(entry.modelsFetchedAt) <= ttl;
  }

  static List<ModelInfo>? readModels(
    String profileId, {
    bool allowStale = true,
  }) {
    _hydrateFromDisk();
    final entry = _byProfile[profileId];
    if (entry == null || _isExpired(entry)) {
      return null;
    }
    if (!allowStale &&
        DateTime.now().difference(entry.modelsFetchedAt) > ttl) {
      return null;
    }
    return entry.snapshot.models;
  }

  static void write(String profileId, ChatConfigSnapshot snapshot) {
    writeConfigs(profileId, snapshot.configs);
    writeModels(profileId, snapshot.models);
  }

  static void writeConfigs(String profileId, List<ChatConfigProfile> configs) {
    _hydrateFromDisk();
    final existingEntry = _byProfile[profileId];
    final existing = existingEntry?.snapshot;
    if (configs.isEmpty && existing != null && existing.configs.isNotEmpty) {
      return;
    }
    final now = DateTime.now();
    final entry = _CacheEntry(
      snapshot: ChatConfigSnapshot(
        configs: configs,
        models: existing?.models ?? const [],
      ),
      fetchedAt: now,
      configsFetchedAt: now,
      modelsFetchedAt: existingEntry?.modelsFetchedAt ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
    _byProfile[profileId] = entry;
    unawaited(_persistDisk());
  }

  static void writeModels(String profileId, List<ModelInfo> models) {
    _hydrateFromDisk();
    final existingEntry = _byProfile[profileId];
    final existing = existingEntry?.snapshot;
    if (models.isEmpty && existing != null && existing.models.isNotEmpty) {
      return;
    }
    final now = DateTime.now();
    final entry = _CacheEntry(
      snapshot: ChatConfigSnapshot(
        configs: existing?.configs ?? const [],
        models: models,
      ),
      fetchedAt: now,
      configsFetchedAt: existingEntry?.configsFetchedAt ??
          DateTime.fromMillisecondsSinceEpoch(0),
      modelsFetchedAt: now,
    );
    _byProfile[profileId] = entry;
    unawaited(_persistDisk());
  }

  static void writeModelsKeepingStamp(
    String profileId,
    List<ModelInfo> models, {
    DateTime? fetchedAt,
  }) {
    if (models.isEmpty) {
      return;
    }
    _hydrateFromDisk();
    final existingEntry = _byProfile[profileId];
    final existing = existingEntry?.snapshot;
    final stamp = fetchedAt ?? DateTime.now();
    _byProfile[profileId] = _CacheEntry(
      snapshot: ChatConfigSnapshot(
        configs: existing?.configs ?? const [],
        models: models,
      ),
      fetchedAt: stamp,
      configsFetchedAt: existingEntry?.configsFetchedAt ??
          DateTime.fromMillisecondsSinceEpoch(0),
      modelsFetchedAt: stamp,
    );
    unawaited(_persistDisk());
  }

  static Future<void> _persistDisk() async {
    final prefs = _prefs;
    if (prefs == null) {
      return;
    }
    final encoded = <String, dynamic>{};
    _byProfile.forEach((key, entry) {
      if (!_isExpired(entry)) {
        encoded[key] = entry.toJson();
      }
    });
    await prefs.setString(_prefsKey, jsonEncode(encoded));
  }

  static void invalidate([String? profileId]) {
    if (profileId == null) {
      _byProfile.clear();
      _diskHydrated = true;
    } else {
      _hydrateFromDisk();
      _byProfile.remove(profileId);
    }
    unawaited(_persistDisk());
  }

  /// Test-only: drop memory + disk.
  static void debugReset() {
    _byProfile.clear();
    _diskHydrated = false;
    final prefs = _prefs;
    if (prefs != null) {
      unawaited(prefs.remove(_prefsKey));
    }
  }

  /// Test-only: simulate process death while keeping SharedPreferences.
  static void debugClearMemory() {
    _byProfile.clear();
    _diskHydrated = false;
  }

  /// Test-only: await the in-flight disk write.
  static Future<void> debugFlush() => _persistDisk();
}

String _sourceKey(ProviderInfo provider) {
  final sourceId = provider.sourceId.trim();
  if (sourceId.isNotEmpty) {
    return 'src:$sourceId';
  }
  return 'id:${provider.id}';
}

ModelInfo _normalizeCachedModel(ModelInfo model) {
  final name = model.providerName;
  if (name == null || !name.contains(' · ')) {
    return model;
  }
  final provider = name.split(' · ').first.trim();
  if (provider.isEmpty) {
    return model;
  }
  return ModelInfo(
    id: model.id,
    name: model.name,
    providerId: model.providerId,
    providerName: provider,
    contextWindow: model.contextWindow,
    supportsThinking: model.supportsThinking,
  );
}

ModelInfo _retagModel(ModelInfo model, ProviderInfo provider) => ModelInfo(
      id: model.id,
      name: model.name,
      providerId: provider.id,
      providerName: provider.catalogLabel,
      contextWindow: model.contextWindow,
      supportsThinking: model.supportsThinking,
    );

/// Loads the full model catalog for every provider, fetching each unique
/// provider source at most once.
///
/// AstrBot's `/providers` list often has many configured providers that share
/// the same `provider_source_id`. Fetching `/provider-sources/{id}/models` once
/// per provider was the main reason the config sheet felt slow.
Future<List<ModelInfo>> loadAllProviderModels(
  AstrBotApiClient client, {
  List<ProviderInfo>? providers,
}) async {
  final list = providers ?? await client.fetchProviders();
  if (list.isEmpty) {
    return const [];
  }

  final bySource = <String, List<ProviderInfo>>{};
  for (final provider in list) {
    bySource.putIfAbsent(_sourceKey(provider), () => []).add(provider);
  }

  final modelsBySource = <String, List<ModelInfo>>{};
  await Future.wait(
    bySource.entries.map((entry) async {
      final representative = entry.value.first;
      if (representative.models.isNotEmpty) {
        modelsBySource[entry.key] = representative.models;
        return;
      }
      try {
        modelsBySource[entry.key] = await client.fetchProviderModels(
          representative,
        );
      } catch (_) {
        // Keep going so a single source failure cannot empty the catalog.
        // Callers that need partial/failed status use loadProviderModelsDetailed.
      }
    }),
  );

  final all = <ModelInfo>[];
  for (final provider in list) {
    final sourceModels = modelsBySource[_sourceKey(provider)] ?? const [];
    if (provider.models.isNotEmpty) {
      all.addAll(provider.models);
      continue;
    }
    for (final model in sourceModels) {
      all.add(_retagModel(model, provider));
    }
  }
  return all;
}

enum ModelRefreshStatus { success, partial, failed }

class ModelCatalogState {
  const ModelCatalogState({
    this.models = const [],
    this.modelsBySource = const {},
    this.failedSources = const {},
    this.syncedAt,
    this.lastRefreshStatus,
    this.refreshing = false,
    this.profileId,
    this.error,
    this.capability = CapabilityStatus.unknown,
  });

  final List<ModelInfo> models;
  final Map<String, List<ModelInfo>> modelsBySource;
  final Set<String> failedSources;
  final DateTime? syncedAt;
  final ModelRefreshStatus? lastRefreshStatus;
  final bool refreshing;
  final String? profileId;
  final String? error;
  final CapabilityStatus capability;

  ModelCatalogState copyWith({
    List<ModelInfo>? models,
    Map<String, List<ModelInfo>>? modelsBySource,
    Set<String>? failedSources,
    DateTime? syncedAt,
    ModelRefreshStatus? lastRefreshStatus,
    bool? refreshing,
    String? profileId,
    String? error,
    bool clearError = false,
    CapabilityStatus? capability,
  }) =>
      ModelCatalogState(
        models: models ?? this.models,
        modelsBySource: modelsBySource ?? this.modelsBySource,
        failedSources: failedSources ?? this.failedSources,
        syncedAt: syncedAt ?? this.syncedAt,
        lastRefreshStatus: lastRefreshStatus ?? this.lastRefreshStatus,
        refreshing: refreshing ?? this.refreshing,
        profileId: profileId ?? this.profileId,
        error: clearError ? null : (error ?? this.error),
        capability: capability ?? this.capability,
      );
}

class ModelRefreshResult {
  const ModelRefreshResult({
    required this.status,
    required this.models,
    required this.modelsBySource,
    required this.failedSources,
    this.error,
    this.capability = CapabilityStatus.available,
  });

  final ModelRefreshStatus status;
  final List<ModelInfo> models;
  final Map<String, List<ModelInfo>> modelsBySource;
  final Set<String> failedSources;
  final String? error;
  final CapabilityStatus capability;
}

String sourceKeyFor(ProviderInfo provider) => _sourceKey(provider);

bool modelsMatch(ModelInfo model, {String? providerId, String? modelId}) {
  if (modelId == null || modelId.isEmpty) {
    return false;
  }
  if (providerId != null && providerId.isNotEmpty) {
    return model.providerId == providerId && model.id == modelId;
  }
  return model.id == modelId;
}

ModelInfo? findModel(
  List<ModelInfo> models, {
  String? providerId,
  String? modelId,
  String? modelName,
}) {
  if (modelId != null && modelId.isNotEmpty) {
    for (final model in models) {
      if (modelsMatch(model, providerId: providerId, modelId: modelId)) {
        return model;
      }
    }
    if (providerId == null || providerId.isEmpty) {
      for (final model in models) {
        if (model.id == modelId) {
          return model;
        }
      }
    }
    return null;
  }
  if (modelName != null && modelName.isNotEmpty) {
    for (final model in models) {
      if (model.name == modelName &&
          (providerId == null ||
              providerId.isEmpty ||
              model.providerId == providerId)) {
        return model;
      }
    }
  }
  return null;
}

Future<ModelRefreshResult> loadProviderModelsDetailed(
  AstrBotApiClient client, {
  List<ProviderInfo>? providers,
  Map<String, List<ModelInfo>> previousBySource = const {},
  ValueChanged<List<ProviderInfo>>? onProvidersLoaded,
}) async {
  final List<ProviderInfo> list;
  try {
    list = providers ?? await client.fetchProviders();
    onProvidersLoaded?.call(list);
  } on ApiException catch (error) {
    return ModelRefreshResult(
      status: ModelRefreshStatus.failed,
      models: const [],
      modelsBySource: previousBySource,
      failedSources: const {},
      error: error.message,
      capability: capabilityFromStatusCode(error.statusCode),
    );
  } catch (error) {
    return ModelRefreshResult(
      status: ModelRefreshStatus.failed,
      models: const [],
      modelsBySource: previousBySource,
      failedSources: const {},
      error: error.toString(),
      capability: CapabilityStatus.unknown,
    );
  }

  if (list.isEmpty) {
    return const ModelRefreshResult(
      status: ModelRefreshStatus.success,
      models: [],
      modelsBySource: {},
      failedSources: {},
    );
  }

  final bySource = <String, List<ProviderInfo>>{};
  for (final provider in list) {
    bySource.putIfAbsent(_sourceKey(provider), () => []).add(provider);
  }

  final modelsBySource = <String, List<ModelInfo>>{
    for (final key in bySource.keys)
      if (previousBySource.containsKey(key)) key: previousBySource[key]!,
  };
  final failedSources = <String>{};
  var successCount = 0;
  var failCount = 0;

  await Future.wait(
    bySource.entries.map((entry) async {
      final representative = entry.value.firstWhere(
        (provider) => provider.models.isNotEmpty,
        orElse: () => entry.value.first,
      );
      if (representative.models.isNotEmpty) {
        modelsBySource[entry.key] = representative.models;
        successCount += 1;
        return;
      }
      try {
        final sourceId = representative.sourceId.trim();
        modelsBySource[entry.key] = sourceId.isNotEmpty
            ? await client.fetchProviderSourceModels(sourceId)
            : await client.fetchProviderModels(representative);
        successCount += 1;
      } catch (_) {
        failCount += 1;
        final previous = previousBySource[entry.key];
        if (previous == null || previous.isEmpty) {
          failedSources.add(entry.key);
          modelsBySource.remove(entry.key);
        } else {
          modelsBySource[entry.key] = previous;
        }
      }
    }),
  );

  final all = <ModelInfo>[];
  for (final provider in list) {
    final sourceModels = modelsBySource[_sourceKey(provider)] ?? const [];
    if (provider.models.isNotEmpty) {
      all.addAll(provider.models);
      continue;
    }
    for (final model in sourceModels) {
      all.add(_retagModel(model, provider));
    }
  }

  final ModelRefreshStatus status;
  if (failCount == 0) {
    status = ModelRefreshStatus.success;
  } else if (successCount == 0) {
    status = ModelRefreshStatus.failed;
  } else {
    status = ModelRefreshStatus.partial;
  }

  return ModelRefreshResult(
    status: status,
    models: all,
    modelsBySource: modelsBySource,
    failedSources: failedSources,
    error: status == ModelRefreshStatus.partial
        ? '部分模型源刷新失败'
        : (status == ModelRefreshStatus.failed ? '模型刷新失败' : null),
  );
}

/// Fetches configs + models concurrently and stores them under [profileId].
Future<ChatConfigSnapshot> refreshChatConfigCatalog({
  required AstrBotApiClient client,
  required String profileId,
}) async {
  final configsFuture = client.fetchConfigProfiles().then<List<ChatConfigProfile>>(
    (configs) {
      ChatConfigCatalogCache.writeConfigs(profileId, configs);
      return configs;
    },
    onError: (Object _) =>
        ChatConfigCatalogCache.read(profileId)?.configs ?? const [],
  );
  final modelsFuture = loadProviderModelsDetailed(client);
  final results = await Future.wait<Object>([configsFuture, modelsFuture]);
  final configs = results[0] as List<ChatConfigProfile>;
  final detailed = results[1] as ModelRefreshResult;
  if (detailed.status != ModelRefreshStatus.failed &&
      detailed.models.isNotEmpty) {
    ChatConfigCatalogCache.writeModels(profileId, detailed.models);
  }
  return ChatConfigSnapshot(
    configs: configs,
    models: detailed.models.isNotEmpty
        ? detailed.models
        : (ChatConfigCatalogCache.readModels(profileId) ?? const []),
  );
}

class ModelCatalogController extends StateNotifier<ModelCatalogState> {
  ModelCatalogController(this._ref) : super(const ModelCatalogState());

  final Ref _ref;
  Future<ModelRefreshResult>? _inFlight;
  int _generation = 0;

  Future<void> ensureLoaded({bool forceRefresh = false}) async {
    final profileId = _ref.read(activeProfileProvider)?.id;
    if (profileId == null) {
      return;
    }
    if (state.profileId != profileId) {
      _sourceByProviderId.clear();
      final cached = ChatConfigCatalogCache.readModels(profileId) ?? const [];
      state = ModelCatalogState(
        models: cached,
        profileId: profileId,
        capability: cached.isEmpty
            ? CapabilityStatus.unknown
            : CapabilityStatus.available,
      );
    }
    if (!forceRefresh &&
        ChatConfigCatalogCache.areModelsFresh(profileId) &&
        state.models.isNotEmpty) {
      return;
    }
    await refresh(bypassTtl: forceRefresh);
  }

  Future<ModelRefreshResult> refresh({bool bypassTtl = true}) {
    final pending = _inFlight;
    if (pending != null) {
      return pending;
    }
    final future = _refresh(bypassTtl: bypassTtl);
    _inFlight = future;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    });
  }

  Future<ModelRefreshResult> _refresh({required bool bypassTtl}) async {
    final profileId = _ref.read(activeProfileProvider)?.id;
    final client = await _ref.read(apiClientProvider.future);
    if (profileId == null || client == null) {
      return const ModelRefreshResult(
        status: ModelRefreshStatus.failed,
        models: [],
        modelsBySource: {},
        failedSources: {},
        error: '尚未配置可用的实例。',
        capability: CapabilityStatus.unknown,
      );
    }
    if (!bypassTtl &&
        ChatConfigCatalogCache.areModelsFresh(profileId) &&
        state.models.isNotEmpty) {
      return ModelRefreshResult(
        status: state.lastRefreshStatus ?? ModelRefreshStatus.success,
        models: state.models,
        modelsBySource: state.modelsBySource,
        failedSources: state.failedSources,
      );
    }

    final generation = ++_generation;
    state = state.copyWith(
      refreshing: true,
      profileId: profileId,
      clearError: true,
    );
    List<ProviderInfo>? loadedProviders;
    final result = await loadProviderModelsDetailed(
      client,
      previousBySource: state.modelsBySource,
      onProvidersLoaded: (list) => loadedProviders = list,
    );
    if (generation != _generation ||
        _ref.read(activeProfileProvider)?.id != profileId) {
      return result;
    }
    if (loadedProviders != null) {
      rememberProviderSources(loadedProviders!);
    }

    if (result.status == ModelRefreshStatus.failed) {
      state = state.copyWith(
        refreshing: false,
        lastRefreshStatus: ModelRefreshStatus.failed,
        error: result.error ?? '模型刷新失败',
        capability: result.capability,
      );
      return result;
    }

    final nextModels = result.models.isNotEmpty ? result.models : state.models;
    if (nextModels.isNotEmpty) {
      ChatConfigCatalogCache.writeModels(profileId, nextModels);
    }
    state = ModelCatalogState(
      models: nextModels,
      modelsBySource: result.modelsBySource,
      failedSources: result.failedSources,
      syncedAt: DateTime.now(),
      lastRefreshStatus: result.status,
      refreshing: false,
      profileId: profileId,
      error: result.status == ModelRefreshStatus.partial ? '部分模型源刷新失败' : null,
      capability: nextModels.isEmpty
          ? CapabilityStatus.empty
          : CapabilityStatus.available,
    );
    return result;
  }

  final Map<String, String> _sourceByProviderId = {};

  bool isCurrentModelStale({
    String? providerId,
    String? modelId,
    String? modelName,
  }) {
    if ((modelId == null || modelId.isEmpty) &&
        (modelName == null || modelName.isEmpty)) {
      return false;
    }
    final match = findModel(
      state.models,
      providerId: providerId,
      modelId: modelId,
      modelName: modelName,
    );
    if (match != null) {
      return false;
    }
    if (state.lastRefreshStatus == ModelRefreshStatus.partial &&
        providerId != null &&
        providerId.isNotEmpty) {
      final source = _sourceByProviderId[providerId];
      if (source != null && state.failedSources.contains(source)) {
        return false;
      }
    }
    return state.models.isNotEmpty ||
        state.lastRefreshStatus == ModelRefreshStatus.success;
  }

  void rememberProviderSources(List<ProviderInfo> providers) {
    _sourceByProviderId
      ..clear()
      ..addEntries([
        for (final provider in providers)
          MapEntry(provider.id, sourceKeyFor(provider)),
      ]);
  }
}

final modelCatalogProvider =
    StateNotifierProvider<ModelCatalogController, ModelCatalogState>((ref) {
  final controller = ModelCatalogController(ref);
  ref.listen<String?>(
    activeProfileProvider.select((profile) => profile?.id),
    (previous, next) {
      if (previous != next) {
        unawaited(controller.ensureLoaded());
      }
    },
  );
  return controller;
});
