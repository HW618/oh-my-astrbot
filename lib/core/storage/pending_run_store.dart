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

  static const _key = 'chat_pending_runs_v1';

  Map<String, dynamic> _loadAll() {
    final raw = _preferences.getString(_key);
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      // A corrupted record must not block launch; the server still has the
      // conversation.
    }
    return {};
  }

  PendingRun? read(String profileId) {
    final entry = _loadAll()[profileId];
    if (entry is Map) {
      final run = PendingRun.fromJson(Map<String, dynamic>.from(entry));
      if (run.sessionId.isNotEmpty && run.assistantId.isNotEmpty) {
        return run;
      }
    }
    return null;
  }

  Future<void> write(PendingRun run) async {
    if (run.profileId.isEmpty ||
        run.sessionId.isEmpty ||
        run.assistantId.isEmpty) {
      return;
    }
    final all = _loadAll();
    all[run.profileId] = run.toJson();
    await _preferences.setString(_key, jsonEncode(all));
  }

  Future<void> clear(String profileId) async {
    final all = _loadAll()..remove(profileId);
    await _preferences.setString(_key, jsonEncode(all));
  }
}
