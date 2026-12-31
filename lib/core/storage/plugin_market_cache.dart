import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// One cached registry snapshot for a single instance.
class MarketCacheEntry {
  const MarketCacheEntry({required this.bytes, required this.fetchedAt});

  final Uint8List bytes;
  final DateTime fetchedAt;
}

/// File-backed cache for the plugin market payload.
///
/// The registry is ~3.6 MB, which is a poor fit for SharedPreferences, so the
/// raw response is stored per instance under the application support folder.
class PluginMarketCache {
  PluginMarketCache({Future<Directory> Function()? supportDirectory})
      : _supportDirectory = supportDirectory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _supportDirectory;

  Future<MarketCacheEntry?> read(String profileId) async {
    try {
      final directory = await _directory();
      final bodyFile = File('${directory.path}/${_key(profileId)}.json');
      final metaFile = File('${directory.path}/${_key(profileId)}.meta');
      if (!await bodyFile.exists() || !await metaFile.exists()) {
        return null;
      }
      final meta = jsonDecode(await metaFile.readAsString());
      final stamp = meta is Map ? meta['fetched_at']?.toString() : null;
      final fetchedAt = stamp == null ? null : DateTime.tryParse(stamp);
      if (fetchedAt == null) {
        return null;
      }
      return MarketCacheEntry(
        bytes: await bodyFile.readAsBytes(),
        fetchedAt: fetchedAt,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> write(
    String profileId,
    Uint8List bytes,
    DateTime fetchedAt,
  ) async {
    try {
      final directory = await _directory();
      final bodyFile = File('${directory.path}/${_key(profileId)}.json');
      final metaFile = File('${directory.path}/${_key(profileId)}.meta');
      await bodyFile.writeAsBytes(bytes, flush: true);
      await metaFile.writeAsString(
        jsonEncode({'fetched_at': fetchedAt.toIso8601String()}),
        flush: true,
      );
    } catch (_) {
      // Cache writes are best-effort; a failed write must never block browsing.
    }
  }

  Future<void> clear(String profileId) async {
    try {
      final directory = await _directory();
      for (final suffix in const ['.json', '.meta']) {
        final file = File('${directory.path}/${_key(profileId)}$suffix');
        if (await file.exists()) {
          await file.delete();
        }
      }
    } catch (_) {
      // Ignore cleanup failures.
    }
  }

  Future<Directory> _directory() async {
    final root = await _supportDirectory();
    final directory = Directory('${root.path}/plugin_market');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  static final RegExp _unsafeKeyChars = RegExp(r'[^A-Za-z0-9_-]');

  static String _key(String profileId) =>
      profileId.replaceAll(_unsafeKeyChars, '_');
}
