import 'dart:async';
import 'dart:convert';

import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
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
                  ModelInfo.fromJson(Map<String, dynamic>.from(item)),
            ]
          : const [],
    );
  }
}

class _CacheEntry {
  const _CacheEntry({
    required this.snapshot,
    required this.fetchedAt,
  });

  final ChatConfigSnapshot snapshot;
  final DateTime fetchedAt;

  Map<String, dynamic> toJson() => {
        'fetchedAt': fetchedAt.toIso8601String(),
        'snapshot': snapshot.toJson(),
      };

  factory _CacheEntry.fromJson(Map<String, dynamic> json) {
    final fetchedRaw = json['fetchedAt']?.toString();
    final snapshotRaw = json['snapshot'];
    return _CacheEntry(
      fetchedAt: fetchedRaw == null || fetchedRaw.isEmpty
          ? DateTime.fromMillisecondsSinceEpoch(0)
          : (DateTime.tryParse(fetchedRaw) ??
              DateTime.fromMillisecondsSinceEpoch(0)),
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

  /// Wire [SharedPreferences] during [AppBootstrap.load] so reads can hydrate
  /// synchronously after the first bind.
  static void bind(SharedPreferences preferences) {
    _prefs = preferences;
    if (!_diskHydrated) {
      _hydrateFromDisk();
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

  static List<ModelInfo>? readModels(
    String profileId, {
    bool allowStale = true,
  }) =>
      read(profileId, allowStale: allowStale)?.models;

  static void write(String profileId, ChatConfigSnapshot snapshot) {
    final entry = _CacheEntry(
      snapshot: snapshot,
      fetchedAt: DateTime.now(),
    );
    _byProfile[profileId] = entry;
    unawaited(_persistDisk());
  }

  static void writeModels(String profileId, List<ModelInfo> models) {
    final existing = read(profileId);
    write(
      profileId,
      ChatConfigSnapshot(
        configs: existing?.configs ?? const [],
        models: models,
      ),
    );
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
    } else {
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

ModelInfo _retagModel(ModelInfo model, ProviderInfo provider) => ModelInfo(
      id: model.id,
      name: model.name,
      providerId: provider.id,
      providerName: provider.name,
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
        modelsBySource[entry.key] = const [];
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

/// Fetches configs + models and stores them under [profileId].
Future<ChatConfigSnapshot> refreshChatConfigCatalog({
  required AstrBotApiClient client,
  required String profileId,
}) async {
  final results = await Future.wait([
    client.fetchConfigProfiles(),
    loadAllProviderModels(client),
  ]);
  final snapshot = ChatConfigSnapshot(
    configs: results[0] as List<ChatConfigProfile>,
    models: results[1] as List<ModelInfo>,
  );
  ChatConfigCatalogCache.write(profileId, snapshot);
  return snapshot;
}
