import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/core/auth/auth_service.dart';
import 'package:oh_my_astrbot/core/models/activity_display.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/services/tts_service.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/core/storage/plugin_market_cache.dart';

final bootstrapProvider = Provider<AppBootstrap>((ref) {
  throw UnimplementedError('AppBootstrap must be overridden in main().');
});

final pluginMarketCacheProvider = Provider<PluginMarketCache>((ref) {
  return PluginMarketCache();
});

class ProfilesState {
  const ProfilesState({
    required this.profiles,
    required this.activeId,
  });

  final List<ServerProfile> profiles;
  final String? activeId;

  ServerProfile? get active {
    if (profiles.isEmpty) {
      return null;
    }
    for (final profile in profiles) {
      if (profile.id == activeId) {
        return profile;
      }
    }
    return profiles.first;
  }

  bool get hasActiveProfile => active != null;
}

class ProfilesController extends StateNotifier<ProfilesState> {
  ProfilesController(this._bootstrap) : super(_initialState(_bootstrap));

  final AppBootstrap _bootstrap;

  static ProfilesState _initialState(AppBootstrap bootstrap) {
    final profiles = bootstrap.profiles.loadProfiles();
    final storedActive = bootstrap.profiles.loadActiveId();
    final activeId = profiles.any((profile) => profile.id == storedActive)
        ? storedActive
        : (profiles.isNotEmpty ? profiles.first.id : null);
    return ProfilesState(profiles: profiles, activeId: activeId);
  }

  Future<void> upsert(ServerProfile profile) async {
    final profiles = [...state.profiles];
    final index = profiles.indexWhere((item) => item.id == profile.id);
    if (index == -1) {
      profiles.add(profile);
    } else {
      profiles[index] = profile;
    }

    var activeId = state.activeId;
    if (activeId == null) {
      activeId = profile.id;
      await _bootstrap.profiles.saveActiveId(activeId);
    }
    await _bootstrap.profiles.saveProfiles(profiles);
    state = ProfilesState(profiles: profiles, activeId: activeId);
  }

  Future<void> updateProfile(ServerProfile profile) => upsert(profile);

  Future<void> delete(String profileId) async {
    final profiles =
        state.profiles.where((profile) => profile.id != profileId).toList();
    await _bootstrap.profiles.deleteCredentials(profileId);
    await _bootstrap.queuedPrompts.clearProfile(profileId);
    await _bootstrap.pendingRuns.clear(profileId);
    await _bootstrap.drafts.clearProfile(profileId);
    await _bootstrap.sessionCache.clear(profileId);
    var activeId = state.activeId;
    if (activeId == profileId) {
      activeId = profiles.isNotEmpty ? profiles.first.id : null;
      await _bootstrap.profiles.saveActiveId(activeId);
    }
    await _bootstrap.profiles.saveProfiles(profiles);
    state = ProfilesState(profiles: profiles, activeId: activeId);
  }

  Future<void> setActive(String profileId) async {
    if (!state.profiles.any((profile) => profile.id == profileId)) {
      return;
    }
    await _bootstrap.profiles.saveActiveId(profileId);
    state = ProfilesState(profiles: state.profiles, activeId: profileId);
  }

  Future<void> markConnected(
    ServerProfile profile, {
    List<String>? grantedScopes,
    List<String>? deniedScopes,
    String? configId,
    String? configName,
    String? displayModel,
  }) {
    return updateProfile(
      profile.copyWith(
        grantedScopes: grantedScopes,
        deniedScopes: deniedScopes,
        configId: configId,
        configName: configName,
        displayModel: displayModel,
        lastConnectedAt: DateTime.now(),
      ),
    );
  }
}

final profilesControllerProvider =
    StateNotifierProvider<ProfilesController, ProfilesState>((ref) {
  return ProfilesController(ref.watch(bootstrapProvider));
});

final activeProfileProvider = Provider<ServerProfile?>((ref) {
  return ref.watch(profilesControllerProvider.select((state) => state.active));
});

/// Key representing only the HTTP/TLS/auth identity of the active profile, so
/// metadata edits (model, config, lastConnectedAt) never tear down the
/// connection pool or in-memory JWT cache.
class _ConnectionIdentity {
  const _ConnectionIdentity(this.profile);

  final ServerProfile profile;

  @override
  bool operator ==(Object other) =>
      other is _ConnectionIdentity &&
      profile.id == other.profile.id &&
      profile.baseUrl == other.profile.baseUrl &&
      profile.username == other.profile.username &&
      profile.certFingerprint == other.profile.certFingerprint;

  @override
  int get hashCode => Object.hash(
        profile.id,
        profile.baseUrl,
        profile.username,
        profile.certFingerprint,
      );
}

final apiClientProvider = FutureProvider<AstrBotApiClient?>((ref) async {
  final identity = ref.watch(
    profilesControllerProvider.select(
      (state) => state.active == null ? null : _ConnectionIdentity(state.active!),
    ),
  );
  final active = identity?.profile;
  if (active == null) {
    return null;
  }
  final repository = ref.watch(bootstrapProvider).profiles;
  await repository.warmCredentials(active.id);
  final auth = AstrBotAuthService(profile: active, repository: repository);
  if (!await auth.hasStoredPassword()) {
    return null;
  }
  return AstrBotApiClient(profile: active, tokenProvider: auth);
});

/// Whether a dashboard password is stored for [profileId].
final hasCredentialsProvider =
    FutureProvider.autoDispose.family<bool, String>((ref, profileId) async {
  final repository = ref.watch(bootstrapProvider).profiles;
  final password = await repository.readPassword(profileId);
  return password != null && password.isNotEmpty;
});

class AppSettingsState {
  const AppSettingsState({
    required this.themeMode,
    required this.streamingEnabled,
    required this.activityDisplay,
    required this.autoScroll,
    required this.saveDrafts,
    required this.haptics,
  });

  final ThemeMode themeMode;
  final bool streamingEnabled;
  final ActivityDisplay activityDisplay;
  final bool autoScroll;
  final bool saveDrafts;
  final bool haptics;

  AppSettingsState copyWith({
    ThemeMode? themeMode,
    bool? streamingEnabled,
    ActivityDisplay? activityDisplay,
    bool? autoScroll,
    bool? saveDrafts,
    bool? haptics,
  }) =>
      AppSettingsState(
        themeMode: themeMode ?? this.themeMode,
        streamingEnabled: streamingEnabled ?? this.streamingEnabled,
        activityDisplay: activityDisplay ?? this.activityDisplay,
        autoScroll: autoScroll ?? this.autoScroll,
        saveDrafts: saveDrafts ?? this.saveDrafts,
        haptics: haptics ?? this.haptics,
      );
}

class SettingsController extends StateNotifier<AppSettingsState> {
  SettingsController(this._bootstrap) : super(_initialState(_bootstrap));

  final AppBootstrap _bootstrap;

  static AppSettingsState _initialState(AppBootstrap bootstrap) {
    final stored = bootstrap.settings.loadThemeMode();
    final themeMode = switch (stored) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    return AppSettingsState(
      themeMode: themeMode,
      streamingEnabled: bootstrap.settings.loadStreaming(),
      activityDisplay: bootstrap.settings.loadActivityDisplay(),
      autoScroll: bootstrap.settings.loadAutoScroll(),
      saveDrafts: bootstrap.settings.loadSaveDrafts(),
      haptics: bootstrap.settings.loadHaptics(),
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await _bootstrap.settings.saveThemeMode(mode.name);
  }

  Future<void> setStreamingEnabled(bool value) async {
    state = state.copyWith(streamingEnabled: value);
    await _bootstrap.settings.saveStreaming(value);
  }

  Future<void> setActivityDisplay(ActivityDisplay value) async {
    state = state.copyWith(activityDisplay: value);
    await _bootstrap.settings.saveActivityDisplay(value);
  }

  Future<void> setAutoScroll(bool value) async {
    state = state.copyWith(autoScroll: value);
    await _bootstrap.settings.saveAutoScroll(value);
  }

  Future<void> setSaveDrafts(bool value) async {
    state = state.copyWith(saveDrafts: value);
    await _bootstrap.settings.saveSaveDrafts(value);
  }

  Future<void> setHaptics(bool value) async {
    state = state.copyWith(haptics: value);
    await _bootstrap.settings.saveHaptics(value);
  }
}

final settingsControllerProvider =
    StateNotifierProvider<SettingsController, AppSettingsState>((ref) {
  return SettingsController(ref.watch(bootstrapProvider));
});

final ttsServiceProvider = Provider<TtsService>((ref) {
  final service = TtsService();
  ref.onDispose(service.dispose);
  return service;
});
