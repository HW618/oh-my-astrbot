import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/features/chat/domain/queued_prompt.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/composer.dart';

/// Settled geometry reported by Android's native chat chrome after layout or
/// at the end of a `WindowInsetsAnimation`.
@immutable
class NativeChatMetrics {
  const NativeChatMetrics({
    this.topBarHeightDp = 0,
    this.composerHeightDp = 0,
    this.navBarBottomDp = 0,
    this.settledImeShiftDp = 0,
    this.imeVisible = false,
  });

  final double topBarHeightDp;
  final double composerHeightDp;
  final double navBarBottomDp;
  final double settledImeShiftDp;
  final bool imeVisible;

  factory NativeChatMetrics.fromMap(Map<Object?, Object?> map) {
    double readDouble(String key) {
      final value = map[key];
      if (value is num) {
        return value.toDouble();
      }
      return 0;
    }

    return NativeChatMetrics(
      topBarHeightDp: readDouble('topBarHeightDp'),
      composerHeightDp: readDouble('composerHeightDp'),
      navBarBottomDp: readDouble('navBarBottomDp'),
      settledImeShiftDp: readDouble('settledImeShiftDp'),
      imeVisible: (map['imeVisible'] as bool?) ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NativeChatMetrics &&
      topBarHeightDp == other.topBarHeightDp &&
      composerHeightDp == other.composerHeightDp &&
      navBarBottomDp == other.navBarBottomDp &&
      settledImeShiftDp == other.settledImeShiftDp &&
      imeVisible == other.imeVisible;

  @override
  int get hashCode => Object.hash(
        topBarHeightDp,
        composerHeightDp,
        navBarBottomDp,
        settledImeShiftDp,
        imeVisible,
      );
}

/// Coordinates Android's hardware-synchronized native top bar & composer with
/// Flutter's [ChatScreen].
///
/// On platforms without the native chrome implementation (iOS, desktop, web,
/// or headless widget tests), [attach] safely returns `false` and the chat
/// falls back to the pure-Flutter widgets.
class NativeChatChromeBridge {
  NativeChatChromeBridge({
    MethodChannel? channel,
    bool? enabled,
  })  : _channel = channel ?? defaultChannel,
        _enabled = enabled ??
            (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  static const MethodChannel defaultChannel =
      MethodChannel('oh_my_astrbot/native_chat_chrome');

  final MethodChannel _channel;
  final bool _enabled;

  final ValueNotifier<NativeChatMetrics> metrics =
      ValueNotifier<NativeChatMetrics>(const NativeChatMetrics());

  bool _attached = false;
  bool _disposed = false;

  bool? _lastActive;
  bool? _lastHideKeyboard;
  AppColors? _lastColors;
  bool? _lastIsDark;
  String? _lastTitle;
  String? _lastSubtitle;
  bool? _lastSending;
  bool? _lastListening;
  bool? _lastComposerEnabled;
  String? _lastHintText;
  String? _lastAttachmentSig;
  bool? _lastCanEnqueue;
  String? _lastQueueSig;

  VoidCallback? onMenuTap;
  VoidCallback? onSubtitleTap;
  VoidCallback? onMoreTap;
  ValueChanged<String>? onTextChanged;
  ValueChanged<String>? onSend;
  ValueChanged<String>? onEnqueue;
  VoidCallback? onStop;
  VoidCallback? onAttachTap;
  VoidCallback? onMicTap;
  ValueChanged<int>? onRemoveAttachment;
  VoidCallback? onQueueContinue;
  ValueChanged<int>? onQueueEdit;
  ValueChanged<int>? onQueueDelete;

  bool get isAttached => _attached;

  Future<bool> attach() async {
    if (!_enabled || _disposed) {
      return false;
    }
    if (_attached) {
      return true;
    }
    _channel.setMethodCallHandler(_handleNativeCall);
    try {
      final supported = await _channel.invokeMethod<bool>('attach') ?? false;
      if (_disposed) {
        _channel.setMethodCallHandler(null);
        return false;
      }
      _attached = supported;
      if (!supported) {
        _channel.setMethodCallHandler(null);
      }
      return supported;
    } on MissingPluginException {
      _channel.setMethodCallHandler(null);
      return false;
    } on PlatformException {
      _channel.setMethodCallHandler(null);
      return false;
    }
  }

  Future<void> setChromeActive({
    required bool active,
    bool hideKeyboard = true,
  }) async {
    if (!_attached || _disposed) {
      return;
    }
    if (_lastActive == active && (active || _lastHideKeyboard == hideKeyboard)) {
      return;
    }
    _lastActive = active;
    _lastHideKeyboard = hideKeyboard;
    await _invokeSafe('setChromeActive', {
      'active': active,
      'hideKeyboard': hideKeyboard,
    });
  }

  Future<void> updateTheme(AppColors colors, {required bool isDark}) async {
    if (!_attached || _disposed) {
      return;
    }
    if (identical(_lastColors, colors) && _lastIsDark == isDark) {
      return;
    }
    _lastColors = colors;
    _lastIsDark = isDark;
    await _invokeSafe('updateTheme', {
      'bg': colors.bg.toARGB32(),
      'surface': colors.surface.toARGB32(),
      'surfaceSoft': colors.surfaceSoft.toARGB32(),
      'ink': colors.ink.toARGB32(),
      'ink2': colors.ink2.toARGB32(),
      'muted': colors.muted.toARGB32(),
      'subtle': colors.subtle.toARGB32(),
      'line': colors.line.toARGB32(),
      'lineStrong': colors.lineStrong.toARGB32(),
      'accent': colors.accent.toARGB32(),
      'onAccent': colors.onAccent.toARGB32(),
      'danger': colors.danger.toARGB32(),
      'success': colors.success.toARGB32(),
      'isDark': isDark,
    });
  }

  Future<void> updateTopBar({
    required String title,
    required String subtitle,
  }) async {
    if (!_attached || _disposed) {
      return;
    }
    if (_lastTitle == title && _lastSubtitle == subtitle) {
      return;
    }
    _lastTitle = title;
    _lastSubtitle = subtitle;
    await _invokeSafe('updateTopBar', {
      'title': title,
      'subtitle': subtitle,
    });
  }

  Future<void> updateComposerState({
    required bool sending,
    required bool listening,
    required bool enabled,
    required String hintText,
    required List<ComposerAttachment> attachments,
    bool canEnqueue = false,
    List<QueuedPrompt> queue = const [],
    QueuePhase queuePhase = QueuePhase.idle,
    String? queuePauseReason,
  }) async {
    if (!_attached || _disposed) {
      return;
    }
    final sig = _attachmentSignature(attachments);
    final queueSig = _queueSignature(queue, queuePhase, queuePauseReason);
    if (_lastSending == sending &&
        _lastListening == listening &&
        _lastComposerEnabled == enabled &&
        _lastHintText == hintText &&
        _lastAttachmentSig == sig &&
        _lastCanEnqueue == canEnqueue &&
        _lastQueueSig == queueSig) {
      return;
    }
    _lastSending = sending;
    _lastListening = listening;
    _lastComposerEnabled = enabled;
    _lastHintText = hintText;
    _lastAttachmentSig = sig;
    _lastCanEnqueue = canEnqueue;
    _lastQueueSig = queueSig;
    await _invokeSafe('updateComposerState', {
      'sending': sending,
      'listening': listening,
      'enabled': enabled,
      'hintText': hintText,
      'canEnqueue': canEnqueue,
      'queuePhase': queuePhase.name,
      'queuePauseReason': queuePauseReason,
      'queue': [
        for (final item in queue)
          {
            'id': item.id,
            'summary': item.summary,
            'attachmentCount': item.attachments.length,
          },
      ],
      'attachments': [
        for (final item in attachments)
          {
            'name': item.name,
            'localPath': item.localPath,
            'isImage': item.isImage,
            'uploading': item.uploading,
            'uploaded': item.ref != null,
            'hasError': item.error != null,
          },
      ],
    });
  }

  Future<void> setText(String text, {int? selectionOffset}) async {
    if (!_attached || _disposed) {
      return;
    }
    await _invokeSafe('setText', {
      'text': text,
      if (selectionOffset != null) 'selectionOffset': selectionOffset,
    });
  }

  Future<void> focusComposer({bool showKeyboard = true}) async {
    if (!_attached || _disposed) {
      return;
    }
    await _invokeSafe('focusComposer', {'showKeyboard': showKeyboard});
  }

  Future<void> hideKeyboard({bool clearFocus = true}) async {
    if (!_attached || _disposed) {
      return;
    }
    await _invokeSafe('hideKeyboard', {'clearFocus': clearFocus});
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    if (_attached) {
      _channel.setMethodCallHandler(null);
      _attached = false;
    }
    metrics.dispose();
  }

  Future<void> _invokeSafe(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Ignore if platform side detached during teardown.
    } on PlatformException {
      // Ignore transient lifecycle exceptions during teardown.
    }
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (_disposed) {
      return null;
    }
    switch (call.method) {
      case 'onMetricsChanged':
        final raw = call.arguments;
        if (raw is Map<Object?, Object?>) {
          final next = NativeChatMetrics.fromMap(raw);
          if (next != metrics.value) {
            metrics.value = next;
          }
        }
      case 'onMenuTap':
        onMenuTap?.call();
      case 'onSubtitleTap':
        onSubtitleTap?.call();
      case 'onMoreTap':
        onMoreTap?.call();
      case 'onTextChanged':
        onTextChanged?.call((call.arguments as String?) ?? '');
      case 'onSend':
        onSend?.call((call.arguments as String?) ?? '');
      case 'onEnqueue':
        onEnqueue?.call((call.arguments as String?) ?? '');
      case 'onStop':
        onStop?.call();
      case 'onQueueContinue':
        onQueueContinue?.call();
      case 'onQueueEdit':
        final editIndex = call.arguments;
        if (editIndex is int) {
          onQueueEdit?.call(editIndex);
        }
      case 'onQueueDelete':
        final deleteIndex = call.arguments;
        if (deleteIndex is int) {
          onQueueDelete?.call(deleteIndex);
        }
      case 'onAttachTap':
        onAttachTap?.call();
      case 'onMicTap':
        onMicTap?.call();
      case 'onRemoveAttachment':
        final index = call.arguments;
        if (index is int) {
          onRemoveAttachment?.call(index);
        }
    }
    return null;
  }

  String _queueSignature(
    List<QueuedPrompt> items,
    QueuePhase phase,
    String? pauseReason,
  ) {
    final buffer = StringBuffer()
      ..write(phase.name)
      ..write('|')
      ..write(pauseReason ?? '')
      ..write('|');
    for (final item in items) {
      buffer
        ..write(item.id)
        ..write(':')
        ..write(item.summary)
        ..write(':')
        ..write(item.attachments.length)
        ..write(';');
    }
    return buffer.toString();
  }

  String _attachmentSignature(List<ComposerAttachment> items) {
    if (items.isEmpty) {
      return '';
    }
    final buffer = StringBuffer();
    for (final item in items) {
      buffer
        ..write(item.name)
        ..write('|')
        ..write(item.localPath ?? '')
        ..write('|')
        ..write(item.isImage ? '1' : '0')
        ..write(item.uploading ? '1' : '0')
        ..write(item.ref != null ? '1' : '0')
        ..write(item.error != null ? '1' : '0')
        ..write(';');
    }
    return buffer.toString();
  }
}
