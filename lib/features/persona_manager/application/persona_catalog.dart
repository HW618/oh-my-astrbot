import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';

class PersonaCatalogState {
  const PersonaCatalogState({
    this.personas = const [],
    this.loading = false,
    this.error,
    this.loadedProfileId,
  });

  final List<PersonaInfo> personas;
  final bool loading;
  final String? error;

  /// Profile id the [personas] list was loaded for. Null while empty/cleared.
  final String? loadedProfileId;

  bool get hasPersonas => personas.isNotEmpty;

  bool isFreshFor(String? profileId) =>
      profileId != null && loadedProfileId == profileId && hasPersonas;

  PersonaCatalogState copyWith({
    List<PersonaInfo>? personas,
    bool? loading,
    String? error,
    bool clearError = false,
    String? loadedProfileId,
    bool clearLoadedProfileId = false,
  }) =>
      PersonaCatalogState(
        personas: personas ?? this.personas,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
        loadedProfileId: clearLoadedProfileId
            ? null
            : (loadedProfileId ?? this.loadedProfileId),
      );
}

/// In-memory persona list for the active profile.
class PersonaCatalog extends StateNotifier<PersonaCatalogState> {
  PersonaCatalog(this._ref) : super(const PersonaCatalogState());

  final Ref _ref;
  String? _loadedProfileId;
  Future<void>? _inFlight;
  String? _inFlightProfileId;

  String? get _profileId => _ref.read(profilesControllerProvider).active?.id;

  /// Fetches personas for the active profile.
  ///
  /// When [force] is false and the list is already loaded, keeps it painted
  /// while a background refresh runs. An in-flight load is only reused for the
  /// same profile id; a profile switch starts a new fetch.
  Future<void> load({bool force = false}) {
    final profileId = _profileId;
    final existing = _inFlight;
    if (existing != null &&
        !force &&
        _inFlightProfileId == profileId) {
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
      state = const PersonaCatalogState(loading: true);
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

    final profileChanged = _loadedProfileId != profileId;
    if (profileChanged) {
      _loadedProfileId = profileId;
      state = const PersonaCatalogState(loading: true);
    } else if (force || !state.hasPersonas) {
      state = state.copyWith(loading: true, clearError: true);
    } else {
      state = state.copyWith(clearError: true);
    }

    try {
      final client = await _ref.read(apiClientProvider.future);
      if (_profileId != profileId) {
        return;
      }
      if (client == null) {
        state = const PersonaCatalogState(error: '尚未配置可用的实例。');
        return;
      }
      final personas = await client.fetchPersonas();
      if (_profileId != profileId) {
        return;
      }
      _loadedProfileId = profileId;
      state = PersonaCatalogState(
        personas: personas,
        loadedProfileId: profileId,
      );
    } on ApiException catch (error) {
      if (_profileId != profileId) {
        return;
      }
      state = PersonaCatalogState(
        personas: profileChanged ? const [] : state.personas,
        error: error.message,
        loadedProfileId: profileChanged ? null : state.loadedProfileId,
      );
    } catch (error) {
      if (_profileId != profileId) {
        return;
      }
      state = PersonaCatalogState(
        personas: profileChanged ? const [] : state.personas,
        error: error.toString(),
        loadedProfileId: profileChanged ? null : state.loadedProfileId,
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
