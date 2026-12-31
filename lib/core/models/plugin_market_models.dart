import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:oh_my_astrbot/core/models/ops_models.dart';

/// A category exposed by the plugin registry `$meta.categories` block.
class MarketCategory {
  const MarketCategory({required this.id, required this.label});

  final String id;
  final String label;

  static const labels = <String, String>{
    'utility': '实用工具',
    'ai_context': 'AI 对话',
    'entertainment': '娱乐',
    'game': '游戏',
    'media': '媒体',
    'productivity': '效率',
    'integration': '外部集成',
    'platform_adapter': '平台适配器',
    'provider_adapter': '提供商适配器',
    'other': '其他',
  };

  static MarketCategory? tryParse(dynamic raw) {
    if (raw is Map) {
      final id = (raw['id'] ?? raw['name'] ?? raw['key'])?.toString().trim();
      if (id == null || id.isEmpty) {
        return null;
      }
      final label = (raw['display_name'] ?? raw['label'] ?? raw['name'])
              ?.toString()
              .trim() ??
          '';
      return MarketCategory(
        id: id,
        label: label.isNotEmpty ? label : (labels[id] ?? id),
      );
    }
    if (raw is String && raw.trim().isNotEmpty) {
      final id = raw.trim();
      return MarketCategory(id: id, label: labels[id] ?? id);
    }
    return null;
  }
}

/// One entry of the AstrBot plugin market.
///
/// [key] is the registry key (`author/name`) and is the only stable identity:
/// display names are duplicated across the market and must never be used for
/// matching.
class MarketPlugin {
  MarketPlugin({
    required this.key,
    required this.author,
    required this.name,
    required this.displayName,
    this.version,
    this.description,
    this.repo,
    this.downloadUrl,
    this.logoUrl,
    this.tags = const [],
    this.category,
    this.supportPlatforms = const [],
    this.astrbotVersion,
    this.versionSupported = true,
    this.supportMessage,
    this.stars = 0,
    this.downloads = 0,
    this.updatedAt,
    this.changelogUrl,
  }) : searchBlob = _buildSearchBlob(
          key: key,
          author: author,
          name: name,
          displayName: displayName,
          description: description,
          tags: tags,
        );

  factory MarketPlugin.fromMap(String key, Map raw) {
    final map =
        raw is Map<String, dynamic> ? raw : Map<String, dynamic>.from(raw);
    final slash = key.indexOf('/');
    final keyAuthor = slash > 0 ? key.substring(0, slash) : '';
    final keyName = slash > 0 ? key.substring(slash + 1) : key;
    final author = _string(map['author']) ?? keyAuthor;
    final name = _string(map['name']) ?? keyName;
    final display = _string(map['display_name']);
    final logo = _string(map['logo']);
    return MarketPlugin(
      key: key,
      author: author,
      name: name,
      displayName: display ?? (name.isEmpty ? key : name),
      version: _string(map['version']),
      description: _string(map['desc']) ?? _string(map['description']),
      repo: _string(map['repo']),
      downloadUrl: _string(map['download_url']),
      logoUrl: logo != null && (logo.startsWith('http') || logo.startsWith('/'))
          ? logo
          : null,
      tags: _stringList(map['tags']),
      category: _string(map['category']),
      supportPlatforms: _stringList(map['support_platforms']),
      astrbotVersion: _string(map['astrbot_version']),
      versionSupported: map['astrbot_version_supported'] != false,
      supportMessage: _string(map['astrbot_support_message']),
      stars: _intValue(map['stars']),
      downloads: _intValue(map['download_count']),
      updatedAt: _dateValue(map['updated_at']),
      changelogUrl: _string(map['changelog_url']),
    );
  }

  final String key;
  final String author;
  final String name;
  final String displayName;
  final String? version;
  final String? description;
  final String? repo;
  final String? downloadUrl;
  final String? logoUrl;
  final List<String> tags;
  final String? category;
  final List<String> supportPlatforms;
  final String? astrbotVersion;
  final bool versionSupported;
  final String? supportMessage;
  final int stars;
  final int downloads;
  final DateTime? updatedAt;
  final String? changelogUrl;

  /// Lower-cased haystack used by the local search filter.
  final String searchBlob;

  bool get isCompatible => versionSupported;

  String get installDirectory => 'plugins/$name';

  bool matches(String query) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) {
      return true;
    }
    return searchBlob.contains(normalized);
  }

  static String _buildSearchBlob({
    required String key,
    required String author,
    required String name,
    required String displayName,
    required String? description,
    required List<String> tags,
  }) {
    return [
      key,
      author,
      name,
      displayName,
      if (description != null) description,
      ...tags,
    ].join('\n').toLowerCase();
  }

  static String? _string(dynamic value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }

  static List<String> _stringList(dynamic value) {
    if (value is! List) {
      return const [];
    }
    return [
      for (final item in value)
        if (item?.toString().trim().isNotEmpty == true) item.toString().trim(),
    ];
  }

  static int _intValue(dynamic value) {
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value) ?? 0;
    }
    return 0;
  }

  static DateTime? _dateValue(dynamic value) {
    if (value is String) {
      return DateTime.tryParse(value);
    }
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt() * 1000);
    }
    return null;
  }
}

/// Result of parsing one `/plugins/market` response.
class MarketParseResult {
  const MarketParseResult.success(MarketCatalog this.catalog) : error = null;

  const MarketParseResult.failure(String this.error) : catalog = null;

  final MarketCatalog? catalog;
  final String? error;
}

/// Immutable index over every market entry of one registry snapshot.
class MarketCatalog {
  MarketCatalog({
    required List<MarketPlugin> plugins,
    required List<MarketCategory> categories,
  })  : plugins = List.unmodifiable(plugins),
        categories = List.unmodifiable(categories) {
    for (final plugin in this.plugins) {
      byKey[plugin.key] = plugin;
      if (plugin.name.isNotEmpty) {
        nameCounts[plugin.name] = (nameCounts[plugin.name] ?? 0) + 1;
        byName[plugin.name] = plugin;
      }
      final repo = normalizeRepoUrl(plugin.repo);
      if (repo != null) {
        (byRepo[repo] ??= <MarketPlugin>[]).add(plugin);
      }
    }
  }

  final List<MarketPlugin> plugins;
  final List<MarketCategory> categories;
  final Map<String, MarketPlugin> byKey = {};
  final Map<String, MarketPlugin> byName = {};
  final Map<String, int> nameCounts = {};
  final Map<String, List<MarketPlugin>> byRepo = {};

  MarketPlugin? operator [](String? key) => key == null ? null : byKey[key];

  int get length => plugins.length;

  bool get isEmpty => plugins.isEmpty;

  /// Resolves the market entry that belongs to [installed], preferring the
  /// install source, then the normalized repository URL and finally the root
  /// directory name (only when that name is unique across the market).
  MarketPlugin? matchInstalled(PluginInfo installed) {
    final marketId = installed.marketPluginId;
    if (marketId != null && marketId.isNotEmpty) {
      final direct = byKey[marketId];
      if (direct != null) {
        return direct;
      }
    }
    final repo = normalizeRepoUrl(installed.repo);
    if (repo != null) {
      final candidates = byRepo[repo];
      if (candidates != null && candidates.length == 1) {
        return candidates.single;
      }
      if (candidates != null && candidates.length > 1) {
        return null;
      }
    }
    final dir = installed.rootDirName ?? installed.pluginName;
    if (dir != null && dir.isNotEmpty && nameCounts[dir] == 1) {
      return byName[dir];
    }
    return null;
  }

  /// Parses a raw `/plugins/market` envelope.
  ///
  /// Call through [Isolate.run] for the 3.6 MB production payload so JSON
  /// decoding never runs on the UI thread.
  static MarketParseResult parseResponse(Uint8List bytes) {
    dynamic body;
    try {
      body = jsonDecode(utf8.decode(bytes, allowMalformed: true));
    } catch (_) {
      return const MarketParseResult.failure('插件市场数据格式异常，请稍后重试。');
    }
    if (body is! Map) {
      return const MarketParseResult.failure('插件市场数据格式异常，请稍后重试。');
    }
    final status = body['status']?.toString().toLowerCase();
    if (status == 'error' || body['success'] == false) {
      final message = body['message'] ?? body['error'] ?? body['detail'];
      return MarketParseResult.failure(
        message is String && message.trim().isNotEmpty
            ? message.trim()
            : '获取插件市场失败。',
      );
    }
    final data = body['data'] is Map ? body['data'] as Map : body;
    final metaRaw = data[r'$meta'] ?? data['meta'];
    final meta = metaRaw is Map ? metaRaw : const <dynamic, dynamic>{};
    final categories = <MarketCategory>[
      for (final raw in (meta['categories'] is List
          ? meta['categories'] as List
          : const []))
        if (MarketCategory.tryParse(raw) != null) MarketCategory.tryParse(raw)!,
    ];

    final plugins = <MarketPlugin>[];
    for (final entry in data.entries) {
      final key = entry.key?.toString() ?? '';
      if (key.isEmpty || key.startsWith(r'$') || key == 'plugins') {
        continue;
      }
      final value = entry.value;
      if (value is Map) {
        plugins.add(MarketPlugin.fromMap(key, value));
      }
    }
    if (plugins.isEmpty && data['plugins'] is List) {
      for (final raw in data['plugins'] as List) {
        if (raw is! Map) {
          continue;
        }
        final author = raw['author']?.toString() ?? '';
        final name = raw['name']?.toString() ?? '';
        final key = author.isEmpty ? name : '$author/$name';
        if (key.isNotEmpty) {
          plugins.add(MarketPlugin.fromMap(key, raw));
        }
      }
    }
    if (plugins.isEmpty && categories.isEmpty) {
      return const MarketParseResult.failure('插件市场暂时没有可展示的数据。');
    }
    return MarketParseResult.success(
      MarketCatalog(plugins: plugins, categories: categories),
    );
  }

  /// Parses [bytes] off the UI isolate when possible, falling back to the
  /// current isolate on platforms without isolate support.
  static Future<MarketParseResult> parseAsync(Uint8List bytes) async {
    try {
      return await Isolate.run(() => parseResponse(bytes));
    } catch (_) {
      return parseResponse(bytes);
    }
  }
}

/// A matched market entry together with the installed plugin it describes.
class InstalledMarketLink {
  const InstalledMarketLink({
    required this.market,
    required this.installed,
    required this.updateAvailable,
    required this.localNewer,
  });

  final MarketPlugin market;
  final PluginInfo installed;
  final bool updateAvailable;
  final bool localNewer;
}

/// Builds the market <-> installed association, including update state.
InstalledMarketLink buildMarketLink(MarketPlugin market, PluginInfo installed) {
  final comparison = compareSemver(market.version, installed.version);
  final updateAvailable =
      comparison != null && comparison > 0 && market.isCompatible;
  return InstalledMarketLink(
    market: market,
    installed: installed,
    updateAvailable: updateAvailable,
    localNewer: comparison != null && comparison < 0,
  );
}

final RegExp _scpRepoPattern = RegExp(r'^git@([^:]+):(.+)$');

/// Normalizes repository URLs so `https://GitHub.com/a/b.git/` and
/// `github.com/a/b` compare equal.
String? normalizeRepoUrl(String? raw) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) {
    return null;
  }
  var value = trimmed.toLowerCase();
  if (value.contains('://')) {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) {
      return null;
    }
    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    if (path.endsWith('.git')) {
      path = path.substring(0, path.length - 4);
    }
    return path.isEmpty ? uri.host : '${uri.host}$path';
  }
  final scp = _scpRepoPattern.firstMatch(value);
  if (scp != null) {
    value = '${scp.group(1)}/${scp.group(2)}';
  }
  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  if (value.endsWith('.git')) {
    value = value.substring(0, value.length - 4);
  }
  return value.isEmpty ? null : value;
}

/// Compares two dotted versions; returns `null` when either cannot be parsed.
int? compareSemver(String? candidate, String? current) {
  final a = SemVer.tryParse(candidate);
  final b = SemVer.tryParse(current);
  if (a == null || b == null) {
    return null;
  }
  return a.compareTo(b);
}

class SemVer implements Comparable<SemVer> {
  const SemVer(this.major, this.minor, this.patch, [this.preRelease]);

  final int major;
  final int minor;
  final int patch;
  final String? preRelease;

  static SemVer? tryParse(String? raw) {
    if (raw == null) {
      return null;
    }
    var value = raw.trim();
    if (value.isEmpty) {
      return null;
    }
    if (value.startsWith('v') || value.startsWith('V')) {
      value = value.substring(1);
    }
    value = value.split('+').first;
    String? preRelease;
    final dash = value.indexOf('-');
    if (dash >= 0) {
      preRelease = value.substring(dash + 1);
      value = value.substring(0, dash);
      if (preRelease.isEmpty) {
        preRelease = null;
      }
    }
    final parts = value.split('.');
    if (parts.length > 3) {
      return null;
    }
    final numbers = <int>[];
    for (final part in parts) {
      final parsed = int.tryParse(part);
      if (parsed == null) {
        return null;
      }
      numbers.add(parsed);
    }
    while (numbers.length < 3) {
      numbers.add(0);
    }
    return SemVer(numbers[0], numbers[1], numbers[2], preRelease);
  }

  @override
  int compareTo(SemVer other) {
    if (major != other.major) {
      return major.compareTo(other.major);
    }
    if (minor != other.minor) {
      return minor.compareTo(other.minor);
    }
    if (patch != other.patch) {
      return patch.compareTo(other.patch);
    }
    if (preRelease == null && other.preRelease == null) {
      return 0;
    }
    if (preRelease == null) {
      return 1;
    }
    if (other.preRelease == null) {
      return -1;
    }
    final left = preRelease!.split('.');
    final right = other.preRelease!.split('.');
    for (var index = 0; index < left.length && index < right.length; index++) {
      final a = left[index];
      final b = right[index];
      final aNumber = int.tryParse(a);
      final bNumber = int.tryParse(b);
      if (aNumber != null && bNumber != null) {
        final diff = aNumber.compareTo(bNumber);
        if (diff != 0) {
          return diff;
        }
      } else if (aNumber != null) {
        return -1;
      } else if (bNumber != null) {
        return 1;
      } else {
        final diff = a.compareTo(b);
        if (diff != 0) {
          return diff;
        }
      }
    }
    return left.length.compareTo(right.length);
  }
}
