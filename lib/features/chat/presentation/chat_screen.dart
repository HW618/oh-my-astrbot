import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:oh_my_astrbot/app/navigation.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/composer.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/command_palette.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/empty_chat_view.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/message_view.dart';
import 'package:oh_my_astrbot/features/persona_model/presentation/chat_config_sheet.dart';
import 'package:oh_my_astrbot/features/sessions/application/sessions_controller.dart';
import 'package:oh_my_astrbot/features/sessions/presentation/sessions_drawer.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/voice_input_sheet.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen>
    with WidgetsBindingObserver, RouteAware {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _composerController = TextEditingController();
  final FocusNode _composerFocus = FocusNode();
  final ImagePicker _imagePicker = ImagePicker();
  final List<ComposerAttachment> _attachments = [];

  Timer? _draftTimer;
  Timer? _keyboardSettleTimer;
  Timer? _focusRetryTimer;
  PageRoute<dynamic>? _observedRoute;
  String? _lastSessionKey;
  String? _lastShownError;
  final ValueNotifier<String?> _paletteQuery = ValueNotifier<String?>(null);
  final ValueNotifier<bool> _showScrollToBottom = ValueNotifier<bool>(false);
  double _lastBottomInset = 0;
  bool _bootstrapped = false;
  bool _scrollScheduled = false;
  bool _pendingScrollForce = false;
  bool _pendingScrollAnimate = true;
  int _imeRetryCount = 0;

  static final RegExp _whitespacePattern = RegExp(r'\s');

  /// Android silently drops IME show requests until the window owns focus,
  /// which on a cold start happens well after the first frame. Retry quickly at
  /// first so the keyboard opens as soon as the window is ready, then back off
  /// for devices that are still starting the IME. The train stops as soon as
  /// the keyboard appears or the user moves on, so a dismissed keyboard is not
  /// fought over.
  static const Duration _imeFastRetryDelay = Duration(milliseconds: 50);
  static const Duration _imeSlowRetryDelay = Duration(milliseconds: 400);
  static const int _imeFastRetryAttempts = 10;
  static const int _imeRetryAttempts = 25;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollController.addListener(_onScroll);
    _composerFocus.addListener(_onComposerFocusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
    // Ask for focus during the first frame so the IME opens on entry instead
    // of waiting for another rebuild.
    _focusComposer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _observedRoute) {
      if (_observedRoute != null) {
        routeObserver.unsubscribe(this);
      }
      _observedRoute = route;
      routeObserver.subscribe(this, route);
    }
  }

  @override
  void didPopNext() {
    // Returning from Settings / Ops / Artifact: the user is back in the
    // conversation, so let them type immediately. Flutter restores focus when
    // the composer had it; this also covers the case where the keyboard was
    // dismissed before leaving.
    _focusComposer();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_observedRoute != null) {
      routeObserver.unsubscribe(this);
      _observedRoute = null;
    }
    _draftTimer?.cancel();
    _keyboardSettleTimer?.cancel();
    _focusRetryTimer?.cancel();
    _composerFocus.removeListener(_onComposerFocusChanged);
    _scrollController.dispose();
    _composerController.dispose();
    _composerFocus.dispose();
    _paletteQuery.dispose();
    _showScrollToBottom.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    final inset = WidgetsBinding.instance.platformDispatcher.views.isEmpty
        ? 0.0
        : WidgetsBinding
            .instance.platformDispatcher.views.first.viewInsets.bottom;
    final previous = _lastBottomInset;
    _lastBottomInset = inset;
    if (inset == 0 && previous > 0) {
      // The keyboard closed after being open: the user dismissed it on purpose,
      // so the retry train must not reopen it.
      _focusRetryTimer?.cancel();
      _focusRetryTimer = null;
    }
    if (inset > previous) {
      // The keyboard just covered the bottom of the list: keep the latest reply
      // in view. Wait for the inset animation to settle instead of jumping the
      // list on every intermediate frame.
      _keepLatestVisible(settle: true, immediate: false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final chatNotifier = ref.read(chatControllerProvider.notifier);
    if (state == AppLifecycleState.inactive) {
      // A transient overlay (app switcher, permission dialog) only needs the
      // partial answer flushed; it is not a background suspension.
      unawaited(chatNotifier.persistStreamSnapshot());
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      // Flush the partial answer while the process can still write.
      unawaited(chatNotifier.handleAppPaused());
      return;
    }
    if (state == AppLifecycleState.resumed) {
      // A suspended socket may have died; reconcile with the server so the
      // complete answer is never left only on the server.
      unawaited(chatNotifier.handleAppResumed());
      unawaited(
        ref.read(sessionsControllerProvider.notifier).refresh(silent: true),
      );
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) {
      return;
    }
    final position = _scrollController.position;
    final shouldShow = position.maxScrollExtent - position.pixels > 180;
    if (shouldShow != _showScrollToBottom.value) {
      _showScrollToBottom.value = shouldShow;
    }
  }

  bool get _nearBottom {
    if (!_scrollController.hasClients) {
      return true;
    }
    final position = _scrollController.position;
    return position.maxScrollExtent - position.pixels < 140;
  }

  void _scheduleScroll({bool force = false, bool animate = true}) {
    if (force) {
      _pendingScrollForce = true;
    }
    if (!animate) {
      _pendingScrollAnimate = false;
    }
    if (_scrollScheduled) {
      return;
    }
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      final useForce = _pendingScrollForce;
      final useAnimate = _pendingScrollAnimate;
      _pendingScrollForce = false;
      _pendingScrollAnimate = true;
      if (!mounted || !_scrollController.hasClients) {
        return;
      }
      if (!useForce && (_showScrollToBottom.value || !_nearBottom)) {
        return;
      }
      final max = _scrollController.position.maxScrollExtent;
      if ((max - _scrollController.position.pixels).abs() < 4) {
        return;
      }
      if (useForce && useAnimate) {
        _scrollController.animateTo(
          max,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scrollController.jumpTo(max);
      }
    });
  }

  /// Keeps the newest message visible while the keyboard, the composer or the
  /// `/` palette changes the viewport height.
  ///
  /// Only follows when the reader is already at the bottom; deliberately
  /// scrolling up to read history is never overridden.
  void _keepLatestVisible({bool settle = false, bool immediate = true}) {
    if (_showScrollToBottom.value) {
      return;
    }
    if (immediate) {
      _scheduleScroll(force: false, animate: false);
    }
    if (!settle) {
      return;
    }
    // Keyboard and drawer animations settle over a few frames. Restarting the
    // timer collapses all intermediate metrics events into one final jump.
    _keyboardSettleTimer?.cancel();
    _keyboardSettleTimer = Timer(const Duration(milliseconds: 260), () {
      if (!mounted || !_scrollController.hasClients || _showScrollToBottom.value) {
        return;
      }
      final position = _scrollController.position;
      if ((position.maxScrollExtent - position.pixels).abs() < 4) {
        return;
      }
      _scrollController.jumpTo(position.maxScrollExtent);
    });
  }

  void _onComposerFocusChanged() {
    if (_composerFocus.hasFocus) {
      _keepLatestVisible(settle: true, immediate: false);
    }
  }

  /// Focuses the composer so the IME opens without requiring an extra tap.
  ///
  /// [retry] gives Android a few more chances: until the window is served by
  /// the IME, Android silently ignores `showSoftInput` requests issued right
  /// after a cold start.
  void _focusComposer({bool retry = true}) {
    if (!mounted) {
      return;
    }
    if (ref.read(profilesControllerProvider).active == null) {
      return;
    }
    final client = ref.read(apiClientProvider);
    if (client.hasValue && client.value == null) {
      // The login-required screen has no composer.
      return;
    }

    _focusRetryTimer?.cancel();
    _imeRetryCount = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      // When returning from another page Flutter has already restored focus,
      // so an immediate show request is needed; otherwise requestFocus() makes
      // the framework issue it.
      _requestComposerFocus(forceShow: true);
      if (!retry) {
        return;
      }
      _retryComposerFocus(_imeRetryAttempts);
    });
  }

  /// Requests focus or, when the field already has it, asks for the IME again.
  ///
  /// Retries pass [requestFocus] as false: once the user moved the caret
  /// elsewhere, the retry train must not steal focus back.
  void _requestComposerFocus({
    bool forceShow = false,
    bool requestFocus = true,
  }) {
    if (!mounted || !_chatRouteIsCurrent) {
      return;
    }
    if (ref.read(chatControllerProvider).sending) {
      return;
    }
    if (!_composerFocus.hasFocus) {
      if (!requestFocus) {
        return;
      }
      _composerFocus.requestFocus();
    } else if (forceShow) {
      // The field kept focus but the IME is closed, so re-issue the show
      // request instead of waiting for another focus change.
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    }
  }

  /// Re-issues the IME show until it is visible or [remaining] runs out.
  void _retryComposerFocus(int remaining) {
    if (!mounted || remaining <= 0) {
      _focusRetryTimer = null;
      return;
    }
    final delay = _imeRetryCount < _imeFastRetryAttempts
        ? _imeFastRetryDelay
        : _imeSlowRetryDelay;
    _focusRetryTimer = Timer(delay, () {
      if (!mounted || !_chatRouteIsCurrent || _imeVisible) {
        _focusRetryTimer = null;
        return;
      }
      if (!_composerFocus.hasFocus) {
        // The user moved on; asking again would steal the caret back.
        _focusRetryTimer = null;
        return;
      }
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
        _focusRetryTimer = null;
        return;
      }
      _imeRetryCount++;
      _requestComposerFocus(forceShow: true, requestFocus: false);
      _retryComposerFocus(remaining - 1);
    });
  }

  bool get _imeVisible {
    if (!mounted) {
      return false;
    }
    return MediaQuery.viewInsetsOf(context).bottom > 0;
  }

  /// Whether the chat is the topmost route, so another page (Settings, Ops,
  /// Artifact…) is not covering it.
  bool get _chatRouteIsCurrent {
    if (!mounted) {
      return false;
    }
    final route = ModalRoute.of(context);
    return route == null || route.isCurrent;
  }

  /// Text after a leading `/`, or null when the composer is not in command mode.
  ///
  /// Arguments (anything after whitespace) close the palette, matching the web
  /// chat where the menu only covers the command token itself.
  String? _commandQueryFor(String text) {
    if (!text.startsWith('/')) {
      return null;
    }
    final fragment = text.substring(1);
    if (fragment.contains(_whitespacePattern)) {
      return null;
    }
    return fragment;
  }

  void _updatePaletteQuery(String text) {
    final query = _commandQueryFor(text);
    if (query == _paletteQuery.value) {
      return;
    }
    // The composer notifies from a controller listener that can fire during
    // build, so apply the change after the current frame without rebuilding
    // the entire ChatScreen or MessageListView.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || query == _paletteQuery.value) {
        return;
      }
      _paletteQuery.value = query;
      if (query != null) {
        _keepLatestVisible();
      }
    });
  }

  void _applyCommand(ChatCommand command) {
    _haptic();
    final text = '/${command.name} ';
    _composerController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _composerFocus.requestFocus();
  }

  Future<void> _bootstrap() async {
    if (_bootstrapped || !mounted) {
      return;
    }
    _bootstrapped = true;
    final sessionsNotifier = ref.read(sessionsControllerProvider.notifier);
    unawaited(sessionsNotifier.refresh(silent: true));

    String? sessionId;
    try {
      sessionId = GoRouterState.of(context).pathParameters['sessionId'];
    } catch (_) {
      sessionId = null;
    }
    final chatNotifier = ref.read(chatControllerProvider.notifier);
    final pendingSessionId = chatNotifier.pendingSessionId;
    if (sessionId != null && sessionId.isNotEmpty) {
      final sessions = ref.read(sessionsControllerProvider).sessions;
      ChatSession? match;
      for (final session in sessions) {
        if (session.id == sessionId) {
          match = session;
          break;
        }
      }
      final session = match ??
          ChatSession(
            id: sessionId,
            title: '对话',
            updatedAt: DateTime.now(),
          );
      // If this conversation was interrupted by a process death, wait for the
      // server to finish and show the saved turn instead of a partial reply.
      final restored = pendingSessionId == sessionId
          ? await chatNotifier.restorePendingRun()
          : false;
      if (!restored) {
        await chatNotifier.openSession(session);
      }
    } else if (pendingSessionId != null) {
      // Reopen the conversation with the unfinished generation, even when the
      // app was killed while it was streaming.
      await chatNotifier.restorePendingRun();
    }
    _loadDraftIfNeeded();
    _scheduleScroll(force: true, animate: false);
  }

  void _loadDraftIfNeeded({bool force = false}) {
    final key = ref.read(chatControllerProvider).session?.id ?? 'new';
    if (!force && key == _lastSessionKey) {
      return;
    }
    _lastSessionKey = key;
    final draft = ref.read(chatControllerProvider.notifier).loadDraft();
    _composerController.value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    );
    if (_attachments.isNotEmpty) {
      setState(_attachments.clear);
    }
  }

  void _onComposerChanged(String text) {
    _updatePaletteQuery(text);
    _keepLatestVisible();
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 450), () {
      ref.read(chatControllerProvider.notifier).saveDraft(text);
    });
  }

  void _haptic() {
    if (ref.read(settingsControllerProvider).haptics) {
      HapticFeedback.selectionClick();
    }
  }

  Future<void> _sendMessage() async {
    if (_attachments.any((item) => item.uploading)) {
      showAppSnack(context, '附件仍在上传，请稍候', error: true);
      return;
    }
    final refs = _attachments
        .where((item) => item.ref != null)
        .map((item) => item.ref!)
        .toList();
    final text = _composerController.text;
    if (text.trim().isEmpty && refs.isEmpty) {
      return;
    }
    _haptic();
    await ref.read(chatControllerProvider.notifier).send(
          text,
          attachments: refs,
        );
    _scheduleScroll(force: true);
  }

  Future<void> _stop() async {
    _haptic();
    await ref.read(chatControllerProvider.notifier).stop();
  }

  Future<void> _pickImages() async {
    try {
      final files = await _imagePicker.pickMultiImage(imageQuality: 90);
      if (files.isEmpty) {
        return;
      }
      await _uploadFiles([
        for (final file in files)
          _PickedFile(
            path: file.path,
            name: file.name,
            mimeType: _mimeFromName(file.name, fallback: 'image/jpeg'),
          ),
      ]);
    } catch (error) {
      if (mounted) {
        showAppSnack(context, '无法打开相册：$error', error: true);
      }
    }
  }

  Future<void> _pickCamera() async {
    try {
      final file = await _imagePicker.pickImage(
        source: ImageSource.camera,
        imageQuality: 90,
      );
      if (file == null) {
        return;
      }
      await _uploadFiles([
        _PickedFile(
          path: file.path,
          name: file.name,
          mimeType: _mimeFromName(file.name, fallback: 'image/jpeg'),
        ),
      ]);
    } catch (error) {
      if (mounted) {
        showAppSnack(context, '无法调用相机：$error', error: true);
      }
    }
  }

  Future<void> _pickFiles() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        withData: false,
      );
      if (result == null || result.files.isEmpty) {
        return;
      }
      await _uploadFiles([
        for (final file in result.files)
          if (file.path != null)
            _PickedFile(
              path: file.path!,
              name: file.name,
              mimeType: _mimeFromName(file.name),
            ),
      ]);
    } catch (error) {
      if (mounted) {
        showAppSnack(context, '无法选择文件：$error', error: true);
      }
    }
  }

  String _mimeFromName(String name,
      {String fallback = 'application/octet-stream'}) {
    final extension =
        name.contains('.') ? name.split('.').last.toLowerCase() : '';
    const map = {
      'png': 'image/png',
      'jpg': 'image/jpeg',
      'jpeg': 'image/jpeg',
      'gif': 'image/gif',
      'webp': 'image/webp',
      'heic': 'image/heic',
      'pdf': 'application/pdf',
      'txt': 'text/plain',
      'md': 'text/markdown',
      'json': 'application/json',
      'csv': 'text/csv',
      'html': 'text/html',
      'zip': 'application/zip',
      'dart': 'text/x-dart',
      'py': 'text/x-python',
      'js': 'text/javascript',
      'ts': 'text/typescript',
      'yaml': 'text/yaml',
      'yml': 'text/yaml',
    };
    return map[extension] ?? fallback;
  }

  Future<void> _uploadFiles(List<_PickedFile> files) async {
    if (files.isEmpty) {
      return;
    }
    final client = await ref.read(apiClientProvider.future);
    if (client == null) {
      if (mounted) {
        showAppSnack(context, '尚未配置可用的 AstrBot 实例', error: true);
      }
      return;
    }
    for (final file in files) {
      setState(() {
        _attachments.add(
          ComposerAttachment(
            name: file.name,
            localPath: file.path,
            mimeType: file.mimeType,
            uploading: true,
          ),
        );
      });
      final index = _attachments.length - 1;
      try {
        final attachment = await client.uploadAttachment(
          file.path,
          filename: file.name,
          mimeType: file.mimeType,
        );
        if (!mounted) {
          return;
        }
        setState(() {
          _attachments[index] = _attachments[index].copyWith(
            ref: attachment,
            uploading: false,
            clearError: true,
          );
        });
      } catch (error) {
        if (!mounted) {
          return;
        }
        setState(() {
          _attachments[index] = _attachments[index].copyWith(
            uploading: false,
            error: error.toString(),
          );
        });
        showAppSnack(context, '附件上传失败：$error', error: true);
      }
    }
  }

  Future<void> _openConfigSheet() async {
    _haptic();
    await showChatConfigSheet(context);
  }

  Future<void> _regenerate(ChatMessage message) async {
    final choice = await showRegenerateSheet(context, message);
    if (choice == null) {
      return;
    }
    await ref.read(chatControllerProvider.notifier).regenerate(
          message,
          selectedProvider: choice.providerId,
          selectedModel: choice.modelId,
        );
  }

  Future<void> _resume(ChatMessage message) async {
    final chat = ref.read(chatControllerProvider);
    if (chat.runId != null && chat.resumable) {
      await ref.read(chatControllerProvider.notifier).resumeRun();
      return;
    }
    if (!message.id.startsWith('local-')) {
      await ref.read(chatControllerProvider.notifier).regenerate(message);
      return;
    }
    showAppSnack(context, '当前消息尚未同步，无法继续生成', error: true);
  }

  Future<void> _editUserMessage(ChatMessage message) async {
    final controller = TextEditingController(text: message.text);
    final saved = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final colors = AppColors.of(dialogContext);
        return AlertDialog(
          title: const Text('编辑消息'),
          content: TextField(
            controller: controller,
            minLines: 3,
            maxLines: 8,
            autofocus: true,
            style: TextStyle(color: colors.ink, fontSize: 14.5),
            decoration: const InputDecoration(
              hintText: '修改后重新发送',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (saved == null || saved.isEmpty || !mounted) {
      return;
    }
    final chat = ref.read(chatControllerProvider);
    final index = chat.messages.indexWhere((item) => item.id == message.id);
    ChatMessage? nextAssistant;
    for (var i = index + 1; i < chat.messages.length; i++) {
      if (chat.messages[i].isAssistant) {
        nextAssistant = chat.messages[i];
        break;
      }
    }
    final ok = await ref
        .read(chatControllerProvider.notifier)
        .editUserMessage(message, saved);
    if (ok && nextAssistant != null && !nextAssistant.id.startsWith('local-')) {
      await ref.read(chatControllerProvider.notifier).regenerate(nextAssistant);
    } else if (mounted) {
      showAppSnack(context, ok ? '消息已更新' : '消息更新失败', error: !ok);
    }
  }

  Future<void> _openVoiceInput() async {
    if (ref.read(chatControllerProvider).sending) {
      return;
    }
    _haptic();
    final text = await showVoiceInputSheet(context);
    if (text == null || text.isEmpty || !mounted) {
      return;
    }
    final existing = _composerController.text.trim();
    final joined = existing.isEmpty ? text : '$existing $text';
    _composerController.value = TextEditingValue(
      text: joined,
      selection: TextSelection.collapsed(offset: joined.length),
    );
    _composerFocus.requestFocus();
  }

  Future<void> _newChat() async {
    // Keep the IME connection alive while the drawer closes and the new chat
    // state is installed.
    _composerFocus.requestFocus();
    ref.read(chatControllerProvider.notifier).newChat();
    if (mounted) {
      context.go('/chat');
    }
    _composerController.clear();
    setState(_attachments.clear);
    _lastSessionKey = null;
    _loadDraftIfNeeded(force: true);
  }

  Future<void> _openSession(ChatSession session) async {
    _haptic();
    // The drawer is closing and the session request may take a while. Transfer
    // focus before the network round-trip so the IME opens immediately instead
    // of waiting for the request and then animating in.
    _composerFocus.requestFocus();
    await ref.read(chatControllerProvider.notifier).openSession(session);
    if (mounted) {
      context.go('/chat/${session.id}');
    }
    _loadDraftIfNeeded(force: true);
    _scheduleScroll(force: true, animate: false);
    // The drawer closes over the chat: wait for the current frame so the
    // drawer does not steal the focus back.
    _focusComposer();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final profile = ref.watch(activeProfileProvider);

    ref.listen(chatControllerProvider, (previous, next) {
      if (previous?.session?.id != next.session?.id) {
        _loadDraftIfNeeded();
      }
      if (next.sending && previous?.sending != true) {
        // The message was accepted: clear the composer and drop the keyboard so
        // the reply is readable while it streams in.
        _composerController.clear();
        if (mounted && _attachments.isNotEmpty) {
          setState(_attachments.clear);
        }
        _composerFocus.unfocus();
        _scheduleScroll(force: true);
      }
      if (next.error != null && next.error != previous?.error) {
        if (_lastShownError != next.error) {
          _lastShownError = next.error;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              showAppSnack(context, next.error!, error: true);
            }
          });
        }
      }
      if (next.messages.isNotEmpty) {
        _scheduleScroll();
      }
    });

    if (profile == null) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppLogo(size: 58),
                  const SizedBox(height: 18),
                  Text(
                    '尚未连接 AstrBot',
                    style: AppTheme.serif(size: 26, color: colors.ink),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '添加一个自托管实例后即可开始对话。',
                    style: TextStyle(color: colors.muted, fontSize: 13.5),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () => context.go('/connect'),
                    child: const Text('连接实例'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final needsLogin = ref.watch(
      apiClientProvider.select((state) => state.hasValue && state.value == null),
    );
    if (needsLogin) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 42,
                    color: colors.accent,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '实例需要登录',
                    style: AppTheme.serif(size: 26, color: colors.ink),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '「${profile.name}」尚未保存面板密码，或登录凭据已被清除。',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.muted, fontSize: 13.5),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () => context.push('/connect', extra: profile),
                    child: const Text('输入面板密码'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => context.push('/settings'),
                    child: const Text('打开设置'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      key: _scaffoldKey,
      drawer: SessionsDrawer(
        onOpenSession: _openSession,
        onNewChat: _newChat,
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Consumer(
              builder: (context, ref, _) {
                final title = ref.watch(
                  chatControllerProvider.select((state) => state.title),
                );
                final modelLabel = ref.watch(
                  chatControllerProvider
                      .select((state) => state.selection.modelLabel),
                );
                return _ChatTopBar(
                  title: title,
                  subtitle: '${profile.name} · $modelLabel',
                  onMenu: () => _scaffoldKey.currentState?.openDrawer(),
                  onSubtitleTap: _openConfigSheet,
                  onMore: (value) async {
                    switch (value) {
                      case 'new':
                        await _newChat();
                      case 'sessions':
                        _scaffoldKey.currentState?.openDrawer();
                      case 'ops':
                        if (mounted) {
                          context.push('/ops');
                        }
                      case 'settings':
                        if (mounted) {
                          context.push('/settings');
                        }
                    }
                  },
                );
              },
            ),
            Consumer(
              builder: (context, ref, _) {
                final error = ref.watch(
                  chatControllerProvider.select((state) => state.error),
                );
                if (error == null) {
                  return const SizedBox.shrink();
                }
                final resumable = ref.watch(
                  chatControllerProvider.select((state) => state.resumable),
                );
                final interrupted = ref.watch(
                  chatControllerProvider.select((state) => state.interrupted),
                );
                final hasSession = ref.watch(
                  chatControllerProvider
                      .select((state) => state.session != null),
                );
                return _ChatStatusBanner(
                  message: error,
                  actionLabel: resumable ? '继续生成' : '重试',
                  onAction: () {
                    final notifier = ref.read(chatControllerProvider.notifier);
                    if (resumable) {
                      notifier.resumeRun();
                    } else if (interrupted) {
                      notifier.retryRecovery();
                    } else if (hasSession) {
                      notifier.reloadCurrentSession();
                    }
                  },
                  onDismiss: () {
                    ref.read(chatControllerProvider.notifier).clearError();
                    ref
                        .read(chatControllerProvider.notifier)
                        .dismissInterrupted();
                    _lastShownError = null;
                  },
                );
              },
            ),
            Expanded(
              child: Stack(
                children: [
                  Consumer(
                    builder: (context, ref, _) {
                      final messages = ref.watch(
                        chatControllerProvider
                            .select((state) => state.messages),
                      );
                      final loading = ref.watch(
                        chatControllerProvider.select((state) => state.loading),
                      );
                      if (loading && messages.isEmpty) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (messages.isEmpty) {
                        final modelLabel = ref.watch(
                          chatControllerProvider
                              .select((state) => state.selection.modelLabel),
                        );
                        return EmptyChatView(
                          profileName: profile.name,
                          modelLabel: modelLabel,
                          onSuggestion: (text) {
                            _composerController.value = TextEditingValue(
                              text: text,
                              selection: TextSelection.collapsed(
                                offset: text.length,
                              ),
                            );
                            _composerFocus.requestFocus();
                          },
                        );
                      }
                      final activityDisplay = ref.watch(
                        settingsControllerProvider
                            .select((state) => state.activityDisplay),
                      );
                      final recoveryPhase = ref.watch(
                        chatControllerProvider
                            .select((state) => state.recoveryPhase),
                      );
                      final serverRunning = ref.watch(
                        chatControllerProvider
                            .select((state) => state.serverRunning),
                      );
                      return MessageListView(
                        messages: messages,
                        scrollController: _scrollController,
                        activityDisplay: activityDisplay,
                        recoveryPhase: recoveryPhase,
                        serverRunning: serverRunning,
                        imageHeaders: null,
                        onRegenerate: _regenerate,
                        onResume: _resume,
                        onEditUser: _editUserMessage,
                      );
                    },
                  ),
                  Positioned(
                    right: 14,
                    bottom: 10,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: _showScrollToBottom,
                      builder: (context, visible, child) => AnimatedScale(
                        scale: visible ? 1 : 0,
                        duration: const Duration(milliseconds: 150),
                        child: child,
                      ),
                      child: _ScrollToBottomButton(
                        onTap: () {
                          _showScrollToBottom.value = false;
                          _scheduleScroll(force: true);
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ValueListenableBuilder<String?>(
              valueListenable: _paletteQuery,
              builder: (context, query, _) {
                if (query == null) {
                  return const SizedBox.shrink();
                }
                return CommandPalette(
                  query: query,
                  onSelect: _applyCommand,
                );
              },
            ),
            Consumer(
              builder: (context, ref, _) {
                final sending = ref.watch(
                  chatControllerProvider.select((state) => state.sending),
                );
                final streamingEnabled = ref.watch(
                  settingsControllerProvider
                      .select((state) => state.streamingEnabled),
                );
                return Composer(
                  controller: _composerController,
                  focusNode: _composerFocus,
                  sending: sending,
                  attachments: _attachments,
                  onChanged: _onComposerChanged,
                  onSend: (_, __) => _sendMessage(),
                  onStop: _stop,
                  onPickImage: _pickImages,
                  onPickCamera: _pickCamera,
                  onPickFile: _pickFiles,
                  onRemoveAttachment: (index) {
                    setState(() => _attachments.removeAt(index));
                  },
                  onMic: _openVoiceInput,
                  hintText: streamingEnabled ? '继续追问…' : '输入消息…',
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatTopBar extends StatelessWidget {
  const _ChatTopBar({
    required this.title,
    required this.subtitle,
    required this.onMenu,
    required this.onSubtitleTap,
    required this.onMore,
  });

  final String title;
  final String subtitle;
  final VoidCallback onMenu;
  final VoidCallback onSubtitleTap;
  final ValueChanged<String> onMore;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.line)),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: onMenu,
            icon: const Icon(Icons.menu_rounded, size: 22),
            color: colors.ink2,
            tooltip: '会话列表',
          ),
          Expanded(
            child: InkWell(
              onTap: onSubtitleTap,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Column(
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: colors.ink,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const StatusDot(size: 5, glow: true),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: colors.muted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 14,
                          color: colors.subtle,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          PopupMenuButton<String>(
            onSelected: onMore,
            tooltip: '更多',
            icon: Icon(Icons.more_horiz_rounded, color: colors.ink2),
            color: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: colors.line),
            ),
            itemBuilder: (context) => [
              _moreItem(context, 'new', Icons.add_comment_outlined, '新建对话'),
              _moreItem(context, 'sessions', Icons.history_rounded, '会话列表'),
              _moreItem(context, 'ops', Icons.monitor_heart_outlined, '轻运维'),
              _moreItem(context, 'settings', Icons.settings_outlined, '设置'),
            ],
          ),
        ],
      ),
    );
  }

  PopupMenuItem<String> _moreItem(
    BuildContext context,
    String value,
    IconData icon,
    String label,
  ) {
    final colors = AppColors.of(context);
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 18, color: colors.muted),
          const SizedBox(width: 10),
          Text(label),
        ],
      ),
    );
  }
}

class _ChatStatusBanner extends StatelessWidget {
  const _ChatStatusBanner({
    required this.message,
    required this.actionLabel,
    required this.onAction,
    required this.onDismiss,
  });

  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
      decoration: BoxDecoration(
        color: colors.warningSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.warning.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Icon(Icons.wifi_off_rounded, size: 15, color: colors.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.warning,
                fontSize: 11.8,
                height: 1.4,
              ),
            ),
          ),
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: colors.warning,
              minimumSize: const Size(44, 30),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              actionLabel,
              style: const TextStyle(fontSize: 11.5),
            ),
          ),
          IconButton(
            onPressed: onDismiss,
            icon: Icon(Icons.close_rounded, size: 15, color: colors.warning),
            splashRadius: 16,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
          ),
        ],
      ),
    );
  }
}

class _ScrollToBottomButton extends StatelessWidget {
  const _ScrollToBottomButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Material(
      color: colors.surface,
      shape: const CircleBorder(),
      elevation: 3,
      shadowColor: colors.shadow,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: colors.line),
          ),
          child: Icon(
            Icons.arrow_downward_rounded,
            size: 17,
            color: colors.muted,
          ),
        ),
      ),
    );
  }
}

class _PickedFile {
  const _PickedFile({
    required this.path,
    required this.name,
    required this.mimeType,
  });

  final String path;
  final String name;
  final String mimeType;
}
