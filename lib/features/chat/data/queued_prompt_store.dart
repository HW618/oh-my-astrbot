import 'dart:convert';

import 'package:oh_my_astrbot/features/chat/domain/queued_prompt.dart';
import 'package:shared_preferences/shared_preferences.dart';

class QueuedPromptStore {
  QueuedPromptStore({required SharedPreferences preferences})
      : _preferences = preferences;

  final SharedPreferences _preferences;
  Map<String, List<QueuedPrompt>>? _cache;
  int _seq = 0;

  static const _key = 'chat_queued_prompts_v1';
  static const _seqKey = 'chat_queued_prompts_seq_v1';

  static String queueKey(String profileId, String sessionId) =>
      '$profileId::$sessionId';

  void _ensureLoaded() {
    if (_cache != null) {
      return;
    }
    _seq = _preferences.getInt(_seqKey) ?? 0;
    final cache = <String, List<QueuedPrompt>>{};
    final raw = _preferences.getString(_key);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final value = entry.value;
            if (value is! List) {
              continue;
            }
            final items = <QueuedPrompt>[
              for (final item in value)
                if (item is Map)
                  QueuedPrompt.fromJson(Map<String, dynamic>.from(item)),
            ]..sort(compareQueuedPrompt);
            cache[entry.key.toString()] = items;
            for (final item in items) {
              if (item.seq > _seq) {
                _seq = item.seq;
              }
            }
          }
        }
      } catch (_) {
        // Corrupted queue must not block launch.
      }
    }
    _cache = cache;
  }

  List<QueuedPrompt> read(String profileId, String sessionId) {
    _ensureLoaded();
    return List<QueuedPrompt>.unmodifiable(
      _cache![queueKey(profileId, sessionId)] ?? const [],
    );
  }

  int nextSeq() {
    _ensureLoaded();
    _seq += 1;
    return _seq;
  }

  Future<void> write(
    String profileId,
    String sessionId,
    List<QueuedPrompt> items,
  ) async {
    _ensureLoaded();
    final sorted = [...items]..sort(compareQueuedPrompt);
    _cache![queueKey(profileId, sessionId)] = sorted;
    await _persist();
  }

  Future<void> clearSession(String profileId, String sessionId) async {
    _ensureLoaded();
    _cache!.remove(queueKey(profileId, sessionId));
    await _persist();
  }

  Future<void> clearProfile(String profileId) async {
    _ensureLoaded();
    final prefix = '$profileId::';
    _cache!.removeWhere((key, _) => key.startsWith(prefix));
    await _persist();
  }

  Future<void> migrateSession({
    required String profileId,
    required String fromSessionId,
    required String toSessionId,
  }) async {
    if (fromSessionId == toSessionId) {
      return;
    }
    _ensureLoaded();
    final fromKey = queueKey(profileId, fromSessionId);
    final items = _cache![fromKey];
    if (items == null || items.isEmpty) {
      return;
    }
    final moved = [
      for (final item in items) item.copyWith(sessionId: toSessionId),
    ];
    _cache!.remove(fromKey);
    final existing = _cache![queueKey(profileId, toSessionId)] ?? const [];
    _cache![queueKey(profileId, toSessionId)] = [...existing, ...moved]
      ..sort(compareQueuedPrompt);
    await _persist();
  }

  Future<void> _persist() async {
    final encoded = <String, dynamic>{};
    _cache!.forEach((key, items) {
      if (items.isNotEmpty) {
        encoded[key] = items.map((item) => item.toJson()).toList();
      }
    });
    await _preferences.setInt(_seqKey, _seq);
    await _preferences.setString(_key, jsonEncode(encoded));
  }
}
