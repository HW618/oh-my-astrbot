import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';

class SessionsState {
  SessionsState({
    this.sessions = const [],
    this.loading = false,
    this.error,
    this.query = '',
    this.selectionMode = false,
    this.selectedIds = const {},
  });

  final List<ChatSession> sessions;
  final bool loading;
  final String? error;
  final String query;
  final bool selectionMode;
  final Set<String> selectedIds;

  List<ChatSession>? _filteredCache;
  List<SessionGroup>? _groupsCache;

  List<ChatSession> get filtered => _filteredCache ??= _computeFiltered();

  List<ChatSession> _computeFiltered() {
    final keyword = query.trim().toLowerCase();
    if (keyword.isEmpty) {
      return sessions;
    }
    return sessions
        .where((session) =>
            session.displayTitle.toLowerCase().contains(keyword) ||
            session.preview.toLowerCase().contains(keyword))
        .toList();
  }

  List<SessionGroup> get groups =>
      _groupsCache ??= SessionGroup.group(filtered);

  SessionsState copyWith({
    List<ChatSession>? sessions,
    bool? loading,
    String? error,
    bool clearError = false,
    String? query,
    bool? selectionMode,
    Set<String>? selectedIds,
  }) =>
      SessionsState(
        sessions: sessions ?? this.sessions,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
        query: query ?? this.query,
        selectionMode: selectionMode ?? this.selectionMode,
        selectedIds: selectedIds ?? this.selectedIds,
      );
}

class SessionsController extends StateNotifier<SessionsState> {
  SessionsController(this._ref, this._bootstrap)
      : super(_initialState(_ref, _bootstrap));

  final Ref _ref;
  final AppBootstrap _bootstrap;
  String? _loadedProfileId;

  static SessionsState _initialState(Ref ref, AppBootstrap bootstrap) {
    final active = ref.read(profilesControllerProvider).active;
    if (active == null) {
      return SessionsState();
    }
    return SessionsState(sessions: bootstrap.sessionCache.read(active.id));
  }

  String? get _profileId => _ref.read(profilesControllerProvider).active?.id;

  Future<AstrBotApiClient?> _client() => _ref.read(apiClientProvider.future);

  Future<void> refresh({bool silent = false}) async {
    final profile = _ref.read(profilesControllerProvider).active;
    if (profile == null) {
      state = SessionsState();
      return;
    }
    if (_loadedProfileId != profile.id) {
      _loadedProfileId = profile.id;
      state = state.copyWith(
        sessions: _bootstrap.sessionCache.read(profile.id),
        selectedIds: const {},
        selectionMode: false,
      );
    }
    if (!silent) {
      state = state.copyWith(loading: true, clearError: true);
    }
    final client = await _client();
    if (client == null) {
      state = state.copyWith(
        loading: false,
        error: '尚未登录，请先在设置中输入面板密码。',
      );
      return;
    }
    try {
      final sessions = mergeSessionSummaries(
        remote: await client.listSessions(),
        local: state.sessions,
      );
      if (!mounted) {
        return;
      }
      state = state.copyWith(
        sessions: sessions,
        loading: false,
        clearError: true,
      );
      await _bootstrap.sessionCache.write(profile.id, sessions);
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      state = state.copyWith(loading: false, error: error.message);
    } catch (error) {
      if (!mounted) {
        return;
      }
      state = state.copyWith(loading: false, error: error.toString());
    }
  }

  void setQuery(String value) {
    state = state.copyWith(query: value);
  }

  void toggleSelectionMode() {
    state = state.copyWith(
      selectionMode: !state.selectionMode,
      selectedIds: const {},
    );
  }

  void exitSelectionMode() {
    state = state.copyWith(selectionMode: false, selectedIds: const {});
  }

  void toggleSelected(String sessionId) {
    final selected = {...state.selectedIds};
    if (!selected.add(sessionId)) {
      selected.remove(sessionId);
    }
    state = state.copyWith(selectedIds: selected);
  }

  void selectAllFiltered() {
    state = state.copyWith(
      selectedIds: state.filtered.map((session) => session.id).toSet(),
    );
  }

  void upsertSession(ChatSession session) {
    final sessions = [...state.sessions];
    final index = sessions.indexWhere((item) => item.id == session.id);
    if (index == -1) {
      sessions.insert(0, session);
    } else {
      sessions[index] = session;
    }
    sessions.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    state = state.copyWith(sessions: sessions);
    final profileId = _profileId;
    if (profileId != null) {
      _bootstrap.sessionCache.write(profileId, sessions);
    }
  }

  Future<void> rename(ChatSession session, String title) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      return;
    }
    final client = await _client();
    if (client != null) {
      try {
        await client.renameSession(session.id, trimmed);
      } on ApiException catch (error) {
        state = state.copyWith(error: error.message);
        return;
      }
    }
    upsertSession(session.copyWith(title: trimmed, updatedAt: DateTime.now()));
  }

  Future<void> delete(ChatSession session) async {
    final client = await _client();
    if (client != null) {
      try {
        await client.deleteSession(session.id);
      } on ApiException catch (error) {
        state = state.copyWith(error: error.message);
        return;
      }
    }
    _removeLocally({session.id});
    final profileId = _profileId;
    if (profileId != null) {
      await _bootstrap.queuedPrompts.clearSession(profileId, session.id);
      await _bootstrap.pendingRuns.clear(profileId, session.id);
      await _bootstrap.drafts.clear(profileId, session.id);
    }
  }

  Future<void> deleteSelected() async {
    final ids = state.selectedIds.toSet();
    if (ids.isEmpty) {
      return;
    }
    final client = await _client();
    if (client != null) {
      try {
        await client.batchDeleteSessions(ids.toList());
      } on ApiException catch (error) {
        state = state.copyWith(error: error.message);
        return;
      }
    }
    _removeLocally(ids);
    final profileId = _profileId;
    if (profileId != null) {
      for (final id in ids) {
        await _bootstrap.queuedPrompts.clearSession(profileId, id);
        await _bootstrap.pendingRuns.clear(profileId, id);
        await _bootstrap.drafts.clear(profileId, id);
      }
    }
    state = state.copyWith(selectionMode: false, selectedIds: const {});
  }

  void _removeLocally(Set<String> ids) {
    final sessions =
        state.sessions.where((session) => !ids.contains(session.id)).toList();
    state = state.copyWith(sessions: sessions, selectedIds: const {});
    final profileId = _profileId;
    if (profileId != null) {
      _bootstrap.sessionCache.write(profileId, sessions);
    }
  }
}

final sessionsControllerProvider =
    StateNotifierProvider<SessionsController, SessionsState>((ref) {
  return SessionsController(ref, ref.watch(bootstrapProvider));
});

/// The session list API omits previews and often leaves `display_name` empty.
/// Keep any title or preview the client already learned locally.
List<ChatSession> mergeSessionSummaries({
  required List<ChatSession> remote,
  required List<ChatSession> local,
}) {
  final previous = {for (final session in local) session.id: session};
  return [
    for (final session in remote)
      _mergeSessionSummary(session, previous[session.id]),
  ];
}

ChatSession _mergeSessionSummary(ChatSession remote, ChatSession? local) {
  if (local == null) {
    return remote;
  }
  final title = remote.hasCustomTitle
      ? remote.title
      : (local.hasCustomTitle ? local.title : remote.title);
  final preview =
      remote.preview.trim().isEmpty ? local.preview : remote.preview;
  if (title == remote.title && preview == remote.preview) {
    return remote;
  }
  return remote.copyWith(title: title, preview: preview);
}
