import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/models/activity_display.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:oh_my_astrbot/core/network/chat_history_parser.dart';
import 'package:oh_my_astrbot/core/network/chat_stream_event.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/core/storage/pending_run_store.dart';
import 'package:oh_my_astrbot/features/sessions/application/sessions_controller.dart';

/// Outcome of [ChatController.applySelection].
enum ApplySelectionKind {
  /// Server bind succeeded, or no persona was requested.
  success,

  /// Persona kept locally; bind waits until a conversation exists.
  pending,

  /// Bind failed; persona selection was rolled back when a conversation existed.
  failure,
}

class ApplySelectionResult {
  const ApplySelectionResult._(this.kind, this.message);

  const ApplySelectionResult.success()
      : this._(ApplySelectionKind.success, null);

  const ApplySelectionResult.pending(String message)
      : this._(ApplySelectionKind.pending, message);

  const ApplySelectionResult.failure(String message)
      : this._(ApplySelectionKind.failure, message);

  final ApplySelectionKind kind;
  final String? message;

  bool get isFailure => kind == ApplySelectionKind.failure;
  bool get isPending => kind == ApplySelectionKind.pending;
}

/// How the UI should present an in-flight recovery.
enum ChatRecoveryPhase {
  /// No recovery is running.
  none,

  /// The stream dropped and recovery is under way, but it is still within the
  /// grace period where the UI shows no connection-related wording.
  silent,

  /// Recovery has outlived the grace period; the turn status may say so.
  visible,

  /// A cold start restored an unfinished turn from disk.
  coldStart,
}

class ChatState {
  const ChatState({
    this.messages = const [],
    this.session,
    this.loading = false,
    this.sending = false,
    this.error,
    this.selection = const ChatSelection(),
    this.runId,
    this.conversationId,
    this.stopped = false,
    this.resumable = false,
    this.interrupted = false,
    this.recoveryPhase = ChatRecoveryPhase.none,
    this.serverRunning = false,
  });

  final List<ChatMessage> messages;
  final ChatSession? session;
  final bool loading;
  final bool sending;
  final String? error;
  final ChatSelection selection;
  final String? runId;
  final String? conversationId;
  final bool stopped;
  final bool resumable;
  final bool interrupted;
  final ChatRecoveryPhase recoveryPhase;

  /// Whether the server last reported the run as still active.
  final bool serverRunning;

  bool get recovering => recoveryPhase != ChatRecoveryPhase.none;

  String get title => session?.displayTitle ?? '新对话';

  ChatMessage? get lastAssistant {
    for (var index = messages.length - 1; index >= 0; index--) {
      if (messages[index].isAssistant) {
        return messages[index];
      }
    }
    return null;
  }

  ChatState copyWith({
    List<ChatMessage>? messages,
    ChatSession? session,
    bool clearSession = false,
    bool? loading,
    bool? sending,
    String? error,
    bool clearError = false,
    ChatSelection? selection,
    String? runId,
    bool clearRunId = false,
    String? conversationId,
    bool clearConversationId = false,
    bool? stopped,
    bool? resumable,
    bool? interrupted,
    ChatRecoveryPhase? recoveryPhase,
    bool? serverRunning,
  }) =>
      ChatState(
        messages: messages ?? this.messages,
        session: clearSession ? null : (session ?? this.session),
        loading: loading ?? this.loading,
        sending: sending ?? this.sending,
        error: clearError ? null : (error ?? this.error),
        selection: selection ?? this.selection,
        runId: clearRunId ? null : (runId ?? this.runId),
        conversationId: clearConversationId
            ? null
            : (conversationId ?? this.conversationId),
        stopped: stopped ?? this.stopped,
        resumable: resumable ?? this.resumable,
        interrupted: interrupted ?? this.interrupted,
        recoveryPhase: recoveryPhase ?? this.recoveryPhase,
        serverRunning: serverRunning ?? this.serverRunning,
      );
}

class ChatController extends StateNotifier<ChatState> {
  ChatController(
    this._ref,
    this._bootstrap, {
    this.recoveryHintDelay = const Duration(seconds: 5),
  }) : super(
          ChatState(selection: _selectionFromProfile(_activeProfile(_ref))),
        );

  final Ref _ref;
  final AppBootstrap _bootstrap;

  /// How long a silent reconnect may last before the UI admits it is
  /// recovering. Kept configurable so tests do not wait five real seconds.
  final Duration recoveryHintDelay;

  CancelToken? _cancelToken;
  String? _activeAssistantId;
  String? _pendingUserText;
  final Map<String, DateTime> _toolStartedAt = {};
  final Set<String> _autoResumedRuns = {};
  Timer? _snapshotTimer;
  Timer? _recoveryTimer;
  Timer? _recoveryHintTimer;
  Timer? _resumeWatchdog;
  Timer? _streamFlushTimer;
  bool _recovering = false;
  bool _disposed = false;
  DateTime? _reasoningStartedAt;

  final StringBuffer _bufferedText = StringBuffer();
  bool _bufferedTextReplace = false;
  final StringBuffer _bufferedReasoning = StringBuffer();
  bool _bufferedReasoningReplace = false;
  int? _bufferedReasoningDurationMs;
  bool _hasBufferedDelta = false;

  /// The profile that owns the active turn. Captured per stream so a profile
  /// switch cannot send an old session's snapshot into the new profile.
  String? _turnProfileId;

  /// An SSE `error` frame ends the turn even if the socket closes normally.
  String? _streamError;

  /// Bumped whenever the user opens another conversation. Stream teardown uses
  /// it instead of comparing session ids, which server frames may rewrite.
  int _sessionEpoch = 0;
  DateTime _lastEventAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _backgroundedAt;

  /// Invalidates snapshot writes that were already in flight when a turn
  /// completed, so they cannot resurrect the pending record.
  int _pendingToken = 0;

  /// Local persona is selected but not yet bound on the server.
  bool _personaBindPending = false;

  /// Conversation id of the last successful server persona bind.
  /// Skip rebind only when this matches the current conversation.
  String? _boundPersonaConversationId;

  static const Duration _recoveryPollInterval = Duration(seconds: 2);
  static const int _maxRecoveryAttempts = 60;
  static const Duration _snapshotInterval = Duration(seconds: 1);
  static const Duration _streamFlushInterval = Duration(milliseconds: 24);

  static ServerProfile? _activeProfile(Ref ref) =>
      ref.read(profilesControllerProvider).active;

  static ChatSelection _selectionFromProfile(ServerProfile? profile) {
    if (profile == null) {
      return const ChatSelection();
    }
    return ChatSelection(
      configId: profile.configId,
      configName: profile.configName,
      providerId: profile.selectedProviderId,
      modelId: profile.selectedModelId,
      modelName: profile.displayModel,
    );
  }

  ServerProfile? get profile => _ref.read(profilesControllerProvider).active;

  Future<AstrBotApiClient?> _client() => _ref.read(apiClientProvider.future);

  String get _sessionKey => state.session?.id ?? 'new';

  PendingRunStore get _pendingStore => _bootstrap.pendingRuns;

  PendingRun? _pendingRun() {
    final currentProfile = profile;
    if (currentProfile == null) {
      return null;
    }
    return _pendingStore.read(currentProfile.id);
  }

  /// The conversation with an unfinished generation, if the last session was
  /// interrupted by a process death or a suspended socket.
  String? get pendingSessionId => _pendingRun()?.sessionId;

  ChatMessage? _messageById(String? id) {
    if (id == null) {
      return null;
    }
    for (final message in state.messages) {
      if (message.id == id) {
        return message;
      }
    }
    return null;
  }

  ChatMessage? get _firstUserMessage {
    for (final message in state.messages) {
      if (message.isUser) {
        return message;
      }
    }
    return null;
  }

  /// Writes the in-flight generation so a killed process can still point the
  /// next launch at the session the server is (or was) completing.
  Future<void> _persistPending({bool force = false, String? profileId}) async {
    if (force) {
      _snapshotTimer?.cancel();
      _snapshotTimer = null;
    }
    final ownerId = profileId ?? _turnProfileId ?? profile?.id;
    if (ownerId == null || _disposed) {
      return;
    }
    final pending = _pendingStore.read(ownerId);
    if (!state.sending && pending == null) {
      return;
    }
    final sessionId = state.session?.id;
    final assistantId = _activeAssistantId ?? pending?.assistantId;
    if (sessionId == null || sessionId.isEmpty || assistantId == null) {
      return;
    }
    final assistant = _messageById(assistantId);
    final userMessage = _firstUserMessage;
    final token = _pendingToken;
    await _pendingStore.write(
      PendingRun(
        profileId: ownerId,
        sessionId: sessionId,
        assistantId: assistantId,
        runId: state.runId ?? pending?.runId,
        userText:
            _pendingUserText ?? pending?.userText ?? userMessage?.text ?? '',
        text: assistant?.text ?? pending?.text ?? '',
        reasoning: assistant?.reasoningText ?? pending?.reasoning ?? '',
        startedAt:
            pending?.startedAt ?? userMessage?.createdAt ?? DateTime.now(),
      ),
    );
    if (token != _pendingToken) {
      // The turn finished (or was superseded) while this write was queued.
      // Drop the record only when it is still ours.
      if (_pendingStore.read(ownerId)?.assistantId == assistantId) {
        await _pendingStore.clear(ownerId);
      }
    }
  }

  /// Coalesces stream updates into at most one disk write per second; the
  /// server history remains authoritative, the snapshot only bridges a kill.
  void _scheduleSnapshot() {
    if (_snapshotTimer != null) {
      return;
    }
    _snapshotTimer = Timer(_snapshotInterval, () {
      _snapshotTimer = null;
      unawaited(_persistPending(force: true));
    });
  }

  Future<void> _clearPending({String? profileId}) async {
    _snapshotTimer?.cancel();
    _snapshotTimer = null;
    _pendingToken++;
    final ownerId = profileId ?? _turnProfileId ?? profile?.id;
    if (ownerId == null) {
      return;
    }
    await _pendingStore.clear(ownerId);
    _pendingUserText = null;
  }

  /// Flushes the partial answer before the OS suspends the process.
  Future<void> persistStreamSnapshot() async {
    _flushStreamBuffer();
    if (state.sending || _pendingRun() != null) {
      await _persistPending(force: true);
    }
  }

  /// Remembers when the app went to the background so a suspended socket can
  /// be distinguished from a short app switch.
  Future<void> handleAppPaused() async {
    _backgroundedAt ??= DateTime.now();
    await persistStreamSnapshot();
  }

  void _cancelRecovery() {
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
    _resumeWatchdog?.cancel();
    _resumeWatchdog = null;
  }

  /// Marks the turn as recovering and, after [recoveryHintDelay], lets the UI
  /// admit it. A cold-start restore is announced immediately instead.
  void _startRecoveryHint({bool coldStart = false}) {
    if (!mounted || _disposed) {
      return;
    }
    if (coldStart) {
      _recoveryHintTimer?.cancel();
      _recoveryHintTimer = null;
      state = state.copyWith(recoveryPhase: ChatRecoveryPhase.coldStart);
      return;
    }
    if (state.recoveryPhase == ChatRecoveryPhase.none) {
      state = state.copyWith(recoveryPhase: ChatRecoveryPhase.silent);
    }
    if (state.recoveryPhase != ChatRecoveryPhase.silent ||
        _recoveryHintTimer != null) {
      return;
    }
    _recoveryHintTimer = Timer(recoveryHintDelay, () {
      _recoveryHintTimer = null;
      if (!mounted || _disposed) {
        return;
      }
      if (state.recoveryPhase == ChatRecoveryPhase.silent) {
        state = state.copyWith(recoveryPhase: ChatRecoveryPhase.visible);
      }
    });
  }

  void _clearRecoveryHint() {
    _recoveryHintTimer?.cancel();
    _recoveryHintTimer = null;
    if (state.recoveryPhase != ChatRecoveryPhase.none) {
      state = state.copyWith(recoveryPhase: ChatRecoveryPhase.none);
    }
  }

  String loadDraft() {
    final currentProfile = profile;
    if (currentProfile == null) {
      return '';
    }
    return _bootstrap.drafts.read(currentProfile.id, _sessionKey);
  }

  /// Persists [text] for [sessionKey], or the active session when omitted.
  ///
  /// Callers that flush before a session switch must pass the *previous* key;
  /// [_sessionKey] already reflects the destination after [openSession]/[newChat].
  Future<void> saveDraft(String text, {String? sessionKey}) async {
    final currentProfile = profile;
    if (currentProfile == null) {
      return;
    }
    if (!_ref.read(settingsControllerProvider).saveDrafts) {
      return;
    }
    await _bootstrap.drafts.write(
      currentProfile.id,
      sessionKey ?? _sessionKey,
      text,
    );
  }

  Future<void> clearDraft({String? sessionKey}) async {
    final currentProfile = profile;
    if (currentProfile == null) {
      return;
    }
    await _bootstrap.drafts.clear(
      currentProfile.id,
      sessionKey ?? _sessionKey,
    );
  }

  void syncSelectionFromProfile() {
    final currentProfile = profile;
    if (currentProfile == null) {
      return;
    }
    state = state.copyWith(
      selection: ChatSelection(
        configId: currentProfile.configId,
        configName: currentProfile.configName,
        personaId: state.selection.personaId,
        personaName: state.selection.personaName,
        providerId: currentProfile.selectedProviderId,
        modelId: currentProfile.selectedModelId,
        modelName: currentProfile.displayModel,
      ),
    );
  }

  void _resetStreamBuffer() {
    _streamFlushTimer?.cancel();
    _streamFlushTimer = null;
    _bufferedText.clear();
    _bufferedTextReplace = false;
    _bufferedReasoning.clear();
    _bufferedReasoningReplace = false;
    _bufferedReasoningDurationMs = null;
    _hasBufferedDelta = false;
  }

  void newChat() {
    _cancelRecovery();
    _clearRecoveryHint();
    _cancelToken?.cancel();
    _snapshotTimer?.cancel();
    _snapshotTimer = null;
    _resetStreamBuffer();
    _sessionEpoch++;
    _turnProfileId = null;
    _activeAssistantId = null;
    _pendingUserText = null;
    _personaBindPending = false;
    _boundPersonaConversationId = null;
    state = ChatState(selection: _selectionFromProfile(profile));
  }

  Future<void> openSession(ChatSession session, {bool force = false}) async {
    if (!force &&
        state.session?.id == session.id &&
        state.messages.isNotEmpty) {
      return;
    }
    _cancelRecovery();
    _clearRecoveryHint();
    _cancelToken?.cancel();
    _snapshotTimer?.cancel();
    _snapshotTimer = null;
    _resetStreamBuffer();
    _sessionEpoch++;
    _turnProfileId = profile?.id;
    _activeAssistantId = null;
    _pendingUserText = null;
    state = state.copyWith(
      session: session,
      messages: const [],
      loading: true,
      sending: false,
      clearError: true,
      clearRunId: true,
      clearConversationId: true,
      stopped: false,
      resumable: false,
      interrupted: false,
      serverRunning: false,
    );

    final client = await _client();
    if (client == null) {
      if (!mounted) {
        return;
      }
      state = state.copyWith(
        loading: false,
        error: '请先在设置中配置一个可用的 AstrBot 实例。',
      );
      return;
    }

    try {
      final parsed = await client.getSession(session.id);
      if (!mounted) {
        return;
      }
      state = state.copyWith(
        session: parsed.session.copyWith(
          title: parsed.session.title.isEmpty
              ? session.displayTitle
              : parsed.session.title,
        ),
        messages: parsed.messages,
        loading: false,
        clearError: true,
      );
      // A conversation opened from the drawer can still have a generation the
      // server has not finished; keep syncing it until the answer is saved.
      final pending = _pendingRun();
      if (pending != null && pending.sessionId == session.id) {
        _activeAssistantId = pending.assistantId;
        _pendingUserText = pending.userText;
        _startRecoveryHint(coldStart: true);
        await _recoverSession(sessionId: session.id);
      }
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

  Future<void> reloadCurrentSession() async {
    final session = state.session;
    if (session == null) {
      return;
    }
    await openSession(session, force: true);
  }

  Future<void> send(
    String rawText, {
    List<AttachmentRef> attachments = const [],
  }) async {
    final text = rawText.trim();
    if (text.isEmpty && attachments.isEmpty) {
      return;
    }
    if (state.sending) {
      return;
    }

    final client = await _client();
    if (client == null) {
      state = state.copyWith(error: '尚未配置可用的 AstrBot 实例。');
      return;
    }

    final currentProfile = profile;
    if (currentProfile == null) {
      state = state.copyWith(error: '尚未配置 AstrBot 实例。');
      return;
    }

    // AstrBot's `/chat` route rejects messages without a session, and the
    // dashboard creates one before the first send. Do the same so a brand new
    // conversation no longer fails with "missing key: session_id".
    await clearDraft();
    _cancelRecovery();
    _clearRecoveryHint();
    _autoResumedRuns.clear();
    // Claim the turn for this profile before clearing the previous record, so
    // a snapshot from another profile is never touched here.
    _turnProfileId = currentProfile.id;
    await _clearPending();
    final existing = state.session;
    final ChatSession session;
    if (existing != null && existing.id.isNotEmpty) {
      session = existing;
    } else {
      final created = await client.createSession();
      if (!mounted) {
        return;
      }
      if (created == null || created.id.isEmpty) {
        state = state.copyWith(error: '无法创建新对话，请稍后重试。');
        return;
      }
      session = created.copyWith(title: '新对话', updatedAt: DateTime.now());
      state = state.copyWith(
        session: session,
        conversationId: session.id,
        clearError: true,
      );
      _ref.read(sessionsControllerProvider.notifier).upsertSession(session);
    }

    // Flush a pending local persona bind now that a conversation id exists.
    if (!await _flushPendingPersona(client, session.id)) {
      return;
    }

    final now = DateTime.now();
    final userId = 'local-user-${now.microsecondsSinceEpoch}';
    final assistantId = 'local-assistant-${now.microsecondsSinceEpoch}';

    final userParts = <MessagePart>[
      if (text.isNotEmpty) TextPart(text),
      for (final attachment in attachments.where((a) => a.isImage))
        ImagePart(attachment),
    ];
    final userMessage = ChatMessage(
      id: userId,
      role: ChatRole.user,
      parts: userParts,
      createdAt: now,
      sessionId: session.id,
      attachments: attachments,
    );
    final assistantMessage = ChatMessage(
      id: assistantId,
      role: ChatRole.assistant,
      parts: const [],
      createdAt: now.add(const Duration(milliseconds: 1)),
      modelName: state.selection.modelName,
      streaming: true,
      sessionId: session.id,
    );

    _activeAssistantId = assistantId;
    _toolStartedAt.clear();
    _reasoningStartedAt = null;
    _pendingUserText = text;
    state = state.copyWith(
      messages: [...state.messages, userMessage, assistantMessage],
      sending: true,
      clearError: true,
      stopped: false,
      resumable: false,
      interrupted: false,
      clearRunId: true,
      serverRunning: false,
    );
    await _persistPending(force: true);

    final selection = state.selection;
    final stream = client.streamChat(
      message: text,
      sessionId: session.id,
      configId: selection.configId ?? currentProfile.configId,
      configName: selection.configName ?? currentProfile.configName,
      selectedProvider: selection.providerId,
      selectedModel: selection.modelId,
      attachments: attachments,
      enableReasoning: _ref.read(settingsControllerProvider).activityDisplay !=
          ActivityDisplay.hidden,
      enableStreaming: _ref.read(settingsControllerProvider).streamingEnabled,
      cancelToken: _cancelToken = CancelToken(),
    );

    await _consume(
      stream,
      assistantId: assistantId,
      firstUserText: text,
      profileId: currentProfile.id,
    );
  }

  Future<void> _consume(
    Stream<ChatStreamEvent> stream, {
    required String assistantId,
    String? firstUserText,
    bool isResume = false,
    String? profileId,
  }) async {
    _activeAssistantId = assistantId;
    _lastEventAt = DateTime.now();
    _streamError = null;
    final sessionId = state.session?.id;
    final epoch = _sessionEpoch;
    Object? failure;
    var done = false;
    try {
      await for (final event in stream) {
        if (!mounted || _disposed) {
          break;
        }
        _handleEvent(event);
        if (event.type == ChatStreamEventType.done) {
          done = true;
          break;
        }
      }
    } catch (error) {
      failure = error;
    }

    if (!mounted || _disposed) {
      _resetStreamBuffer();
      return;
    }
    _flushStreamBuffer();
    _finishReasoningSegment();

    if (_sessionEpoch != epoch) {
      // The user switched conversations while this stream was open. Keep the
      // snapshot so the old generation can still be recovered later.
      if (sessionId != null) {
        await _persistPendingForSession(
          sessionId,
          assistantId,
          profileId: profileId,
        );
        await _flushPendingPersonaForSession(sessionId, surfaceError: false);
      }
      return;
    }

    if (_streamError != null) {
      await _failTurn(_streamError!, profileId: profileId);
      return;
    }
    if (failure != null && !_isRecoverable(failure)) {
      if (isResume) {
        // The live run cannot be reattached (the server no longer knows it).
        // The persisted history is still authoritative, so reconcile with it
        // instead of surfacing an error for a stream the user never opened.
        state = state.copyWith(
          sending: false,
          interrupted: true,
          resumable: false,
          clearError: true,
          serverRunning: false,
        );
        await _persistPending(force: true, profileId: profileId);
        await _flushPendingPersonaIfNeeded();
        await _recoverFromInterruption(allowResume: false);
        return;
      }
      final message =
          failure is ApiException ? failure.message : failure.toString();
      await _failTurn(message, profileId: profileId);
      return;
    }

    if (done) {
      _finishAssistant(stopped: false);
      _clearRecoveryHint();
      state = state.copyWith(
        sending: false,
        interrupted: false,
        resumable: false,
        clearError: true,
        clearRunId: true,
        serverRunning: false,
      );
      await _clearPending(profileId: profileId);
      await _flushPendingPersonaIfNeeded();
    } else if (state.stopped) {
      _finishAssistant(stopped: true);
      _clearRecoveryHint();
      state = state.copyWith(
        sending: false,
        interrupted: false,
        resumable: false,
        serverRunning: false,
      );
      await _clearPending(profileId: profileId);
      await _flushPendingPersonaIfNeeded();
    } else {
      _finishAssistant(stopped: false);
      state = state.copyWith(
        sending: false,
        interrupted: true,
        resumable: !isResume && state.runId != null,
        clearRunId: isResume,
        clearError: true,
        recoveryPhase: ChatRecoveryPhase.silent,
      );
      await _persistPending(force: true, profileId: profileId);
      await _flushPendingPersonaIfNeeded();
      await _recoverFromInterruption(allowResume: !isResume);
    }
    _ensureSession(firstUserText);
  }

  /// A transport failure can be reconciled with server history. Anything the
  /// server rejected (4xx / business error) is final and must be shown.
  bool _isRecoverable(Object failure) =>
      failure is ApiException ? failure.isNetworkError : true;

  Future<void> _failTurn(String message, {String? profileId}) async {
    _failAssistant(message);
    _clearRecoveryHint();
    state = state.copyWith(
      sending: false,
      interrupted: true,
      resumable: false,
      clearRunId: true,
      serverRunning: false,
      error: message,
    );
    await _clearPending(profileId: profileId);
    await _flushPendingPersonaIfNeeded();
  }

  Future<void> _recoverFromInterruption({bool allowResume = true}) async {
    final sessionId =
        state.session?.id ?? state.conversationId ?? _pendingRun()?.sessionId;
    _startRecoveryHint();
    if (allowResume && state.runId != null && !state.sending) {
      if (_autoResumedRuns.add(state.runId!)) {
        if (await resumeRun()) {
          return;
        }
      }
    }
    if (sessionId == null || sessionId.isEmpty) {
      return;
    }
    await _recoverSession(sessionId: sessionId);
  }

  /// Reconciles the conversation with the server after a dropped stream.
  ///
  /// The server keeps generating without the client and persists the final
  /// answer, so history is authoritative. While the server still reports the
  /// run as active the session is polled until the answer lands.
  Future<void> _recoverSession({
    required String sessionId,
    int attempt = 0,
  }) async {
    if (!mounted || _disposed || _recovering) {
      return;
    }
    _recovering = true;
    try {
      final client = await _client();
      if (!mounted || _disposed) {
        return;
      }
      if (client == null) {
        if (state.session?.id == sessionId && !state.sending) {
          _failRecovery('尚未登录或未配置实例，登录后可继续恢复上一条回答。');
        }
        return;
      }
      final parsed = await client.getSession(sessionId);
      if (!mounted ||
          _disposed ||
          state.session?.id != sessionId ||
          state.sending) {
        return;
      }
      final pending = _pendingRun();
      _applyParsedSession(parsed, pending: pending);
      if (!_historySettled(parsed, pending)) {
        if (attempt >= _maxRecoveryAttempts) {
          _failRecovery('服务端仍在生成这条回答，稍后刷新会话即可查看完整内容。');
          return;
        }
        state = state.copyWith(
          loading: false,
          interrupted: true,
          resumable: false,
        );
        _scheduleRecoveryPoll(sessionId, attempt + 1);
        return;
      }
      _cancelRecovery();
      _clearRecoveryHint();
      await _clearPending();
      state = state.copyWith(
        loading: false,
        sending: false,
        interrupted: false,
        resumable: false,
        clearError: true,
        clearRunId: true,
        serverRunning: false,
      );
    } on ApiException catch (error) {
      if (!mounted ||
          _disposed ||
          state.session?.id != sessionId ||
          state.sending) {
        return;
      }
      if (error.isNetworkError && attempt < _maxRecoveryAttempts) {
        state = state.copyWith(
          loading: false,
          sending: false,
          interrupted: true,
          resumable: false,
        );
        _scheduleRecoveryPoll(sessionId, attempt + 1);
        return;
      }
      _failRecovery('暂时无法从服务端同步完整回答：${error.message}');
    } catch (error) {
      if (!mounted ||
          _disposed ||
          state.session?.id != sessionId ||
          state.sending) {
        return;
      }
      _failRecovery('暂时无法从服务端同步完整回答：$error');
    } finally {
      _recovering = false;
    }
  }

  void _failRecovery(String message) {
    _clearRecoveryHint();
    state = state.copyWith(
      loading: false,
      sending: false,
      interrupted: true,
      resumable: false,
      error: message,
    );
  }

  bool _historySettled(ParsedSession parsed, PendingRun? pending) {
    if (parsed.isRunning) {
      return false;
    }
    if (parsed.messages.isEmpty) {
      return pending == null;
    }
    return _hasAnswerForLastUser(parsed.messages);
  }

  /// Whether the conversation already contains an assistant reply after the
  /// latest user message.
  bool _hasAnswerForLastUser(List<ChatMessage> messages) {
    final lastUser = messages.lastIndexWhere((message) => message.isUser);
    if (lastUser == -1) {
      return true;
    }
    for (var index = lastUser + 1; index < messages.length; index++) {
      if (messages[index].isAssistant) {
        return true;
      }
    }
    return false;
  }

  void _applyParsedSession(ParsedSession parsed, {PendingRun? pending}) {
    final existing = state.session;
    final title = parsed.session.title.trim();
    var messages = parsed.messages;
    // While the server is still generating it may not expose the in-flight
    // reply yet. Keep the locally rendered partial bubble so the screen does
    // not jump back to the user's question until the final answer lands.
    if (pending != null &&
        parsed.isRunning &&
        !_hasAnswerForLastUser(messages)) {
      final partial = _pendingAssistantMessage(pending);
      if (partial != null) {
        messages = [...messages, partial];
      }
    }
    state = state.copyWith(
      session: parsed.session.copyWith(
        id: parsed.session.id.isEmpty ? existing?.id : parsed.session.id,
        title: title.isEmpty ? (existing?.title ?? '新对话') : title,
      ),
      messages: messages,
      loading: false,
      sending: false,
      serverRunning: parsed.isRunning,
    );
  }

  void _scheduleRecoveryPoll(String sessionId, int nextAttempt) {
    _cancelRecovery();
    _recoveryTimer = Timer(_recoveryPollInterval, () {
      if (!mounted || _disposed || state.session?.id != sessionId) {
        return;
      }
      unawaited(_recoverSession(sessionId: sessionId, attempt: nextAttempt));
    });
  }

  /// Called after a cold start: shows the last unfinished answer and asks the
  /// server for the complete turn.
  Future<bool> restorePendingRun() async {
    if (!mounted || _disposed) {
      return false;
    }
    final pending = _pendingRun();
    if (pending == null || state.sending) {
      return false;
    }
    _cancelRecovery();
    _cancelToken?.cancel();
    _cancelToken = null;
    _activeAssistantId = pending.assistantId;
    _pendingUserText = pending.userText;
    if (state.session?.id != pending.sessionId) {
      state = state.copyWith(
        session: ChatSession(
          id: pending.sessionId,
          title: '新对话',
          updatedAt: pending.startedAt,
        ),
        messages: _messagesFromPending(pending),
        loading: true,
        clearError: true,
        clearRunId: true,
        stopped: false,
        resumable: false,
        interrupted: true,
        runId: pending.runId,
        recoveryPhase: ChatRecoveryPhase.coldStart,
      );
    } else {
      state = state.copyWith(
        messages: state.messages.isEmpty
            ? _messagesFromPending(pending)
            : state.messages,
        loading: true,
        interrupted: true,
        runId: pending.runId,
        recoveryPhase: ChatRecoveryPhase.coldStart,
      );
    }
    await _recoverSession(sessionId: pending.sessionId);
    return true;
  }

  /// Called when the app returns to the foreground.
  Future<void> handleAppResumed() async {
    if (!mounted || _disposed) {
      return;
    }
    final backgroundedAt = _backgroundedAt;
    _backgroundedAt = null;
    if (state.sending) {
      // A short switch can keep the live socket; if the OS already tore it
      // down, _consume sees the error and recovers automatically.
      await _persistPending(force: true);
      // A suspended socket can also stay silent instead of reporting a close.
      // After a real absence, reconcile with the server if no frame arrives
      // shortly after resuming.
      if (backgroundedAt != null &&
          DateTime.now().difference(backgroundedAt) >
              const Duration(seconds: 3)) {
        final resumedAt = DateTime.now();
        _resumeWatchdog?.cancel();
        _resumeWatchdog = Timer(const Duration(seconds: 8), () {
          _resumeWatchdog = null;
          if (!mounted || _disposed || !state.sending) {
            return;
          }
          if (_lastEventAt.isAfter(resumedAt)) {
            return;
          }
          // The stream stayed silent: cancel it so _consume falls back to the
          // server history instead of leaving an unfinished reply on screen.
          _cancelToken?.cancel();
        });
      }
      return;
    }
    final pending = _pendingRun();
    if (pending == null && !state.interrupted) {
      return;
    }
    final sessionId = state.session?.id ?? pending?.sessionId;
    if (sessionId == null || sessionId.isEmpty) {
      return;
    }
    await _recoverFromInterruption();
  }

  /// Retries reconciling the current conversation with the server.
  Future<void> retryRecovery() async {
    final sessionId = state.session?.id ?? _pendingRun()?.sessionId;
    if (sessionId == null || sessionId.isEmpty) {
      return;
    }
    final runId = state.runId;
    if (runId != null) {
      _autoResumedRuns.remove(runId);
    }
    state = state.copyWith(clearError: true);
    await _recoverFromInterruption();
  }

  Future<void> _persistPendingForSession(
    String sessionId,
    String assistantId, {
    String? profileId,
  }) async {
    final ownerId = profileId ?? _turnProfileId ?? profile?.id;
    if (ownerId == null) {
      return;
    }
    final existing = _pendingStore.read(ownerId);
    final sameSession = existing?.sessionId == sessionId;
    final assistant = _messageById(assistantId);
    final userMessage = _firstUserMessage;
    await _pendingStore.write(
      PendingRun(
        profileId: ownerId,
        sessionId: sessionId,
        assistantId: assistantId,
        runId: state.runId ?? (sameSession ? existing?.runId : null),
        userText: _pendingUserText ??
            (sameSession ? existing?.userText : null) ??
            userMessage?.text ??
            '',
        text: assistant?.text ?? (sameSession ? existing?.text : null) ?? '',
        reasoning: assistant?.reasoningText ??
            (sameSession ? existing?.reasoning : null) ??
            '',
        startedAt: (sameSession ? existing?.startedAt : null) ??
            userMessage?.createdAt ??
            DateTime.now(),
      ),
    );
  }

  List<ChatMessage> _messagesFromPending(PendingRun pending) {
    final messages = <ChatMessage>[];
    if (pending.userText.trim().isNotEmpty) {
      messages.add(
        ChatMessage(
          id: '${pending.assistantId}-user',
          role: ChatRole.user,
          parts: [TextPart(pending.userText)],
          createdAt: pending.startedAt,
          sessionId: pending.sessionId,
        ),
      );
    }
    final assistant = _pendingAssistantMessage(pending);
    if (assistant != null) {
      messages.add(assistant);
    }
    return messages;
  }

  ChatMessage? _pendingAssistantMessage(PendingRun pending) {
    if (pending.text.isEmpty && pending.reasoning.isEmpty) {
      return null;
    }
    return ChatMessage(
      id: pending.assistantId,
      role: ChatRole.assistant,
      parts: [
        if (pending.reasoning.isNotEmpty)
          ReasoningPart(text: pending.reasoning),
        if (pending.text.isNotEmpty) TextPart(pending.text),
      ],
      createdAt: pending.startedAt.add(const Duration(milliseconds: 1)),
      sessionId: pending.sessionId,
    );
  }

  void _handleEvent(ChatStreamEvent event) {
    _lastEventAt = DateTime.now();

    int? finishedDurationMs;
    if (event.type == ChatStreamEventType.reasoning) {
      _reasoningStartedAt ??= DateTime.now();
    } else {
      final started = _reasoningStartedAt;
      if (started != null) {
        _reasoningStartedAt = null;
        final elapsed = DateTime.now().difference(started).inMilliseconds;
        finishedDurationMs = elapsed < 0 ? 0 : elapsed;
        if (_bufferedReasoning.isNotEmpty) {
          _bufferedReasoningDurationMs ??= finishedDurationMs;
          _hasBufferedDelta = true;
        }
      }
    }

    if (state.recoveryPhase != ChatRecoveryPhase.none) {
      _clearRecoveryHint();
    }

    // Coalesce all metadata updates from this frame into a single state emit.
    var nextRunId = state.runId;
    if (event.runId != null && event.runId!.isNotEmpty) {
      nextRunId = event.runId;
    }
    var nextConversationId = state.conversationId;
    if (event.conversationId != null && event.conversationId!.isNotEmpty) {
      nextConversationId = event.conversationId;
    }
    var nextSession = state.session;
    if (event.sessionId != null && event.sessionId!.isNotEmpty) {
      final existing = nextSession;
      if (existing == null) {
        nextSession = ChatSession(
          id: event.sessionId!,
          title: '新对话',
          updatedAt: DateTime.now(),
        );
      } else if (existing.id != event.sessionId) {
        nextSession = existing.copyWith(id: event.sessionId!);
      }
    }

    String? renamedFromId;
    String? renamedToId;
    if (event.messageId != null &&
        event.messageId!.isNotEmpty &&
        _activeAssistantId != null &&
        _activeAssistantId!.startsWith('local-')) {
      renamedFromId = _activeAssistantId;
      _activeAssistantId = event.messageId;
      renamedToId = event.messageId;
    }
    if (event.savedMessageId != null &&
        event.savedMessageId!.isNotEmpty &&
        _activeAssistantId != null &&
        _activeAssistantId != event.savedMessageId) {
      renamedFromId ??= _activeAssistantId;
      _activeAssistantId = event.savedMessageId;
      renamedToId = event.savedMessageId;
    }

    final hasMetadataChange = nextRunId != state.runId ||
        nextConversationId != state.conversationId ||
        !identical(nextSession, state.session) ||
        renamedToId != null;

    var immediateFlush = false;
    ToolCallInfo? enrichedToolCall;
    String? streamError;

    switch (event.type) {
      case ChatStreamEventType.text:
        // AstrBot's `complete` frame pairs the final answer with the reasoning
        // aggregate; apply both so the thinking lands in the activity group and
        // the body keeps only the answer.
        if (event.reasoning != null) {
          _bufferReasoning(
            event.reasoning!,
            isDelta: event.reasoningIsDelta,
          );
        }
        if (event.text != null) {
          _bufferText(event.text!, isDelta: event.isDelta);
        }
      case ChatStreamEventType.reasoning:
        if (event.reasoning != null) {
          _bufferReasoning(
            event.reasoning!,
            isDelta: event.reasoningIsDelta,
          );
        }
      case ChatStreamEventType.toolCall:
      case ChatStreamEventType.toolResult:
        if (event.toolCall != null) {
          immediateFlush = true;
          final call = event.toolCall!;
          final started =
              _toolStartedAt.putIfAbsent(call.id, () => DateTime.now());
          final elapsed = DateTime.now().difference(started).inMilliseconds;
          enrichedToolCall = call.copyWith(
            durationMs: call.durationMs ??
                (call.status == ToolCallStatus.running ? null : elapsed),
          );
        }
      case ChatStreamEventType.error:
        immediateFlush = true;
        streamError = event.error ?? '生成失败';
        _streamError = streamError;
      case ChatStreamEventType.done:
        immediateFlush = true;
      case ChatStreamEventType.meta:
      case ChatStreamEventType.artifact:
      case ChatStreamEventType.unknown:
        break;
    }

    final shouldApplyImmediately = immediateFlush ||
        hasMetadataChange ||
        finishedDurationMs != null ||
        _streamFlushTimer == null;

    if (immediateFlush) {
      _streamFlushTimer?.cancel();
      _streamFlushTimer = null;
    }

    if (shouldApplyImmediately) {
      _applyStreamChanges(
        runId: nextRunId,
        conversationId: nextConversationId,
        session: nextSession,
        renamedFromId: renamedFromId,
        renamedToId: renamedToId,
        finishedReasoningDurationMs: finishedDurationMs,
        toolCall: enrichedToolCall,
        error: streamError,
      );
      if (!immediateFlush && _streamFlushTimer == null) {
        // Cooldown window coalesces rapid token bursts into ~40fps UI updates
        // while keeping the leading token at 0ms latency.
        _streamFlushTimer = Timer(_streamFlushInterval, _onStreamFlushTimer);
      }
    }
    _scheduleSnapshot();
  }

  void _onStreamFlushTimer() {
    _streamFlushTimer = null;
    if (!mounted || _disposed || !_hasBufferedDelta) {
      return;
    }
    _applyStreamChanges();
    // Arm another cooldown window in case more chunks are still streaming in.
    _streamFlushTimer = Timer(_streamFlushInterval, _onStreamFlushTimer);
  }

  void _flushStreamBuffer() {
    _streamFlushTimer?.cancel();
    _streamFlushTimer = null;
    if (_hasBufferedDelta) {
      _applyStreamChanges();
    }
  }

  void _bufferText(String text, {required bool isDelta}) {
    final id = _activeAssistantId;
    if (id == null) {
      return;
    }
    final committed =
        _bufferedTextReplace ? '' : (_messageById(id)?.text ?? '');
    final effectiveLength = committed.length + _bufferedText.length;
    var replace = !isDelta;
    if (!replace) {
      if (effectiveLength == 0) {
        replace = true;
      } else if (text.length >= effectiveLength) {
        final effective =
            _bufferedText.isEmpty ? committed : '$committed$_bufferedText';
        if (text.startsWith(effective)) {
          replace = true;
        }
      }
    }
    if (replace) {
      _bufferedText
        ..clear()
        ..write(text);
      _bufferedTextReplace = true;
    } else {
      _bufferedText.write(text);
    }
    _hasBufferedDelta = true;
  }

  void _bufferReasoning(String text, {required bool isDelta}) {
    final id = _activeAssistantId;
    if (id == null) {
      return;
    }
    final committed = _bufferedReasoningReplace
        ? ''
        : (_messageById(id)?.reasoningText ?? '');
    final effectiveLength = committed.length + _bufferedReasoning.length;
    var replace = !isDelta;
    if (!replace) {
      if (effectiveLength == 0) {
        replace = true;
      } else if (text.length >= effectiveLength) {
        final effective = _bufferedReasoning.isEmpty
            ? committed
            : '$committed$_bufferedReasoning';
        if (text.startsWith(effective)) {
          replace = true;
        }
      }
    }
    if (replace) {
      _bufferedReasoning
        ..clear()
        ..write(text);
      _bufferedReasoningReplace = true;
    } else {
      _bufferedReasoning.write(text);
    }
    _hasBufferedDelta = true;
  }

  void _applyStreamChanges({
    String? runId,
    String? conversationId,
    ChatSession? session,
    String? renamedFromId,
    String? renamedToId,
    int? finishedReasoningDurationMs,
    ToolCallInfo? toolCall,
    String? error,
  }) {
    final targetId = _activeAssistantId;
    final lookupId = renamedFromId ?? targetId;
    List<ChatMessage>? updatedMessages;

    final hasMessageMutation = lookupId != null &&
        (renamedToId != null ||
            _hasBufferedDelta ||
            finishedReasoningDurationMs != null ||
            toolCall != null);

    if (hasMessageMutation) {
      final index =
          state.messages.indexWhere((message) => message.id == lookupId);
      if (index != -1) {
        var message = state.messages[index];
        if (renamedToId != null && message.id != renamedToId) {
          message = message.copyWith(id: renamedToId);
        }
        if (_bufferedReasoning.isNotEmpty || _bufferedReasoningReplace) {
          message = message.withReasoning(
            _bufferedReasoning.toString(),
            append: !_bufferedReasoningReplace,
            durationMs: _bufferedReasoningDurationMs,
          );
          _bufferedReasoning.clear();
          _bufferedReasoningReplace = false;
          _bufferedReasoningDurationMs = null;
        }
        if (finishedReasoningDurationMs != null) {
          final rIndex =
              message.parts.lastIndexWhere((part) => part is ReasoningPart);
          if (rIndex != -1) {
            final part = message.parts[rIndex] as ReasoningPart;
            if (part.durationMs == null) {
              final parts = [...message.parts];
              parts[rIndex] = ReasoningPart(
                text: part.text,
                durationMs: finishedReasoningDurationMs,
              );
              message = message.copyWith(parts: parts);
            }
          }
        }
        if (_bufferedText.isNotEmpty || _bufferedTextReplace) {
          message = message.withText(
            _bufferedText.toString(),
            append: !_bufferedTextReplace,
          );
          _bufferedText.clear();
          _bufferedTextReplace = false;
        }
        if (toolCall != null) {
          message = message.upsertToolCall(toolCall);
        }
        updatedMessages = [...state.messages];
        updatedMessages[index] = message;
      } else {
        _bufferedText.clear();
        _bufferedTextReplace = false;
        _bufferedReasoning.clear();
        _bufferedReasoningReplace = false;
        _bufferedReasoningDurationMs = null;
      }
    }
    _hasBufferedDelta = false;

    final nextRun = runId ?? state.runId;
    final nextConv = conversationId ?? state.conversationId;
    final nextSession = session ?? state.session;
    if (updatedMessages == null &&
        nextRun == state.runId &&
        nextConv == state.conversationId &&
        identical(nextSession, state.session) &&
        error == null) {
      return;
    }

    state = state.copyWith(
      messages: updatedMessages,
      runId: nextRun,
      conversationId: nextConv,
      session: nextSession,
      error: error,
    );
  }

  /// Stamps the duration of the reasoning segment that just ended, so the
  /// collapsed summary can report how long the model actually thought.
  void _finishReasoningSegment() {
    final started = _reasoningStartedAt;
    if (started == null) {
      return;
    }
    _reasoningStartedAt = null;
    final id = _activeAssistantId;
    if (id == null) {
      return;
    }
    final elapsed = DateTime.now().difference(started).inMilliseconds;
    _updateAssistant(id, (message) {
      final index =
          message.parts.lastIndexWhere((part) => part is ReasoningPart);
      if (index == -1) {
        return message;
      }
      final part = message.parts[index] as ReasoningPart;
      if (part.durationMs != null) {
        return message;
      }
      final parts = [...message.parts];
      parts[index] = ReasoningPart(
        text: part.text,
        durationMs: elapsed < 0 ? 0 : elapsed,
      );
      return message.copyWith(parts: parts);
    });
  }

  void _updateAssistant(
    String id,
    ChatMessage Function(ChatMessage message) update,
  ) {
    final index = state.messages.indexWhere((message) => message.id == id);
    if (index == -1) {
      return;
    }
    final messages = [...state.messages];
    messages[index] = update(messages[index]);
    state = state.copyWith(messages: messages);
  }

  void _finishAssistant({required bool stopped}) {
    final id = _activeAssistantId;
    if (id == null) {
      return;
    }
    _updateAssistant(
      id,
      (message) => message.copyWith(
        streaming: false,
        stopped: stopped,
        clearError: true,
      ),
    );
    state = state.copyWith(stopped: stopped);
  }

  void _failAssistant(String message) {
    final id = _activeAssistantId;
    if (id == null) {
      return;
    }
    _updateAssistant(
      id,
      (chatMessage) => chatMessage
          .copyWith(streaming: false)
          .copyWith(parts: [...chatMessage.parts, ErrorPart(message)]),
    );
  }

  void _ensureSession(String? firstUserText) {
    final sessionId = state.session?.id ?? state.conversationId;
    if (sessionId == null || sessionId.isEmpty) {
      return;
    }
    final titleSource = firstUserText?.trim();
    final title = titleSource == null || titleSource.isEmpty
        ? '新对话'
        : (titleSource.length > 24
            ? '${titleSource.substring(0, 24)}…'
            : titleSource);
    final existingTitle = state.session?.title;
    final shouldReplaceTitle = existingTitle == null ||
        existingTitle.isEmpty ||
        existingTitle == '新对话' ||
        existingTitle == '未命名对话';
    final session = (state.session ??
            ChatSession(id: sessionId, title: title, updatedAt: DateTime.now()))
        .copyWith(
      title: shouldReplaceTitle ? title : existingTitle,
      updatedAt: DateTime.now(),
    );
    state = state.copyWith(session: session);
    _ref.read(sessionsControllerProvider.notifier).upsertSession(session);
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  void dismissInterrupted() {
    state = state.copyWith(interrupted: false, resumable: false);
  }

  Future<void> stop() async {
    final sessionId = state.session?.id;
    final client = await _client();
    _cancelRecovery();
    _clearRecoveryHint();
    _flushStreamBuffer();
    _finishReasoningSegment();
    final id = _activeAssistantId;
    if (id != null) {
      _updateAssistant(
        id,
        (message) => message.copyWith(streaming: false, stopped: true),
      );
    }
    // Mark the turn as stopped before cancelling so the stream teardown never
    // mistakes a user stop for an interruption to recover.
    state = state.copyWith(
      sending: false,
      stopped: true,
      resumable: false,
      clearError: true,
    );
    _cancelToken?.cancel();
    _cancelToken = null;
    await _clearPending();
    if (sessionId != null &&
        !sessionId.startsWith('local-') &&
        client != null) {
      try {
        await client.stopGeneration(sessionId);
      } catch (_) {
        // The SSE listener is already cancelled; a failed stop is non-fatal.
      }
    }
  }

  /// Reattaches to a live run. Returns whether the attempt could start so an
  /// automatic recovery can fall back to server history when it cannot.
  Future<bool> resumeRun() async {
    final runId = state.runId;
    if (runId == null || state.sending) {
      return false;
    }
    final client = await _client();
    if (client == null) {
      return false;
    }
    _cancelRecovery();
    _turnProfileId ??= profile?.id;
    final assistant = state.lastAssistant;
    final assistantId = assistant?.id ??
        'local-assistant-${DateTime.now().microsecondsSinceEpoch}';
    if (assistant == null) {
      state = state.copyWith(
        messages: [
          ...state.messages,
          ChatMessage(
            id: assistantId,
            role: ChatRole.assistant,
            parts: const [TextPart('')],
            createdAt: DateTime.now(),
            streaming: true,
          ),
        ],
      );
    } else {
      _updateAssistant(
        assistant.id,
        (message) => message.copyWith(streaming: true, clearError: true),
      );
    }
    _activeAssistantId = assistantId;
    _pendingUserText = _pendingRun()?.userText ?? _pendingUserText;
    state = state.copyWith(
      sending: true,
      resumable: false,
      interrupted: false,
      clearError: true,
    );
    await _persistPending(force: true);
    await _consume(
      client.resumeRun(runId, cancelToken: _cancelToken = CancelToken()),
      assistantId: assistantId,
      isResume: true,
      profileId: _turnProfileId,
    );
    return true;
  }

  Future<void> regenerate(
    ChatMessage message, {
    String? selectedProvider,
    String? selectedModel,
  }) async {
    final client = await _client();
    final session = state.session;
    if (client == null || session == null) {
      state = state.copyWith(error: '请先打开一个已保存的会话。');
      return;
    }
    if (message.id.startsWith('local-')) {
      state = state.copyWith(error: '该消息尚未同步到服务器，无法重新生成。');
      return;
    }

    _activeAssistantId = message.id;
    _turnProfileId = profile?.id;
    _cancelRecovery();
    _clearRecoveryHint();
    await _clearPending();
    _toolStartedAt.clear();
    _reasoningStartedAt = null;
    final index = state.messages.indexWhere((item) => item.id == message.id);
    if (index != -1) {
      for (var cursor = index - 1; cursor >= 0; cursor--) {
        final candidate = state.messages[cursor];
        if (candidate.isUser) {
          _pendingUserText = candidate.text;
          break;
        }
      }
      final messages = [...state.messages];
      messages[index] = message.copyWith(
        parts: const [TextPart('')],
        streaming: true,
        stopped: false,
        clearError: true,
      );
      state = state.copyWith(
        messages: messages,
        sending: true,
        stopped: false,
        clearError: true,
        resumable: false,
        clearRunId: true,
        serverRunning: false,
      );
    }
    await _persistPending(force: true);

    final settings = _ref.read(settingsControllerProvider);
    final current = state.selection;
    final hasOverride = selectedProvider != null || selectedModel != null;
    await _consume(
      client.regenerateMessage(
        sessionId: session.id,
        messageId: message.id,
        selectedProvider: hasOverride ? selectedProvider : current.providerId,
        selectedModel: hasOverride ? selectedModel : current.modelId,
        enableStreaming: settings.streamingEnabled,
        enableReasoning: settings.activityDisplay != ActivityDisplay.hidden,
        cancelToken: _cancelToken = CancelToken(),
      ),
      assistantId: message.id,
      profileId: _turnProfileId,
    );
  }

  Future<bool> editUserMessage(ChatMessage message, String newText) async {
    final session = state.session;
    final index = state.messages.indexWhere((item) => item.id == message.id);
    if (index == -1) {
      return false;
    }
    final messages = [...state.messages];
    final parts = <MessagePart>[
      TextPart(newText),
      ...message.parts.whereType<ImagePart>(),
    ];
    messages[index] = message.copyWith(parts: parts);
    state = state.copyWith(messages: messages, clearError: true);

    if (session == null || message.id.startsWith('local-')) {
      return true;
    }
    final client = await _client();
    if (client == null) {
      return false;
    }
    try {
      await client.editMessage(
        sessionId: session.id,
        messageId: message.id,
        content: newText,
      );
      return true;
    } on ApiException catch (error) {
      state = state.copyWith(error: error.message);
      return false;
    }
  }

  /// Applies [selection] to local state and, when a persona is set, to the
  /// server. Pending means the persona is kept locally until first send.
  Future<ApplySelectionResult> applySelection(ChatSelection selection) async {
    final previous = state.selection;
    final epoch = _sessionEpoch;
    final conversationId = state.session?.id ?? state.conversationId;
    state = state.copyWith(selection: selection, clearError: true);
    final currentProfile = profile;
    if (currentProfile == null) {
      if (selection.personaId == null) {
        return const ApplySelectionResult.success();
      }
      _personaBindPending = false;
      state = state.copyWith(
        selection: _selectionKeepingPersona(selection, previous),
      );
      return const ApplySelectionResult.failure('尚未配置可用的实例。');
    }
    await _ref.read(profilesControllerProvider.notifier).updateProfile(
          currentProfile.copyWith(
            configId: selection.configId,
            configName: selection.configName,
            displayModel: selection.modelName,
            selectedProviderId: selection.providerId,
            selectedModelId: selection.modelId,
            clearSelectedModel:
                selection.modelId == null && selection.modelName == null,
          ),
        );

    final personaId = selection.personaId;
    if (personaId == null) {
      _personaBindPending = false;
      _boundPersonaConversationId = null;
      return const ApplySelectionResult.success();
    }

    final personaChanged = personaId != previous.personaId;
    final hasConversation =
        conversationId != null && conversationId.isNotEmpty;

    // Model/config-only updates must succeed on a brand-new chat (no session
    // yet). Persona rebind is only required when the persona itself changed,
    // a prior bind is still pending against a real conversation, or the same
    // persona id was carried onto a different conversation via openSession.
    if (!personaChanged) {
      if (!hasConversation) {
        return const ApplySelectionResult.success();
      }
      if (!_personaBindPending &&
          conversationId == _boundPersonaConversationId) {
        return const ApplySelectionResult.success();
      }
    }

    if (!hasConversation) {
      // Explicit local pending bind; flushed in [send] after createSession.
      _personaBindPending = true;
      return const ApplySelectionResult.pending(
        '人格已本地选中，将在发送首条消息后生效。',
      );
    }

    final client = await _client();
    if (client == null) {
      if (_isStaleSelection(epoch, conversationId)) {
        return const ApplySelectionResult.success();
      }
      _personaBindPending = false;
      state = state.copyWith(
        selection: _selectionKeepingPersona(selection, previous),
      );
      return const ApplySelectionResult.failure('尚未配置可用的实例。');
    }
    try {
      await client.applyPersona(
        personaId: personaId,
        conversationId: conversationId,
      );
      if (_isStaleSelection(epoch, conversationId)) {
        return const ApplySelectionResult.success();
      }
      _personaBindPending = false;
      _boundPersonaConversationId = conversationId;
      return const ApplySelectionResult.success();
    } on ApiException catch (error) {
      if (error.message.contains('尚未建立')) {
        // Session exists locally but the conversation row is not created until
        // the first message lands. Keep the persona and flush after send.
        if (_isStaleSelection(epoch, conversationId)) {
          return const ApplySelectionResult.pending(
            '人格已本地选中，将在发送首条消息后生效。',
          );
        }
        _personaBindPending = true;
        return const ApplySelectionResult.pending(
          '人格已本地选中，将在发送首条消息后生效。',
        );
      }
      final message = '人格应用失败：${error.message}';
      if (_isStaleSelection(epoch, conversationId)) {
        return ApplySelectionResult.failure(message);
      }
      _personaBindPending = false;
      state = state.copyWith(
        selection: _selectionKeepingPersona(selection, previous),
        error: message,
      );
      return ApplySelectionResult.failure(message);
    }
  }

  bool _isStaleSelection(int epoch, String conversationId) {
    if (!mounted || _sessionEpoch != epoch) {
      return true;
    }
    final currentId = state.session?.id ?? state.conversationId;
    return currentId != conversationId;
  }

  ChatSelection _selectionKeepingPersona(
    ChatSelection next,
    ChatSelection previous,
  ) =>
      ChatSelection(
        configId: next.configId,
        configName: next.configName,
        personaId: previous.personaId,
        personaName: previous.personaName,
        providerId: next.providerId,
        providerName: next.providerName,
        modelId: next.modelId,
        modelName: next.modelName,
      );

  Future<void> _flushPendingPersonaIfNeeded() async {
    final bindId = state.session?.id ?? state.conversationId;
    if (bindId == null || bindId.isEmpty) {
      return;
    }
    await _flushPendingPersonaForSession(bindId);
  }

  Future<void> _flushPendingPersonaForSession(
    String? conversationId, {
    bool surfaceError = true,
  }) async {
    if (conversationId == null || conversationId.isEmpty) {
      return;
    }
    if (!_personaBindPending) {
      return;
    }
    final client = await _client();
    if (client == null) {
      return;
    }
    await _flushPendingPersona(
      client,
      conversationId,
      surfaceError: surfaceError,
    );
  }

  Future<bool> _flushPendingPersona(
    AstrBotApiClient client,
    String conversationId, {
    bool surfaceError = true,
  }) async {
    if (!_personaBindPending) {
      return true;
    }
    final personaId = state.selection.personaId;
    if (personaId == null || personaId.isEmpty) {
      _personaBindPending = false;
      return true;
    }
    try {
      await client.applyPersona(
        personaId: personaId,
        conversationId: conversationId,
      );
      _personaBindPending = false;
      _boundPersonaConversationId = conversationId;
      return true;
    } on ApiException catch (error) {
      if (error.message.contains('尚未建立')) {
        // Conversation row still missing; do not block send. Retry after stream
        // done once the server has created the conversation.
        return true;
      }
      if (surfaceError) {
        state = state.copyWith(error: '人格应用失败：${error.message}');
      }
      return false;
    }
  }

  @override
  void dispose() {
    _snapshotTimer?.cancel();
    _recoveryTimer?.cancel();
    _recoveryHintTimer?.cancel();
    _resumeWatchdog?.cancel();
    _streamFlushTimer?.cancel();
    _streamFlushTimer = null;
    if (state.sending) {
      // Flush the partial answer before the process goes away. The write is
      // started synchronously; the server history remains the fallback.
      unawaited(_persistPending(force: true));
    }
    _disposed = true;
    _cancelToken?.cancel();
    super.dispose();
  }
}

final chatControllerProvider =
    StateNotifierProvider<ChatController, ChatState>((ref) {
  return ChatController(ref, ref.watch(bootstrapProvider));
});
