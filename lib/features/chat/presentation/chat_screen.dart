import 'dart:async';
import 'dart:math' as math;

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
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/chat/domain/queued_prompt.dart';
import 'package:oh_my_astrbot/features/chat/presentation/native_chat_chrome.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/composer.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/command_palette.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/queue_edit_sheet.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/queue_summary_bar.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/empty_chat_view.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/message_view.dart';
import 'package:oh_my_astrbot/features/persona_model/application/model_catalog.dart';
import 'package:oh_my_astrbot/features/persona_model/presentation/chat_config_sheet.dart';
import 'package:oh_my_astrbot/features/sessions/application/sessions_controller.dart';
import 'package:oh_my_astrbot/features/sessions/presentation/sessions_drawer.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/voice_input_sheet.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, this.chromeBridge});

  /// Optional override used by widget tests to simulate Android's native
  /// chat chrome bridge.
  final NativeChatChromeBridge? chromeBridge;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen>
    with WidgetsBindingObserver, RouteAware {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _composerController = TextEditingController();
  final FocusNode _composerFocus = FocusNode();
  final ImagePicker _imagePicker = ImagePicker();
  final List<ComposerAttachment> _attachments = [];

  late final NativeChatChromeBridge _nativeChrome;
  late final bool _ownsNativeChrome;

  Timer? _draftTimer;
  Timer? _focusRetryTimer;
  PageRoute<dynamic>? _observedRoute;
  String? _lastSessionKey;
  String? _lastShownError;
  final ValueNotifier<String?> _paletteQuery = ValueNotifier<String?>(null);
  final ValueNotifier<bool> _showScrollToBottom = ValueNotifier<bool>(false);
  double _lastBottomInset = 0;
  bool _bootstrapped = false;
  int _imeRetryCount = 0;

  bool _nativeChromeAttached = false;
  bool _syncingFromNative = false;
  bool _awaitingOverlayPush = false;
  bool _overlayHeld = false;
  bool _pendingInitialNativeFocus = false;
  double _statusBannerHeight = 0;
  AppColors? _lastSyncedColors;
  bool? _lastSyncedDark;
  bool? _lastSyncedChromeActive;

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

    _ownsNativeChrome = widget.chromeBridge == null;
    _nativeChrome = widget.chromeBridge ?? NativeChatChromeBridge();
    _nativeChrome.onMenuTap = _openSessionsDrawer;
    _nativeChrome.onSubtitleTap = _openConfigSheet;
    _nativeChrome.onMoreTap = _openMoreMenu;
    _nativeChrome.onTextChanged = _handleNativeTextChanged;
    _nativeChrome.onSend = _handleNativeSend;
    _nativeChrome.onEnqueue = _handleNativeEnqueue;
    _nativeChrome.onStop = _stop;
    _nativeChrome.onQueueContinue = () {
      unawaited(ref.read(chatControllerProvider.notifier).continueQueue());
    };
    _nativeChrome.onQueueEdit = _editQueuedAt;
    _nativeChrome.onQueueDelete = _deleteQueuedAt;
    _nativeChrome.onAttachTap = _openAttachmentMenu;
    _nativeChrome.onMicTap = _openVoiceInput;
    _nativeChrome.onRemoveAttachment = _removeAttachmentAt;
    _nativeChrome.metrics.addListener(_onNativeMetricsChanged);
    chatOverlayObserver.topRoute.addListener(_onOverlayRouteChanged);
    unawaited(_attachNativeChrome());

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
    // conversation, so let them type immediately.
    _syncChromeActivation();
    _focusComposer();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_observedRoute != null) {
      routeObserver.unsubscribe(this);
      _observedRoute = null;
    }
    chatOverlayObserver.topRoute.removeListener(_onOverlayRouteChanged);
    _nativeChrome.metrics.removeListener(_onNativeMetricsChanged);
    appSnackBarBottomClearance.value = 0;
    if (_nativeChromeAttached) {
      unawaited(
        _nativeChrome.setChromeActive(active: false, hideKeyboard: true),
      );
    }
    if (_ownsNativeChrome) {
      _nativeChrome.dispose();
    }
    _draftTimer?.cancel();
    _focusRetryTimer?.cancel();
    _scrollController.dispose();
    _composerController.dispose();
    _composerFocus.dispose();
    _paletteQuery.dispose();
    _showScrollToBottom.dispose();
    super.dispose();
  }

  Future<void> _attachNativeChrome() async {
    final attached = await _nativeChrome.attach();
    if (!mounted || !attached) {
      return;
    }
    _focusRetryTimer?.cancel();
    _focusRetryTimer = null;
    final hadFlutterFocus = _composerFocus.hasFocus;
    if (hadFlutterFocus) {
      _composerFocus.unfocus();
    }
    setState(() => _nativeChromeAttached = true);
    _syncAllNativeChromeState();
    _syncChromeActivation();
    if ((hadFlutterFocus || _pendingInitialNativeFocus) &&
        _shouldShowNativeChrome &&
        !ref.read(chatControllerProvider).busy) {
      _pendingInitialNativeFocus = false;
      unawaited(_nativeChrome.focusComposer(showKeyboard: true));
    }
  }

  void _syncAllNativeChromeState() {
    if (!mounted || !_nativeChromeAttached) {
      return;
    }
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    _lastSyncedColors = colors;
    _lastSyncedDark = isDark;
    unawaited(_nativeChrome.updateTheme(colors, isDark: isDark));

    final profile = ref.read(profilesControllerProvider).active;
    final chat = ref.read(chatControllerProvider);
    if (profile != null) {
      unawaited(
        _nativeChrome.updateTopBar(
          title: chat.title,
          subtitle: '${profile.name} · ${chat.selection.modelLabel}',
        ),
      );
    }
    final streamingEnabled =
        ref.read(settingsControllerProvider).streamingEnabled;
    _syncNativeComposerState(
      sending: chat.busy,
      hintText: streamingEnabled ? '继续追问…' : '输入消息…',
    );
    unawaited(_nativeChrome.setText(_composerController.text));
  }

  void _syncNativeComposerState({
    bool? sending,
    String? hintText,
  }) {
    if (!_nativeChromeAttached || !mounted) {
      return;
    }
    final resolvedSending = sending ?? ref.read(chatControllerProvider).busy;
    final resolvedHint = hintText ??
        (ref.read(settingsControllerProvider).streamingEnabled
            ? '继续追问…'
            : '输入消息…');
    unawaited(
      _nativeChrome.updateComposerState(
        sending: resolvedSending,
        listening: false,
        enabled: true,
        hintText: resolvedHint,
        attachments: _attachments,
        canEnqueue: resolvedSending,
        queue: ref.read(chatControllerProvider).queue,
        queuePhase: ref.read(chatControllerProvider).queuePhase,
        queuePauseReason: ref.read(chatControllerProvider).queuePauseReason,
      ),
    );
  }

  bool get _isChatUnobstructed {
    if (!mounted || _awaitingOverlayPush || _overlayHeld) {
      return false;
    }
    final observed = _observedRoute;
    if (observed != null && !observed.isCurrent) {
      return false;
    }
    final top = chatOverlayObserver.topRoute.value;
    if (top != null && observed != null && !identical(top, observed)) {
      return false;
    }
    return true;
  }

  bool get _shouldShowNativeChrome {
    if (!_nativeChromeAttached || !mounted || !_isChatUnobstructed) {
      return false;
    }
    if (ref.read(profilesControllerProvider).active == null) {
      return false;
    }
    final client = ref.read(apiClientProvider);
    if (client.hasValue && client.value == null) {
      return false;
    }
    return true;
  }

  void _syncChromeActivation() {
    if (!_nativeChromeAttached) {
      return;
    }
    final active = _shouldShowNativeChrome;
    _lastSyncedChromeActive = active;
    unawaited(
      _nativeChrome.setChromeActive(
        active: active,
        hideKeyboard: !active,
      ),
    );
    _syncSnackBarClearance();
  }

  void _syncSnackBarClearance() {
    if (_shouldShowNativeChrome) {
      final composerH = _nativeChrome.metrics.value.composerHeightDp;
      appSnackBarBottomClearance.value = composerH > 0 ? composerH : 78;
    } else {
      appSnackBarBottomClearance.value = 0;
    }
  }

  void _onNativeMetricsChanged() {
    if (!mounted) {
      return;
    }
    _syncSnackBarClearance();
  }

  void _onOverlayRouteChanged() {
    if (!mounted) {
      return;
    }
    _awaitingOverlayPush = false;
    _syncChromeActivation();
    setState(() {});
  }

  void _prepareForOverlay() {
    _overlayHeld = true;
    if (!_nativeChromeAttached) {
      if (mounted) {
        setState(() {});
      }
      return;
    }
    _awaitingOverlayPush = true;
    _syncChromeActivation();
    if (mounted) {
      setState(() {});
    }
  }

  void _clearPendingOverlay() {
    if (!_overlayHeld && !_awaitingOverlayPush) {
      return;
    }
    _overlayHeld = false;
    _awaitingOverlayPush = false;
    _syncChromeActivation();
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void didChangeMetrics() {
    if (_nativeChromeAttached) {
      return;
    }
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
    final shouldShow = _scrollController.position.pixels > 180;
    if (shouldShow != _showScrollToBottom.value) {
      _showScrollToBottom.value = shouldShow;
    }
  }

  void _jumpToBottom() {
    if (!_scrollController.hasClients) {
      return;
    }
    if (_scrollController.position.pixels != 0) {
      _scrollController.jumpTo(0);
    }
    if (_showScrollToBottom.value) {
      _showScrollToBottom.value = false;
    }
  }

  void _setComposerText(String text, {int? selectionOffset}) {
    final offset = (selectionOffset ?? text.length).clamp(0, text.length);
    _composerController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
    _updatePaletteQuery(text);
    if (_nativeChromeAttached && !_syncingFromNative) {
      unawaited(_nativeChrome.setText(text, selectionOffset: offset));
    }
  }

  void _requestComposerDirectFocus() {
    if (_nativeChromeAttached) {
      _syncChromeActivation();
      if (_shouldShowNativeChrome) {
        unawaited(_nativeChrome.focusComposer(showKeyboard: true));
      }
      return;
    }
    _composerFocus.requestFocus();
  }

  void _dismissComposerFocus() {
    if (_nativeChromeAttached) {
      unawaited(_nativeChrome.hideKeyboard(clearFocus: true));
      return;
    }
    _composerFocus.unfocus();
  }

  /// Focuses the composer so the IME opens without requiring an extra tap.
  ///
  /// [retry] gives Android a few more chances when running in pure-Flutter
  /// mode: until the window is served by the IME, Android silently ignores
  /// `showSoftInput` requests issued right after a cold start.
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

    if (_nativeChromeAttached) {
      _pendingInitialNativeFocus = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ref.read(chatControllerProvider).busy) {
          return;
        }
        _syncChromeActivation();
        if (_shouldShowNativeChrome) {
          unawaited(_nativeChrome.focusComposer(showKeyboard: true));
        }
      });
      return;
    }

    _pendingInitialNativeFocus = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (_nativeChromeAttached) {
        _pendingInitialNativeFocus = false;
        if (!ref.read(chatControllerProvider).busy) {
          _syncChromeActivation();
          if (_shouldShowNativeChrome) {
            unawaited(_nativeChrome.focusComposer(showKeyboard: true));
          }
        }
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
    if (_nativeChromeAttached || !mounted || !_chatRouteIsCurrent) {
      return;
    }
    if (ref.read(chatControllerProvider).busy) {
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
    if (_nativeChromeAttached || !mounted || remaining <= 0) {
      _focusRetryTimer = null;
      return;
    }
    final delay = _imeRetryCount < _imeFastRetryAttempts
        ? _imeFastRetryDelay
        : _imeSlowRetryDelay;
    _focusRetryTimer = Timer(delay, () {
      if (_nativeChromeAttached ||
          !mounted ||
          !_chatRouteIsCurrent ||
          _imeVisible) {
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

  /// Reads keyboard visibility without subscribing [ChatScreen] to
  /// `MediaQuery.viewInsetsOf(context)`, which would trigger full-screen
  /// rebuilds on every frame of the IME animation.
  bool get _imeVisible {
    if (!mounted) {
      return false;
    }
    if (_nativeChromeAttached) {
      return _nativeChrome.metrics.value.imeVisible;
    }
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) {
      return false;
    }
    return views.first.viewInsets.bottom > 0;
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
    });
  }

  void _applyCommand(ChatCommand command) {
    _haptic();
    final text = '/${command.name} ';
    _setComposerText(text);
    _requestComposerDirectFocus();
  }

  Future<void> _bootstrap() async {
    if (_bootstrapped || !mounted) {
      return;
    }
    _bootstrapped = true;
    final sessionsNotifier = ref.read(sessionsControllerProvider.notifier);
    unawaited(
      sessionsNotifier.refresh(silent: true).whenComplete(() {
        if (mounted) {
          unawaited(_prefetchChatConfigCatalog());
        }
      }),
    );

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
    chatNotifier.restoreQueueForCurrentSession(coldStart: true);
    _jumpToBottom();
    if (mounted) {
      setState(() {});
    }
  }

  /// Warms the profile-scoped config/model cache so opening the sheet does not
  /// wait on N provider-source round-trips.
  Future<void> _prefetchChatConfigCatalog() async {
    final profileId = ref.read(activeProfileProvider)?.id;
    if (profileId == null || ChatConfigCatalogCache.isFresh(profileId)) {
      return;
    }
    final client = await ref.read(apiClientProvider.future);
    if (client == null || !mounted) {
      return;
    }
    try {
      await refreshChatConfigCatalog(client: client, profileId: profileId);
    } catch (_) {
      // Prefetch is best-effort; the sheet can still load on demand.
    }
  }

  String _composerSessionKey() =>
      ref.read(chatControllerProvider).session?.id ?? 'new';

  /// Cancels a pending debounce and immediately writes the current composer
  /// text under [sessionKey] (defaults to the active session).
  void _flushComposerDraft({String? sessionKey}) {
    _draftTimer?.cancel();
    _draftTimer = null;
    final key = sessionKey ?? _composerSessionKey();
    unawaited(
      ref.read(chatControllerProvider.notifier).saveDraft(
            _composerController.text,
            sessionKey: key,
          ),
    );
  }

  void _loadDraftIfNeeded({bool force = false}) {
    final key = _composerSessionKey();
    if (!force && key == _lastSessionKey) {
      return;
    }
    // Drop any debounce from the previous session so it cannot write the old
    // text into the newly selected session key.
    _draftTimer?.cancel();
    _draftTimer = null;
    _lastSessionKey = key;
    final draft = ref.read(chatControllerProvider.notifier).loadDraft();
    _setComposerText(draft);
    if (_attachments.isNotEmpty) {
      setState(_attachments.clear);
      _syncNativeComposerState();
    }
  }

  void _onComposerChanged(String text) {
    _updatePaletteQuery(text);
    _draftTimer?.cancel();
    final sessionKey = _composerSessionKey();
    _draftTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) {
        return;
      }
      // Ignore stale timers that outlived a session switch.
      if (_composerSessionKey() != sessionKey) {
        return;
      }
      ref.read(chatControllerProvider.notifier).saveDraft(
            text,
            sessionKey: sessionKey,
          );
    });
  }

  void _handleNativeTextChanged(String text) {
    _syncingFromNative = true;
    try {
      if (_composerController.text != text) {
        _composerController.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
      _onComposerChanged(text);
    } finally {
      _syncingFromNative = false;
    }
  }

  void _handleNativeEnqueue(String text) {
    _syncingFromNative = true;
    try {
      if (_composerController.text != text) {
        _composerController.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
    } finally {
      _syncingFromNative = false;
    }
    unawaited(_enqueueMessage());
  }

  void _handleNativeSend(String text) {
    _syncingFromNative = true;
    try {
      if (_composerController.text != text) {
        _composerController.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
      _updatePaletteQuery(text);
    } finally {
      _syncingFromNative = false;
    }
    unawaited(_sendMessage());
  }

  void _removeAttachmentAt(int index) {
    if (index < 0 || index >= _attachments.length) {
      return;
    }
    setState(() => _attachments.removeAt(index));
    _syncNativeComposerState();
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
    final chat = ref.read(chatControllerProvider);
    if (chat.busy) {
      await _enqueueMessage();
      return;
    }
    // Sending clears the server-side draft; cancel any pending local write so
    // a debounce cannot resurrect the just-sent text after the session id
    // changes from `new` → real id.
    _draftTimer?.cancel();
    _draftTimer = null;
    await ref.read(chatControllerProvider.notifier).send(
          text,
          attachments: refs,
        );
    _jumpToBottom();
  }

  Future<void> _enqueueMessage() async {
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
    _draftTimer?.cancel();
    _draftTimer = null;
    await ref.read(chatControllerProvider.notifier).enqueuePrompt(
          text: text,
          attachments: refs,
        );
    if (!mounted) {
      return;
    }
    _setComposerText('');
    unawaited(ref.read(chatControllerProvider.notifier).clearDraft());
    if (_attachments.isNotEmpty) {
      setState(_attachments.clear);
    }
    _syncNativeComposerState();
  }

  Future<void> _editQueuedAt(int index) async {
    final queue = ref.read(chatControllerProvider).queue;
    if (index < 0 || index >= queue.length) {
      return;
    }
    await _editQueued(queue[index]);
  }

  Future<void> _deleteQueuedAt(int index) async {
    final queue = ref.read(chatControllerProvider).queue;
    if (index < 0 || index >= queue.length) {
      return;
    }
    await ref
        .read(chatControllerProvider.notifier)
        .deleteQueuedPrompt(queue[index].id);
    _syncNativeComposerState();
  }

  Future<void> _editQueued(QueuedPrompt item) async {
    _prepareForOverlay();
    try {
      final edited = await showQueueEditSheet(
        context,
        item: item,
        onPickAttachment: _pickQueuedAttachment,
      );
      if (edited != null) {
        await ref
            .read(chatControllerProvider.notifier)
            .updateQueuedPrompt(edited);
      }
    } finally {
      _clearPendingOverlay();
      _syncNativeComposerState();
    }
  }

  Future<void> _stop() async {
    _haptic();
    await ref.read(chatControllerProvider.notifier).stop();
  }

  Future<void> _openAttachmentMenu() async {
    if (!mounted) {
      return;
    }
    _prepareForOverlay();
    try {
      await showComposerAttachmentMenu(
        context,
        onPickImage: _pickImages,
        onPickCamera: _pickCamera,
        onPickFile: _pickFiles,
      );
    } finally {
      _clearPendingOverlay();
    }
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

  Future<AttachmentRef?> _pickQueuedAttachment() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: false,
        withData: false,
      );
      final file = result?.files.singleOrNull;
      final path = file?.path;
      if (file == null || path == null || path.isEmpty) {
        return null;
      }
      final client = await ref.read(apiClientProvider.future);
      if (client == null) {
        if (mounted) {
          showAppSnack(context, '尚未配置可用的 AstrBot 实例', error: true);
        }
        return null;
      }
      return await client.uploadAttachment(
        path,
        filename: file.name,
        mimeType: _mimeFromName(file.name),
      );
    } catch (error) {
      if (mounted) {
        showAppSnack(context, '附件上传失败：$error', error: true);
      }
      return null;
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
      _syncNativeComposerState();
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
        _syncNativeComposerState();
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
        _syncNativeComposerState();
        showAppSnack(context, '附件上传失败：$error', error: true);
      }
    }
  }

  Future<void> _openConfigSheet() async {
    _haptic();
    _prepareForOverlay();
    try {
      await showChatConfigSheet(context);
    } finally {
      _clearPendingOverlay();
    }
  }

  Future<void> _regenerate(ChatMessage message) async {
    _prepareForOverlay();
    final RegenerateChoice? choice;
    try {
      choice = await showRegenerateSheet(context, message);
    } finally {
      _clearPendingOverlay();
    }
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
    _prepareForOverlay();
    final String? saved;
    try {
      saved = await showInstantDialog<String>(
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
    } finally {
      _clearPendingOverlay();
      controller.dispose();
    }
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
    if (ref.read(chatControllerProvider).busy) {
      return;
    }
    _haptic();
    _prepareForOverlay();
    final String? text;
    try {
      text = await showVoiceInputSheet(context);
    } finally {
      _clearPendingOverlay();
    }
    if (text == null || text.isEmpty || !mounted) {
      return;
    }
    final existing = _composerController.text.trim();
    final joined = existing.isEmpty ? text : '$existing $text';
    _setComposerText(joined);
    _requestComposerDirectFocus();
  }

  Future<void> _newChat() async {
    _focusComposer();
    final leavingKey = _composerSessionKey();
    _draftTimer?.cancel();
    _draftTimer = null;
    // Persist draft for a real conversation we are leaving; discard the shared
    // `new` slot so "新建对话" always starts blank instead of restoring the
    // previous unsent text.
    if (leavingKey != 'new') {
      await ref.read(chatControllerProvider.notifier).saveDraft(
            _composerController.text,
            sessionKey: leavingKey,
          );
    }
    ref.read(chatControllerProvider.notifier).newChat();
    await ref
        .read(chatControllerProvider.notifier)
        .clearDraft(sessionKey: 'new');
    if (mounted) {
      context.go('/chat');
    }
    _setComposerText('');
    if (_attachments.isNotEmpty) {
      setState(_attachments.clear);
      _syncNativeComposerState();
    }
    _lastSessionKey = 'new';
  }

  Future<void> _openSession(ChatSession session) async {
    _haptic();
    _focusComposer();
    final leavingKey = _composerSessionKey();
    if (leavingKey != session.id) {
      _flushComposerDraft(sessionKey: leavingKey);
    } else {
      _draftTimer?.cancel();
      _draftTimer = null;
    }
    await ref.read(chatControllerProvider.notifier).openSession(session);
    if (mounted) {
      context.go('/chat/${session.id}');
    }
    _loadDraftIfNeeded(force: true);
    _jumpToBottom();
  }

  void _openSessionsDrawer() {
    _prepareForOverlay();
    unawaited(
      showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: '关闭会话列表',
        barrierColor: Colors.black.withValues(alpha: 0.42),
        transitionDuration: Duration.zero,
        pageBuilder: (dialogContext, _, __) => Align(
          alignment: Alignment.centerLeft,
          child: SessionsDrawer(
            onOpenSession: _openSession,
            onNewChat: _newChat,
          ),
        ),
      ).whenComplete(_clearPendingOverlay),
    );
  }

  Future<void> _openMoreMenu() async {
    if (!mounted) {
      return;
    }
    _prepareForOverlay();
    final colors = AppColors.of(context);
    final media = MediaQuery.of(context);
    final top = media.padding.top + 54;
    final String? selected;
    try {
      selected = await showMenu<String>(
        context: context,
        position: RelativeRect.fromLTRB(
          media.size.width - 200,
          top,
          12,
          media.size.height - top,
        ),
        color: colors.surface,
        popUpAnimationStyle: AnimationStyle.noAnimation,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colors.line),
        ),
        items: _buildMoreMenuItems(context),
      );
    } finally {
      _clearPendingOverlay();
    }
    if (!mounted || selected == null) {
      return;
    }
    await _handleMoreSelection(selected);
  }

  Future<void> _handleMoreSelection(String value) async {
    switch (value) {
      case 'new':
        await _newChat();
      case 'sessions':
        _openSessionsDrawer();
      case 'ops':
        if (mounted) {
          context.push('/ops');
        }
      case 'settings':
        if (mounted) {
          context.push('/settings');
        }
    }
  }

  bool _routeHasSessionId(BuildContext context) {
    try {
      final sessionId = GoRouterState.of(context).pathParameters['sessionId'];
      return sessionId != null && sessionId.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Widget _buildTopBarSection({required ServerProfile profile}) {
    return Consumer(
      builder: (context, ref, _) {
        final title = ref.watch(
          chatControllerProvider.select((state) => state.title),
        );
        final modelLabel = ref.watch(
          chatControllerProvider.select((state) => state.selection.modelLabel),
        );
        final subtitle = '${profile.name} · $modelLabel';
        if (_nativeChromeAttached) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _nativeChromeAttached) {
              unawaited(
                _nativeChrome.updateTopBar(title: title, subtitle: subtitle),
              );
            }
          });
        }
        return _ChatTopBar(
          title: title,
          subtitle: subtitle,
          onMenu: _openSessionsDrawer,
          onSubtitleTap: _openConfigSheet,
          onMore: _handleMoreSelection,
        );
      },
    );
  }

  void _setStatusBannerHeight(double height) {
    if (!mounted || (height - _statusBannerHeight).abs() < 0.5) {
      return;
    }
    setState(() => _statusBannerHeight = height);
  }

  Widget _buildStatusBanner() {
    return Consumer(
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
          chatControllerProvider.select((state) => state.session != null),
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
            ref.read(chatControllerProvider.notifier).dismissInterrupted();
            _lastShownError = null;
          },
        );
      },
    );
  }

  Widget _buildMessageSurface({
    required ServerProfile profile,
    double topPadding = 0,
    double bottomPadding = 0,
  }) {
    return Consumer(
      builder: (context, ref, _) {
        final messages = ref.watch(
          chatControllerProvider.select((state) => state.messages),
        );
        final loading = ref.watch(
          chatControllerProvider.select((state) => state.loading),
        );
        final awaitingInitialSession =
            !_bootstrapped && _routeHasSessionId(context) && messages.isEmpty;
        if ((loading || awaitingInitialSession) && messages.isEmpty) {
          return Padding(
            padding: EdgeInsets.only(top: topPadding, bottom: bottomPadding),
            child: const Center(child: CircularProgressIndicator()),
          );
        }
        if (messages.isEmpty) {
          final modelLabel = ref.watch(
            chatControllerProvider
                .select((state) => state.selection.modelLabel),
          );
          return EmptyChatView(
            profileName: profile.name,
            modelLabel: modelLabel,
            topPadding: topPadding,
            bottomPadding: bottomPadding,
            onSuggestion: (text) {
              _setComposerText(text);
              _requestComposerDirectFocus();
            },
          );
        }
        final activityDisplay = ref.watch(
          settingsControllerProvider.select((state) => state.activityDisplay),
        );
        final recoveryPhase = ref.watch(
          chatControllerProvider.select((state) => state.recoveryPhase),
        );
        final serverRunning = ref.watch(
          chatControllerProvider.select((state) => state.serverRunning),
        );
        return MessageListView(
          messages: messages,
          scrollController: _scrollController,
          activityDisplay: activityDisplay,
          recoveryPhase: recoveryPhase,
          serverRunning: serverRunning,
          imageHeaders: null,
          topPadding: topPadding,
          bottomPadding: bottomPadding,
          onRegenerate: _regenerate,
          onResume: _resume,
          onEditUser: _editUserMessage,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final profile = ref.watch(activeProfileProvider);

    ref.listen(chatControllerProvider, (previous, next) {
      if (previous?.session?.id != next.session?.id) {
        // Session id changed outside _openSession/_newChat (e.g. first send
        // creates a real id). Cancel any debounce bound to the old key before
        // swapping the composer contents.
        _draftTimer?.cancel();
        _draftTimer = null;
        _loadDraftIfNeeded();
      }
      if (next.sending && previous?.sending != true) {
        // User send clears the composer and IME. Queue auto-send must leave
        // the next draft, attachments, and keyboard untouched.
        if (next.sendOrigin == SendOrigin.user) {
          _setComposerText('');
          if (mounted && _attachments.isNotEmpty) {
            setState(_attachments.clear);
            _syncNativeComposerState();
          }
          _dismissComposerFocus();
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _jumpToBottom();
          }
        });
      }
      if (previous?.queue != next.queue ||
          previous?.queuePhase != next.queuePhase ||
          previous?.preparingSend != next.preparingSend ||
          previous?.sending != next.sending) {
        _syncNativeComposerState();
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
    });

    if (profile == null) {
      if (_nativeChromeAttached) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _nativeChromeAttached) {
            _syncChromeActivation();
          }
        });
      }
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
      apiClientProvider
          .select((state) => state.hasValue && state.value == null),
    );
    if (needsLogin) {
      if (_nativeChromeAttached) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _nativeChromeAttached) {
            _syncChromeActivation();
          }
        });
      }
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

    if (_nativeChromeAttached) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final shouldBeActive = _shouldShowNativeChrome;
      if (!identical(_lastSyncedColors, colors) ||
          _lastSyncedDark != isDark ||
          _lastSyncedChromeActive != shouldBeActive) {
        _lastSyncedColors = colors;
        _lastSyncedDark = isDark;
        _lastSyncedChromeActive = shouldBeActive;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_nativeChromeAttached) {
            return;
          }
          unawaited(_nativeChrome.updateTheme(colors, isDark: isDark));
          _syncChromeActivation();
        });
      }

      return Scaffold(
        resizeToAvoidBottomInset: false,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: NotificationListener<ScrollStartNotification>(
                onNotification: (notification) {
                  if (notification.dragDetails != null &&
                      _nativeChrome.metrics.value.imeVisible) {
                    unawaited(_nativeChrome.hideKeyboard(clearFocus: true));
                  }
                  return false;
                },
                child: ValueListenableBuilder<NativeChatMetrics>(
                  valueListenable: _nativeChrome.metrics,
                  builder: (context, metrics, _) {
                    final mediaPadding = MediaQuery.paddingOf(context);
                    final baseTop = metrics.topBarHeightDp > 0
                        ? metrics.topBarHeightDp
                        : mediaPadding.top + 56;
                    final bottomPad = metrics.composerHeightDp > 0
                        ? metrics.composerHeightDp
                        : mediaPadding.bottom + 78;
                    return _buildMessageSurface(
                      profile: profile,
                      topPadding: baseTop +
                          metrics.settledImeShiftDp +
                          _statusBannerHeight,
                      bottomPadding: bottomPad,
                    );
                  },
                ),
              ),
            ),
            // Visual mirrors only paint when native chrome is gone (drawer /
            // modal scrims). While the native composer reports a non-zero
            // height they stay offstage — otherwise the Flutter mirror's
            // taller pill border leaks as a ghost curve above the input.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: ExcludeFocus(
                  child: ValueListenableBuilder<NativeChatMetrics>(
                    valueListenable: _nativeChrome.metrics,
                    builder: (context, metrics, _) => Offstage(
                      offstage: !_isChatUnobstructed ||
                          _shouldShowNativeChrome ||
                          metrics.topBarHeightDp > 0,
                      child: ColoredBox(
                        color: colors.bg,
                        child: SafeArea(
                          bottom: false,
                          child: _buildTopBarSection(profile: profile),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: ExcludeFocus(
                  child: ValueListenableBuilder<NativeChatMetrics>(
                    valueListenable: _nativeChrome.metrics,
                    builder: (context, metrics, _) => Consumer(
                      builder: (context, ref, _) {
                        final sending = ref.watch(
                          chatControllerProvider.select((state) => state.busy),
                        );
                        final streamingEnabled = ref.watch(
                          settingsControllerProvider
                              .select((state) => state.streamingEnabled),
                        );
                        final hintText = streamingEnabled ? '继续追问…' : '输入消息…';
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && _nativeChromeAttached) {
                            _syncNativeComposerState(
                              sending: sending,
                              hintText: hintText,
                            );
                          }
                        });
                        final hideMirror = !_isChatUnobstructed ||
                            _shouldShowNativeChrome ||
                            metrics.composerHeightDp > 0;
                        final height = metrics.composerHeightDp > 0
                            ? metrics.composerHeightDp
                            : MediaQuery.paddingOf(context).bottom + 78;
                        // Keep the mirror mounted (for overlay scrims) but
                        // offstage while native chrome covers it. An opaque
                        // filler blocks scrolled content from peeking through.
                        return Stack(
                          children: [
                            if (hideMirror)
                              ColoredBox(
                                color: colors.bg,
                                child: SizedBox(
                                  width: double.infinity,
                                  height: height,
                                ),
                              ),
                            Offstage(
                              offstage: hideMirror,
                              child: ComposerVisualMirror(
                                controller: _composerController,
                                sending: sending,
                                attachments: _attachments,
                                hintText: hintText,
                                bottomPadding: metrics.navBarBottomDp,
                                canEnqueue: sending,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            ValueListenableBuilder<NativeChatMetrics>(
              valueListenable: _nativeChrome.metrics,
              builder: (context, metrics, _) {
                final baseTop = metrics.topBarHeightDp > 0
                    ? metrics.topBarHeightDp
                    : MediaQuery.paddingOf(context).top + 56;
                return Positioned(
                  top: baseTop + metrics.settledImeShiftDp,
                  left: 0,
                  right: 0,
                  child: _ReportHeight(
                    onHeight: _setStatusBannerHeight,
                    child: _buildStatusBanner(),
                  ),
                );
              },
            ),
            ValueListenableBuilder<NativeChatMetrics>(
              valueListenable: _nativeChrome.metrics,
              builder: (context, metrics, _) {
                final bottomPad = metrics.composerHeightDp > 0
                    ? metrics.composerHeightDp
                    : MediaQuery.paddingOf(context).bottom + 78;
                return Positioned(
                  right: 14,
                  bottom: bottomPad + 10,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _showScrollToBottom,
                    builder: (context, visible, child) =>
                        visible ? child! : const SizedBox.shrink(),
                    child: _ScrollToBottomButton(
                      onTap: _jumpToBottom,
                    ),
                  ),
                );
              },
            ),
            ValueListenableBuilder<String?>(
              valueListenable: _paletteQuery,
              builder: (context, query, _) {
                if (query == null) {
                  return const SizedBox.shrink();
                }
                return ValueListenableBuilder<NativeChatMetrics>(
                  valueListenable: _nativeChrome.metrics,
                  builder: (context, metrics, _) {
                    final mediaPadding = MediaQuery.paddingOf(context);
                    final baseTop = metrics.topBarHeightDp > 0
                        ? metrics.topBarHeightDp
                        : mediaPadding.top + 56;
                    final topPad = baseTop + metrics.settledImeShiftDp;
                    final bottomPad = metrics.composerHeightDp > 0
                        ? metrics.composerHeightDp
                        : mediaPadding.bottom + 78;
                    final available =
                        MediaQuery.sizeOf(context).height - topPad - bottomPad;
                    return Positioned(
                      left: 0,
                      right: 0,
                      bottom: bottomPad,
                      child: CommandPalette(
                        query: query,
                        availableHeight: available,
                        onSelect: _applyCommand,
                      ),
                    );
                  },
                );
              },
            ),
          ],
        ),
      );
    }

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildTopBarSection(profile: profile),
            _buildStatusBanner(),
            Expanded(
              child: Stack(
                children: [
                  _buildMessageSurface(profile: profile),
                  Positioned(
                    right: 14,
                    bottom: 10,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: _showScrollToBottom,
                      builder: (context, visible, child) =>
                          visible ? child! : const SizedBox.shrink(),
                      child: _ScrollToBottomButton(
                        onTap: _jumpToBottom,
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
                final chat = ref.watch(chatControllerProvider);
                final streamingEnabled = ref.watch(
                  settingsControllerProvider
                      .select((state) => state.streamingEnabled),
                );
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    QueueSummaryBar(
                      items: chat.queue,
                      phase: chat.queuePhase,
                      pauseReason: chat.queuePauseReason,
                      onEdit: _editQueued,
                      onDelete: (item) {
                        unawaited(
                          ref
                              .read(chatControllerProvider.notifier)
                              .deleteQueuedPrompt(item.id),
                        );
                      },
                      onContinue: () {
                        unawaited(
                          ref
                              .read(chatControllerProvider.notifier)
                              .continueQueue(),
                        );
                      },
                    ),
                    Composer(
                      controller: _composerController,
                      focusNode: _composerFocus,
                      sending: chat.busy,
                      attachments: _attachments,
                      onChanged: _onComposerChanged,
                      onSend: (_, __) => _sendMessage(),
                      onStop: _stop,
                      onPickImage: _pickImages,
                      onPickCamera: _pickCamera,
                      onPickFile: _pickFiles,
                      onRemoveAttachment: _removeAttachmentAt,
                      onMic: _openVoiceInput,
                      onEnqueue: () => unawaited(_enqueueMessage()),
                      canEnqueue: chat.busy,
                      hintText: streamingEnabled ? '继续追问…' : '输入消息…',
                    ),
                  ],
                );
              },
            ),
            const _IsolatedBottomInset(),
          ],
        ),
      ),
    );
  }
}

List<PopupMenuEntry<String>> _buildMoreMenuItems(BuildContext context) => [
      _moreItem(context, 'new', Icons.add_comment_outlined, '新建对话'),
      _moreItem(context, 'sessions', Icons.history_rounded, '会话列表'),
      _moreItem(context, 'ops', Icons.monitor_heart_outlined, '轻运维'),
      _moreItem(context, 'settings', Icons.settings_outlined, '设置'),
    ];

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

class _IsolatedBottomInset extends StatelessWidget {
  const _IsolatedBottomInset();

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final navBar = MediaQuery.viewPaddingOf(context).bottom;
    return SizedBox(height: math.max(keyboard, navBar));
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
            popUpAnimationStyle: AnimationStyle.noAnimation,
            icon: Icon(Icons.more_horiz_rounded, color: colors.ink2),
            color: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: colors.line),
            ),
            itemBuilder: _buildMoreMenuItems,
          ),
        ],
      ),
    );
  }
}

class _ReportHeight extends StatefulWidget {
  const _ReportHeight({
    required this.onHeight,
    required this.child,
  });

  final ValueChanged<double> onHeight;
  final Widget child;

  @override
  State<_ReportHeight> createState() => _ReportHeightState();
}

class _ReportHeightState extends State<_ReportHeight> {
  double _last = -1;

  void _report() {
    final height = context.size?.height ?? 0;
    if ((height - _last).abs() < 0.5) {
      return;
    }
    _last = height;
    widget.onHeight(height);
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _report();
      }
    });
    return widget.child;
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
        color: Color.alphaBlend(colors.warningSoft, colors.bg),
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
              maxLines: 4,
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
