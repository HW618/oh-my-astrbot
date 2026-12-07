import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:oh_my_astrbot/core/network/chat_stream_event.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/features/sessions/application/sessions_controller.dart';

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
    bool? stopped,
    bool? resumable,
    bool? interrupted,
  }) =>
      ChatState(
        messages: messages ?? this.messages,
        session: clearSession ? null : (session ?? this.session),
        loading: loading ?? this.loading,
        sending: sending ?? this.sending,
        error: clearError ? null : (error ?? this.error),
        selection: selection ?? this.selection,
        runId: clearRunId ? null : (runId ?? this.runId),
        conversationId: conversationId ?? this.conversationId,
        stopped: stopped ?? this.stopped,
        resumable: resumable ?? this.resumable,
        interrupted: interrupted ?? this.interrupted,
      );
}

class ChatController extends StateNotifier<ChatState> {
  ChatController(this._ref, this._bootstrap)
      : super(
          ChatState(selection: _selectionFromProfile(_activeProfile(_ref))),
        );

  final Ref _ref;
  final AppBootstrap _bootstrap;

  CancelToken? _cancelToken;
  String? _activeAssistantId;
  final Map<String, DateTime> _toolStartedAt = {};
  bool _disposed = false;

  static ServerProfile? _activeProfile(Ref ref) =>
      ref.read(profilesControllerProvider).active;

  static ChatSelection _selectionFromProfile(ServerProfile? profile) {
    if (profile == null) {
      return const ChatSelection();
    }
    return ChatSelection(
      configId: profile.configId,
      configName: profile.configName,
      modelName: profile.displayModel,
    );
  }

  ServerProfile? get profile => _ref.read(profilesControllerProvider).active;

  Future<AstrBotApiClient?> _client() => _ref.read(apiClientProvider.future);

  String get _sessionKey => state.session?.id ?? 'new';

  String loadDraft() {
    final currentProfile = profile;
    if (currentProfile == null) {
      return '';
    }
    return _bootstrap.drafts.read(currentProfile.id, _sessionKey);
  }

  Future<void> saveDraft(String text) async {
    final currentProfile = profile;
    if (currentProfile == null) {
      return;
    }
    if (!_ref.read(settingsControllerProvider).saveDrafts) {
      return;
    }
    await _bootstrap.drafts.write(currentProfile.id, _sessionKey, text);
  }

  Future<void> clearDraft() async {
    final currentProfile = profile;
    if (currentProfile == null) {
      return;
    }
    await _bootstrap.drafts.clear(currentProfile.id, _sessionKey);
  }

  void syncSelectionFromProfile() {
    final currentProfile = profile;
    if (currentProfile == null) {
      return;
    }
    state = state.copyWith(
      selection: state.selection.copyWith(
        configId: currentProfile.configId,
        configName: currentProfile.configName,
        modelName: currentProfile.displayModel,
      ),
    );
  }

  void newChat() {
    _cancelToken?.cancel();
    _activeAssistantId = null;
    state = ChatState(selection: _selectionFromProfile(profile));
  }

  Future<void> openSession(ChatSession session) async {
    if (state.session?.id == session.id && state.messages.isNotEmpty) {
      return;
    }
    _cancelToken?.cancel();
    _activeAssistantId = null;
    state = state.copyWith(
      session: session,
      messages: const [],
      loading: true,
      sending: false,
      clearError: true,
      clearRunId: true,
      stopped: false,
      resumable: false,
      interrupted: false,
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
    await openSession(session.copyWith(updatedAt: DateTime.now()));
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
      state = state.copyWith(session: session, clearError: true);
      _ref.read(sessionsControllerProvider.notifier).upsertSession(session);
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
    state = state.copyWith(
      messages: [...state.messages, userMessage, assistantMessage],
      sending: true,
      clearError: true,
      stopped: false,
      resumable: false,
      interrupted: false,
      clearRunId: true,
    );

    final selection = state.selection;
    final stream = client.streamChat(
      message: text,
      sessionId: session.id,
      configId: selection.configId ?? currentProfile.configId,
      configName: selection.configName ?? currentProfile.configName,
      attachments: attachments,
      enableReasoning: _ref.read(settingsControllerProvider).showReasoning,
      enableStreaming: _ref.read(settingsControllerProvider).streamingEnabled,
      cancelToken: _cancelToken = CancelToken(),
    );

    await _consume(stream, assistantId: assistantId, firstUserText: text);
  }

  Future<void> _consume(
    Stream<ChatStreamEvent> stream, {
    required String assistantId,
    String? firstUserText,
  }) async {
    _activeAssistantId = assistantId;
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
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      if (error.message.contains('已停止生成')) {
        _finishAssistant(stopped: true);
      } else {
        _failAssistant(error.message);
        state = state.copyWith(
          error: error.message,
          resumable: state.runId != null,
          interrupted: error.isNetworkError,
        );
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      if (error is DioException && error.type == DioExceptionType.cancel) {
        _finishAssistant(stopped: true);
      } else {
        _failAssistant(error.toString());
        state = state.copyWith(
          error: '生成中断：$error',
          resumable: state.runId != null,
          interrupted: true,
        );
      }
    } finally {
      if (mounted) {
        _finishAssistant(stopped: state.stopped && !done);
        state = state.copyWith(
          sending: false,
          interrupted: !done && !state.stopped,
        );
      }
    }
    _ensureSession(firstUserText);
  }

  void _handleEvent(ChatStreamEvent event) {
    if (event.runId != null && event.runId!.isNotEmpty) {
      state = state.copyWith(runId: event.runId);
    }
    if (event.conversationId != null && event.conversationId!.isNotEmpty) {
      state = state.copyWith(conversationId: event.conversationId);
    }
    if (event.sessionId != null && event.sessionId!.isNotEmpty) {
      final existing = state.session;
      if (existing == null) {
        state = state.copyWith(
          session: ChatSession(
            id: event.sessionId!,
            title: '新对话',
            updatedAt: DateTime.now(),
          ),
        );
      } else if (existing.id != event.sessionId) {
        state = state.copyWith(
          session: existing.copyWith(id: event.sessionId!),
        );
      }
    }
    if (event.messageId != null &&
        event.messageId!.isNotEmpty &&
        _activeAssistantId != null &&
        _activeAssistantId!.startsWith('local-')) {
      final oldId = _activeAssistantId!;
      _activeAssistantId = event.messageId;
      _updateAssistant(
        oldId,
        (message) => message.copyWith(id: event.messageId),
      );
    }
    if (event.savedMessageId != null &&
        event.savedMessageId!.isNotEmpty &&
        _activeAssistantId != null &&
        _activeAssistantId != event.savedMessageId) {
      final oldId = _activeAssistantId!;
      _activeAssistantId = event.savedMessageId;
      _updateAssistant(
        oldId,
        (message) => message.copyWith(id: event.savedMessageId),
      );
    }

    switch (event.type) {
      case ChatStreamEventType.text:
        if (event.text != null) {
          _appendText(event.text!, isDelta: event.isDelta);
        }
      case ChatStreamEventType.reasoning:
        if (event.reasoning != null) {
          _appendReasoning(
            event.reasoning!,
            isDelta: event.reasoningIsDelta,
          );
        }
      case ChatStreamEventType.toolCall:
      case ChatStreamEventType.toolResult:
        if (event.toolCall != null) {
          _upsertTool(event.toolCall!);
        }
      case ChatStreamEventType.error:
        _failAssistant(event.error ?? '生成失败');
        state = state.copyWith(error: event.error ?? '生成失败');
      case ChatStreamEventType.done:
        break;
      case ChatStreamEventType.meta:
      case ChatStreamEventType.artifact:
      case ChatStreamEventType.unknown:
        break;
    }
  }

  void _appendText(String text, {required bool isDelta}) {
    final id = _activeAssistantId;
    if (id == null) {
      return;
    }
    _updateAssistant(id, (message) {
      final existing = message.text;
      if (isDelta && !_looksLikeFullText(text, existing)) {
        return message.withText(text, append: true);
      }
      return message.withText(text);
    });
  }

  void _appendReasoning(String text, {required bool isDelta}) {
    final id = _activeAssistantId;
    if (id == null) {
      return;
    }
    _updateAssistant(id, (message) {
      final existing = message.reasoningText;
      final shouldAppend = isDelta && !_looksLikeFullText(text, existing);
      return message.withReasoning(text, append: shouldAppend);
    });
  }

  bool _looksLikeFullText(String incoming, String existing) {
    if (existing.isEmpty) {
      return true;
    }
    if (incoming.length >= existing.length && incoming.startsWith(existing)) {
      return true;
    }
    return false;
  }

  void _upsertTool(ToolCallInfo call) {
    final id = _activeAssistantId;
    if (id == null) {
      return;
    }
    final started = _toolStartedAt.putIfAbsent(call.id, () => DateTime.now());
    final elapsed = DateTime.now().difference(started).inMilliseconds;
    final enriched = call.copyWith(
      durationMs: call.durationMs ??
          (call.status == ToolCallStatus.running ? null : elapsed),
    );
    _updateAssistant(id, (message) => message.upsertToolCall(enriched));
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
    _cancelToken?.cancel();
    _cancelToken = null;
    final id = _activeAssistantId;
    if (id != null) {
      _updateAssistant(
        id,
        (message) => message.copyWith(streaming: false, stopped: true),
      );
    }
    state = state.copyWith(
      sending: false,
      stopped: true,
      resumable: false,
      clearError: true,
    );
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

  Future<void> resumeRun() async {
    final runId = state.runId;
    if (runId == null || state.sending) {
      return;
    }
    final client = await _client();
    if (client == null) {
      return;
    }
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
    state = state.copyWith(
      sending: true,
      resumable: false,
      interrupted: false,
      clearError: true,
    );
    await _consume(
      client.resumeRun(runId, cancelToken: _cancelToken = CancelToken()),
      assistantId: assistantId,
    );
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
    _toolStartedAt.clear();
    final index = state.messages.indexWhere((item) => item.id == message.id);
    if (index != -1) {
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
      );
    }

    await _consume(
      client.regenerateMessage(
        sessionId: session.id,
        messageId: message.id,
        selectedProvider: selectedProvider,
        selectedModel: selectedModel,
        enableStreaming: _ref.read(settingsControllerProvider).streamingEnabled,
        cancelToken: _cancelToken = CancelToken(),
      ),
      assistantId: message.id,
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

  Future<void> applySelection(ChatSelection selection) async {
    state = state.copyWith(selection: selection, clearError: true);
    final currentProfile = profile;
    if (currentProfile == null) {
      return;
    }
    await _ref.read(profilesControllerProvider.notifier).updateProfile(
          currentProfile.copyWith(
            configId: selection.configId,
            configName: selection.configName,
            displayModel: selection.modelName,
          ),
        );

    if (selection.personaId != null) {
      final client = await _client();
      if (client == null) {
        return;
      }
      try {
        await client.applyPersona(
          personaId: selection.personaId!,
          conversationId: state.conversationId ?? state.session?.id,
        );
      } on ApiException catch (error) {
        state = state.copyWith(error: '人格已选中，但应用失败：${error.message}');
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelToken?.cancel();
    super.dispose();
  }
}

final chatControllerProvider =
    StateNotifierProvider<ChatController, ChatState>((ref) {
  return ChatController(ref, ref.watch(bootstrapProvider));
});
