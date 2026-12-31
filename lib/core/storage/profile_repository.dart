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

  final Map<String, String?> _passwordCache = {};
  final Map<String, String?> _tokenCache = {};
  final Map<String, DateTime?> _expiryCache = {};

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

  Future<void> savePassword(String profileId, String password) async {
    _passwordCache[profileId] = password;
    await _secureStorage.savePassword(profileId, password);
  }

  Future<String?> readPassword(String profileId) async {
    if (_passwordCache.containsKey(profileId)) {
      return _passwordCache[profileId];
    }
    final value = await _secureStorage.readPassword(profileId);
    _passwordCache[profileId] = value;
    return value;
  }

  Future<void> deletePassword(String profileId) async {
    _passwordCache[profileId] = null;
    await _secureStorage.deletePassword(profileId);
  }

  Future<void> saveSession(
    String profileId,
    String token,
    DateTime expiresAt,
  ) async {
    _tokenCache[profileId] = token;
    _expiryCache[profileId] = expiresAt;
    await _secureStorage.saveSession(profileId, token, expiresAt);
  }

  Future<String?> readToken(String profileId) async {
    if (_tokenCache.containsKey(profileId)) {
      return _tokenCache[profileId];
    }
    final token = await _secureStorage.readToken(profileId);
    _tokenCache[profileId] = token;
    return token;
  }

  Future<DateTime?> readTokenExpiry(String profileId) async {
    if (_expiryCache.containsKey(profileId)) {
      return _expiryCache[profileId];
    }
    final expiry = await _secureStorage.readTokenExpiry(profileId);
    _expiryCache[profileId] = expiry;
    return expiry;
  }

  Future<void> deleteSession(String profileId) async {
    _tokenCache[profileId] = null;
    _expiryCache[profileId] = null;
    await _secureStorage.deleteSession(profileId);
  }

  Future<void> deleteCredentials(String profileId) async {
    _passwordCache[profileId] = null;
    _tokenCache[profileId] = null;
    _expiryCache[profileId] = null;
    await _secureStorage.deleteCredentials(profileId);
  }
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
  Map<String, String>? _cache;

  static const _draftsKey = 'chat_drafts_v1';

  Map<String, String> _all() {
    final cached = _cache;
    if (cached != null) {
      return cached;
    }
    final raw = _preferences.getString(_draftsKey);
    if (raw == null || raw.isEmpty) {
      return _cache = {};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return _cache = decoded.map(
          (key, value) => MapEntry(key.toString(), value.toString()),
        );
      }
    } catch (_) {
      // Ignore corrupted drafts.
    }
    return _cache = {};
  }

  String read(String profileId, String sessionKey) =>
      _all()['$profileId::$sessionKey'] ?? '';

  Future<void> write(String profileId, String sessionKey, String value) async {
    final all = _all();
    final key = '$profileId::$sessionKey';
    if (value.trim().isEmpty) {
      if (!all.containsKey(key)) {
        return;
      }
      all.remove(key);
    } else {
      if (all[key] == value) {
        return;
      }
      all[key] = value;
    }
    await _preferences.setString(_draftsKey, jsonEncode(all));
  }

  Future<void> clear(String profileId, String sessionKey) async {
    final all = _all();
    final key = '$profileId::$sessionKey';
    if (!all.containsKey(key)) {
      return;
    }
    all.remove(key);
    await _preferences.setString(_draftsKey, jsonEncode(all));
  }

  Future<void> clearProfile(String profileId) async {
    final all = _all();
    final prefix = '$profileId::';
    final keys = all.keys.where((key) => key.startsWith(prefix)).toList();
    if (keys.isEmpty) {
      return;
    }
    for (final key in keys) {
      all.remove(key);
    }
    await _preferences.setString(_draftsKey, jsonEncode(all));
  }
}

/// Caches the recent session list for instant cold-start rendering.
class SessionCache {
  SessionCache({required SharedPreferences preferences})
      : _preferences = preferences;

  final SharedPreferences _preferences;
  final Map<String, List<ChatSession>> _cache = {};

  String _key(String profileId) => 'chat_sessions_cache_v1_$profileId';

  List<ChatSession> read(String profileId) {
    final cached = _cache[profileId];
    if (cached != null) {
      return cached;
    }
    final raw = _preferences.getString(_key(profileId));
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final sessions = decoded
            .whereType<Map>()
            .map(
                (item) => ChatSession.fromJson(Map<String, dynamic>.from(item)))
            .toList();
        _cache[profileId] = sessions;
        return sessions;
      }
    } catch (_) {
      // Ignore corrupted cache.
    }
    return const [];
  }

  Future<void> write(String profileId, List<ChatSession> sessions) async {
    final trimmed = sessions.take(60).toList();
    _cache[profileId] = trimmed;
    await _preferences.setString(
      _key(profileId),
      jsonEncode(trimmed.map((session) => session.toJson()).toList()),
    );
  }

  Future<void> clear(String profileId) async {
    _cache.remove(profileId);
    await _preferences.remove(_key(profileId));
  }
}
