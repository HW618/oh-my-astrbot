import 'dart:async';
import 'dart:convert';

import 'package:oh_my_astrbot/core/models/activity_display.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/storage/secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists non-sensitive profile metadata in SharedPreferences while the
/// dashboard password and JWT live in Android Keystore / iOS Keychain via
/// [CredentialStore].
class ProfileRepository {
  ProfileRepository({
    required SharedPreferences preferences,
    CredentialStore? secureStorage,
  })  : _preferences = preferences,
        _secureStorage = secureStorage ?? SecureCredentialStorage();

  final SharedPreferences _preferences;
  final CredentialStore _secureStorage;

  static const _profilesKey = 'astrbot_profiles_v1';
  static const _activeKey = 'astrbot_active_profile_v1';

  List<ServerProfile> loadProfiles() {
    final raw = _preferences.getString(_profilesKey);
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((item) =>
                ServerProfile.fromJson(Map<String, dynamic>.from(item)))
            .toList();
      }
    } catch (_) {
      // Corrupted cache: start clean rather than blocking app launch.
    }
    return const [];
  }

  Future<void> saveProfiles(List<ServerProfile> profiles) async {
    await _preferences.setString(
      _profilesKey,
      jsonEncode(profiles.map((profile) => profile.toJson()).toList()),
    );
  }

  String? loadActiveId() => _preferences.getString(_activeKey);

  Future<void> saveActiveId(String? id) async {
    if (id == null) {
      await _preferences.remove(_activeKey);
    } else {
      await _preferences.setString(_activeKey, id);
    }
  }

  Future<void> savePassword(String profileId, String password) =>
      _secureStorage.savePassword(profileId, password);

  Future<String?> readPassword(String profileId) =>
      _secureStorage.readPassword(profileId);

  Future<void> deletePassword(String profileId) =>
      _secureStorage.deletePassword(profileId);

  Future<void> saveSession(
    String profileId,
    String token,
    DateTime expiresAt,
  ) =>
      _secureStorage.saveSession(profileId, token, expiresAt);

  Future<String?> readToken(String profileId) =>
      _secureStorage.readToken(profileId);

  Future<DateTime?> readTokenExpiry(String profileId) =>
      _secureStorage.readTokenExpiry(profileId);

  Future<void> deleteSession(String profileId) =>
      _secureStorage.deleteSession(profileId);

  Future<void> deleteCredentials(String profileId) =>
      _secureStorage.deleteCredentials(profileId);
}

class SettingsRepository {
  SettingsRepository({required SharedPreferences preferences})
      : _preferences = preferences;

  final SharedPreferences _preferences;

  static const _themeKey = 'app_theme_mode_v1';
  static const _streamingKey = 'chat_streaming_enabled_v1';
  static const _reasoningKey = 'chat_show_reasoning_v1';
  static const _activityDisplayKey = 'chat_activity_display_v1';
  static const _autoScrollKey = 'chat_auto_scroll_v1';
  static const _draftsKey = 'chat_save_drafts_v1';
  static const _hapticsKey = 'app_haptics_v1';

  String? loadThemeMode() => _preferences.getString(_themeKey);

  Future<void> saveThemeMode(String value) =>
      _preferences.setString(_themeKey, value);

  bool loadStreaming() => _preferences.getBool(_streamingKey) ?? true;

  Future<void> saveStreaming(bool value) =>
      _preferences.setBool(_streamingKey, value);

  /// The three-state activity display setting, with a one-way migration from
  /// the legacy reasoning switch. A completed migration is written back so the
  /// legacy key can keep describing the same intent for older builds.
  ActivityDisplay loadActivityDisplay() {
    final stored = _preferences.getString(_activityDisplayKey);
    for (final value in ActivityDisplay.values) {
      if (value.name == stored) {
        return value;
      }
    }
    final legacy = _preferences.getBool(_reasoningKey);
    final migrated = legacy == false
        ? ActivityDisplay.hidden
        : ActivityDisplay.autoCollapse;
    if (legacy != null) {
      unawaited(_preferences.setString(_activityDisplayKey, migrated.name));
    }
    return migrated;
  }

  Future<void> saveActivityDisplay(ActivityDisplay value) async {
    await _preferences.setString(_activityDisplayKey, value.name);
    // Keep the legacy switch meaningful for a downgrade: hidden is the only
    // state that must stop requesting reasoning.
    await _preferences.setBool(
      _reasoningKey,
      value != ActivityDisplay.hidden,
    );
  }

  bool loadAutoScroll() => _preferences.getBool(_autoScrollKey) ?? true;

  Future<void> saveAutoScroll(bool value) =>
      _preferences.setBool(_autoScrollKey, value);

  bool loadSaveDrafts() => _preferences.getBool(_draftsKey) ?? true;

  Future<void> saveSaveDrafts(bool value) =>
      _preferences.setBool(_draftsKey, value);

  bool loadHaptics() => _preferences.getBool(_hapticsKey) ?? true;

  Future<void> saveHaptics(bool value) =>
      _preferences.setBool(_hapticsKey, value);
}

/// Per-profile, per-session draft cache so switching conversations or process
/// death never loses unsent input.
class DraftRepository {
  DraftRepository({required SharedPreferences preferences})
      : _preferences = preferences;

  final SharedPreferences _preferences;

  static const _draftsKey = 'chat_drafts_v1';

  Map<String, String> _loadAll() {
    final raw = _preferences.getString(_draftsKey);
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map(
          (key, value) => MapEntry(key.toString(), value.toString()),
        );
      }
    } catch (_) {
      // Ignore corrupted drafts.
    }
    return {};
  }

  String read(String profileId, String sessionKey) =>
      _loadAll()['$profileId::$sessionKey'] ?? '';

  Future<void> write(String profileId, String sessionKey, String value) async {
    final all = _loadAll();
    final key = '$profileId::$sessionKey';
    if (value.trim().isEmpty) {
      all.remove(key);
    } else {
      all[key] = value;
    }
    await _preferences.setString(_draftsKey, jsonEncode(all));
  }

  Future<void> clear(String profileId, String sessionKey) async {
    final all = _loadAll()..remove('$profileId::$sessionKey');
    await _preferences.setString(_draftsKey, jsonEncode(all));
  }
}

/// Caches the recent session list for instant cold-start rendering.
class SessionCache {
  SessionCache({required SharedPreferences preferences})
      : _preferences = preferences;

  final SharedPreferences _preferences;

  String _key(String profileId) => 'chat_sessions_cache_v1_$profileId';

  List<ChatSession> read(String profileId) {
    final raw = _preferences.getString(_key(profileId));
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map(
                (item) => ChatSession.fromJson(Map<String, dynamic>.from(item)))
            .toList();
      }
    } catch (_) {
      // Ignore corrupted cache.
    }
    return const [];
  }

  Future<void> write(String profileId, List<ChatSession> sessions) async {
    await _preferences.setString(
      _key(profileId),
      jsonEncode(sessions.take(60).map((session) => session.toJson()).toList()),
    );
  }
}
