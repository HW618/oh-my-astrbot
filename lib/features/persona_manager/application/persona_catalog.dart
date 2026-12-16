import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';

enum PersonaWriteCapability { unknown, readOnly, writable }

class PersonaCatalogState {
  const PersonaCatalogState({
    this.personas = const [],
    this.loading = false,
    this.error,
    this.loadedProfileId,
    this.profileId,
    this.capability = PersonaWriteCapability.unknown,
  });

  final List<PersonaInfo> personas;
  final bool loading;
  final String? error;
  final PersonaWriteCapability capability;

  /// Profile id the [personas] list was loaded for. Null while empty/cleared.
  final String? loadedProfileId;

  /// Profile id this state (including loading/error) belongs to.
  final String? profileId;

  bool get hasPersonas => personas.isNotEmpty;
  bool get canWrite => capability == PersonaWriteCapability.writable;
  bool get isReadOnly => capability == PersonaWriteCapability.readOnly;

  bool isFreshFor(String? profileId) =>
      profileId != null && loadedProfileId == profileId && hasPersonas;

  bool belongsToProfile(String? profileId) {
    if (profileId == null) {
      return false;
    }
    final owner = this.profileId ?? loadedProfileId;
    if (owner != null) {
      return owner == profileId;
    }
    return !hasPersonas;
  }

  PersonaCatalogState copyWith({
    List<PersonaInfo>? personas,
    bool? loading,
    String? error,
    bool clearError = false,
    String? loadedProfileId,
    bool clearLoadedProfileId = false,
    String? profileId,
    PersonaWriteCapability? capability,
  }) =>
      PersonaCatalogState(
        personas: personas ?? this.personas,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
        loadedProfileId: clearLoadedProfileId
            ? null
            : (loadedProfileId ?? this.loadedProfileId),
        profileId: profileId ?? this.profileId,
        capability: capability ?? this.capability,
      );
}

/// In-memory persona list for the active profile.
class PersonaCatalog extends StateNotifier<PersonaCatalogState> {
  PersonaCatalog(this._ref) : super(const PersonaCatalogState());

  final Ref _ref;
  String? _loadedProfileId;
  Future<void>? _inFlight;
  String? _inFlightProfileId;
  int _loadToken = 0;

  String? get _profileId => _ref.read(profilesControllerProvider).active?.id;

  /// Fetches personas for the active profile.
  ///
  /// When [force] is false and the list is already loaded, keeps it painted
  /// while a background refresh runs. An in-flight load is only reused for the
  /// same profile id; a profile switch starts a new fetch.
  Future<void> load({bool force = false}) {
    final profileId = _profileId;
    final existing = _inFlight;
    if (existing != null && !force && _inFlightProfileId == profileId) {
      return existing;
    }
    final future = _load(force: force);
    _inFlight = future;
    _inFlightProfileId = profileId;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
        _inFlightProfileId = null;
      }
    });
  }

  /// Clears stale chips immediately when the active profile changes.
  void onActiveProfileChanged(String? profileId) {
    if (profileId == _loadedProfileId &&
        profileId != null &&
        state.isFreshFor(profileId)) {
      return;
    }
    _inFlight = null;
    _inFlightProfileId = null;
    if (profileId == null) {
      _loadedProfileId = null;
      state = const PersonaCatalogState(error: '尚未配置可用的实例。');
      return;
    }
    if (_loadedProfileId != profileId) {
      _loadedProfileId = null;
      state = PersonaCatalogState(loading: true, profileId: profileId);
      load(force: true);
    }
  }

  Future<void> _load({required bool force}) async {
    final profileId = _profileId;
    if (profileId == null) {
      _loadedProfileId = null;
      state = const PersonaCatalogState(error: '尚未配置可用的实例。');
      return;
    }
    final token = ++_loadToken;

    final profileChanged = _loadedProfileId != profileId;
    if (profileChanged) {
      _loadedProfileId = profileId;
      state = PersonaCatalogState(loading: true, profileId: profileId);
    } else if (force || !state.hasPersonas) {
      state = state.copyWith(
        loading: true,
        clearError: true,
        profileId: profileId,
      );
    } else {
      state = state.copyWith(clearError: true, profileId: profileId);
    }

    bool isCurrent() =>
        mounted && token == _loadToken && _profileId == profileId;
    try {
      final client = await _ref.read(apiClientProvider.future);
      if (!isCurrent()) {
        return;
      }
      if (client == null) {
        state = PersonaCatalogState(
          error: '尚未配置可用的实例。',
          profileId: profileId,
        );
        return;
      }
      final capabilityFuture = client
          .probePersonaWriteSupport()
          .then<bool?>((value) => value)
          .catchError((Object _) => null);
      final personas = await client.fetchPersonas();
      final writable = await capabilityFuture;
      if (!isCurrent()) {
        return;
      }
      _loadedProfileId = profileId;
      final capability = writable == true
          ? PersonaWriteCapability.writable
          : writable == false
              ? PersonaWriteCapability.readOnly
              : PersonaWriteCapability.unknown;
      state = PersonaCatalogState(
        personas: personas,
        loadedProfileId: profileId,
        profileId: profileId,
        capability: capability,
      );
    } on ApiException catch (error) {
      if (!isCurrent()) {
        return;
      }
      state = PersonaCatalogState(
        personas: profileChanged ? const [] : state.personas,
        error: error.message,
        loadedProfileId: profileChanged ? null : state.loadedProfileId,
        profileId: profileId,
        capability: state.capability,
      );
    } catch (error) {
      if (!isCurrent()) {
        return;
      }
      state = PersonaCatalogState(
        personas: profileChanged ? const [] : state.personas,
        error: error.toString(),
        loadedProfileId: profileChanged ? null : state.loadedProfileId,
        profileId: profileId,
        capability: state.capability,
      );
    }
  }

  Future<AstrBotApiClient> _requireClient() async {
    final client = await _ref.read(apiClientProvider.future);
    if (client == null) {
      throw ApiException(message: '尚未配置可用的实例。');
    }
    return client;
  }

  void _demoteIfWriteUnsupported(ApiException error) {
    final status = error.statusCode;
    if (status == 403 || status == 404 || status == 405) {
      state = state.copyWith(capability: PersonaWriteCapability.readOnly);
    }
  }

  List<PersonaInfo> _withPersona(PersonaInfo persona) {
    final list = [...state.personas];
    final index = list.indexWhere((item) => item.id == persona.id);
    if (index == -1) {
      list.add(persona);
    } else {
      list[index] = persona;
    }
    return list;
  }

  /// Creates a persona and adds it to the shared catalog on success.
  Future<PersonaInfo> createPersona(PersonaDraft draft) async {
    final profileId = _profileId;
    final client = await _requireClient();
    try {
      await client.createPersona(draft);
    } on ApiException catch (error) {
      if (mounted) {
        _demoteIfWriteUnsupported(error);
      }
      rethrow;
    }
    final persona = draft.toPersona(now: DateTime.now());
    if (mounted && _profileId == profileId) {
      state = state.copyWith(personas: _withPersona(persona));
    }
    return persona;
  }

  /// Updates a persona and replaces it in the shared catalog on success.
  Future<PersonaInfo> updatePersona(PersonaDraft draft) async {
    final profileId = _profileId;
    final client = await _requireClient();
    PersonaInfo? existing;
    for (final item in state.personas) {
      if (item.id == draft.personaId) {
        existing = item;
        break;
      }
    }
    try {
      await client.updatePersona(draft);
    } on ApiException catch (error) {
      if (mounted) {
        _demoteIfWriteUnsupported(error);
      }
      rethrow;
    }
    final persona = draft.toPersona(existing: existing, now: DateTime.now());
    if (mounted && _profileId == profileId) {
      state = state.copyWith(personas: _withPersona(persona));
    }
    return persona;
  }

  /// Deletes a persona and removes it from the shared catalog on success.
  Future<void> deletePersona(String personaId) async {
    final profileId = _profileId;
    final client = await _requireClient();
    try {
      await client.deletePersona(personaId);
    } on ApiException catch (error) {
      if (mounted) {
        _demoteIfWriteUnsupported(error);
      }
      rethrow;
    }
    if (mounted && _profileId == profileId) {
      state = state.copyWith(
        personas: [
          for (final persona in state.personas)
            if (persona.id != personaId) persona,
        ],
      );
    }
  }
}

final personaCatalogProvider =
    StateNotifierProvider<PersonaCatalog, PersonaCatalogState>((ref) {
  final catalog = PersonaCatalog(ref);
  ref.listen<String?>(
    profilesControllerProvider.select((state) => state.active?.id),
    (previous, next) {
      if (previous != next) {
        catalog.onActiveProfileChanged(next);
      }
    },
  );
  return catalog;
});
