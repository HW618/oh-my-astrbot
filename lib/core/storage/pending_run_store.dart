import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A generation that was started but has not been seen finish by this device.
///
/// It is written before the first stream frame arrives and removed only after
/// the server history proves the turn was saved, so a process death or a
/// backgrounded socket can always be reconciled with the server.
class PendingRun {
  const PendingRun({
    required this.profileId,
    required this.sessionId,
    required this.assistantId,
    required this.startedAt,
    this.runId,
    this.userText = '',
    this.text = '',
    this.reasoning = '',
  });

  final String profileId;
  final String sessionId;
  final String assistantId;
  final String? runId;
  final String userText;

  /// Partial answer already rendered locally, used when the user comes back
  /// while the server is unreachable. The server history remains the source of
  /// truth whenever it can be fetched.
  final String text;
  final String reasoning;
  final DateTime startedAt;

  Map<String, dynamic> toJson() => {
        'profileId': profileId,
        'sessionId': sessionId,
        'assistantId': assistantId,
        'runId': runId,
        'userText': userText,
        'text': text,
        'reasoning': reasoning,
        'startedAt': startedAt.toIso8601String(),
      };

  factory PendingRun.fromJson(Map<String, dynamic> json) => PendingRun(
        profileId: json['profileId']?.toString() ?? '',
        sessionId: json['sessionId']?.toString() ?? '',
        assistantId: json['assistantId']?.toString() ?? '',
        runId: json['runId']?.toString(),
        userText: json['userText']?.toString() ?? '',
        text: json['text']?.toString() ?? '',
        reasoning: json['reasoning']?.toString() ?? '',
        startedAt: DateTime.tryParse(json['startedAt']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}

/// Stores at most one unfinished generation per profile + session.
class PendingRunStore {
  PendingRunStore({required SharedPreferences preferences})
      : _preferences = preferences;

  final SharedPreferences _preferences;
  Map<String, PendingRun>? _cache;
  Map<String, dynamic>? _rawCache;
  bool _migrated = false;

  static const _key = 'chat_pending_runs_v1';
  static const _separator = '::';

  static String storageKey(String profileId, String sessionId) =>
      '$profileId$_separator$sessionId';

  void _ensureLoaded() {
    if (_cache != null) {
      return;
    }
    final cache = <String, PendingRun>{};
    final rawCache = <String, dynamic>{};
    final raw = _preferences.getString(_key);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final key = entry.key.toString();
            final value = entry.value;
            if (value is Map) {
              final map = Map<String, dynamic>.from(value);
              final run = PendingRun.fromJson(map);
              if (run.sessionId.isNotEmpty && run.assistantId.isNotEmpty) {
                final migratedKey = key.contains(_separator)
                    ? key
                    : storageKey(
                        run.profileId.isNotEmpty ? run.profileId : key,
                        run.sessionId,
                      );
                cache[migratedKey] = run;
                rawCache[migratedKey] = run.toJson();
                if (migratedKey != key) {
                  _migrated = true;
                }
              }
            }
          }
        }
      } catch (_) {
        // A corrupted record must not block launch; the server still has the
        // conversation.
      }
    }
    _cache = cache;
    _rawCache = rawCache;
    if (_migrated) {
      _preferences.setString(_key, jsonEncode(_rawCache));
      _migrated = false;
    }
  }

  /// Reads a pending run. When [sessionId] is omitted, returns any pending run
  /// for [profileId] so cold-start restore can reopen the unfinished session.
  PendingRun? read(String profileId, [String? sessionId]) {
    _ensureLoaded();
    if (sessionId != null && sessionId.isNotEmpty) {
      return _cache![storageKey(profileId, sessionId)];
    }
    PendingRun? latest;
    for (final run in _cache!.values) {
      if (run.profileId != profileId) {
        continue;
      }
      if (latest == null || run.startedAt.isAfter(latest.startedAt)) {
        latest = run;
      }
    }
    return latest;
  }

  Future<void> write(PendingRun run) async {
    if (run.profileId.isEmpty ||
        run.sessionId.isEmpty ||
        run.assistantId.isEmpty) {
      return;
    }
    _ensureLoaded();
    final key = storageKey(run.profileId, run.sessionId);
    _cache![key] = run;
    _rawCache![key] = run.toJson();
    await _preferences.setString(_key, jsonEncode(_rawCache));
  }

  /// Clears one session when [sessionId] is given, otherwise every pending run
  /// for [profileId]. Existing tests call `clear(profileId)`.
  Future<void> clear(String profileId, [String? sessionId]) async {
    _ensureLoaded();
    if (sessionId != null && sessionId.isNotEmpty) {
      final key = storageKey(profileId, sessionId);
      if (!_cache!.containsKey(key) && !_rawCache!.containsKey(key)) {
        return;
      }
      _cache!.remove(key);
      _rawCache!.remove(key);
    } else {
      final keys = _cache!.keys
          .where((key) =>
              key == profileId || key.startsWith('$profileId$_separator'))
          .toList();
      if (keys.isEmpty) {
        return;
      }
      for (final key in keys) {
        _cache!.remove(key);
        _rawCache!.remove(key);
      }
    }
    await _preferences.setString(_key, jsonEncode(_rawCache));
  }
}
