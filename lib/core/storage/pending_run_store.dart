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

/// Stores at most one unfinished generation per profile.
class PendingRunStore {
  PendingRunStore({required SharedPreferences preferences})
      : _preferences = preferences;

  final SharedPreferences _preferences;
  Map<String, PendingRun>? _cache;
  Map<String, dynamic>? _rawCache;

  static const _key = 'chat_pending_runs_v1';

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
                cache[key] = run;
                rawCache[key] = map;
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
  }

  PendingRun? read(String profileId) {
    _ensureLoaded();
    return _cache![profileId];
  }

  Future<void> write(PendingRun run) async {
    if (run.profileId.isEmpty ||
        run.sessionId.isEmpty ||
        run.assistantId.isEmpty) {
      return;
    }
    _ensureLoaded();
    _cache![run.profileId] = run;
    _rawCache![run.profileId] = run.toJson();
    await _preferences.setString(_key, jsonEncode(_rawCache));
  }

  Future<void> clear(String profileId) async {
    _ensureLoaded();
    if (!_cache!.containsKey(profileId) && !_rawCache!.containsKey(profileId)) {
      return;
    }
    _cache!.remove(profileId);
    _rawCache!.remove(profileId);
    await _preferences.setString(_key, jsonEncode(_rawCache));
  }
}
