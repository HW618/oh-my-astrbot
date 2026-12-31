import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/core/models/activity_display.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/artifact_card.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/chat_activity.dart';
import 'package:oh_my_astrbot/shared/utils/formatters.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';
import 'package:oh_my_astrbot/shared/widgets/markdown_message.dart';

class MessageListView extends StatefulWidget {
  const MessageListView({
    super.key,
    required this.messages,
    required this.scrollController,
    required this.activityDisplay,
    this.recoveryPhase = ChatRecoveryPhase.none,
    this.serverRunning = false,
    this.imageHeaders,
    this.onRegenerate,
    this.onResume,
    this.onEditUser,
    this.topPadding = 0,
    this.bottomPadding = 0,
  });

  final List<ChatMessage> messages;
  final ScrollController scrollController;
  final ActivityDisplay activityDisplay;
  final ChatRecoveryPhase recoveryPhase;
  final bool serverRunning;
  final Map<String, String>? imageHeaders;
  final ValueChanged<ChatMessage>? onRegenerate;
  final ValueChanged<ChatMessage>? onResume;
  final ValueChanged<ChatMessage>? onEditUser;
  final double topPadding;
  final double bottomPadding;

  @override
  State<MessageListView> createState() => _MessageListViewState();
}

class _AssistantHeaderItem {
  const _AssistantHeaderItem({
    required this.key,
    required this.message,
  });

  final ValueKey<String> key;
  final ChatMessage message;
}

class _AssistantChunkItem {
  const _AssistantChunkItem({
    required this.key,
    required this.data,
    required this.bottomPadding,
  });

  final ValueKey<String> key;
  final String data;
  final double bottomPadding;
}

class _AssistantBlockItem {
  const _AssistantBlockItem({
    required this.key,
    required this.block,
    required this.streaming,
  });

  final ValueKey<String> key;
  final Object block;
  final bool streaming;
}

class _AssistantFooterItem {
  const _AssistantFooterItem({
    required this.key,
    required this.message,
    required this.isLast,
    required this.hasEmbeddedArtifact,
    required this.hasVisibleActivity,
  });

  final ValueKey<String> key;
  final ChatMessage message;
  final bool isLast;
  final bool hasEmbeddedArtifact;
  final bool hasVisibleActivity;
}

bool _hasNonWhitespace(String text) {
  final length = text.length;
  for (var i = 0; i < length; i++) {
    final c = text.codeUnitAt(i);
    if (c != 0x20 && c != 0x0A && c != 0x0D && c != 0x09) {
      return text.substring(i).trimLeft().isNotEmpty;
    }
  }
  return false;
}

class _MessageListViewState extends State<MessageListView> {
  static const int _virtualChunkSize = 360;

  List<ChatMessage>? _lastMessages;
  ActivityDisplay? _lastActivityDisplay;
  List<Object> _items = const [];
  Map<Key, int> _itemKeyIndices = const {};
  int _lastTailItemStart = 0;
  final Map<String, MarkdownBlockSplit> _chunkSplits = {};

  static bool _sameLocalDay(DateTime a, DateTime b) {
    final la = a.toLocal();
    final lb = b.toLocal();
    return la.year == lb.year && la.month == lb.month && la.day == lb.day;
  }

  void _appendMessageItems({
    required ChatMessage message,
    required bool isLast,
    required List<Object> items,
    required Map<Key, int> keyIndices,
    required Set<String> activeSplitKeys,
  }) {
    if (message.isAssistant) {
      final blocks = _buildAssistantBlocks(
        message,
        widget.activityDisplay,
      );
      final blockSplits = <int, MarkdownBlockSplit>{};
      var hasMultiChunk = false;
      for (var bi = 0; bi < blocks.length; bi++) {
        final block = blocks[bi];
        if (block is TextPart && _hasNonWhitespace(block.text)) {
          final splitKey = '${message.id}::b$bi';
          activeSplitKeys.add(splitKey);
          final split = _chunkSplits[splitKey] = splitMarkdownBlocksIncremental(
            block.text,
            previous: _chunkSplits[splitKey],
            targetChunkSize: _virtualChunkSize,
          );
          blockSplits[bi] = split;
          if (split.prefixChunks.isNotEmpty) {
            hasMultiChunk = true;
          }
        }
      }

      if (hasMultiChunk) {
        final headerKey = ValueKey<String>('${message.id}::hdr');
        keyIndices[headerKey] = items.length;
        items.add(_AssistantHeaderItem(key: headerKey, message: message));

        final hasEmbeddedArtifact =
            message.parts.any((part) => part is ArtifactPart);
        final hasVisibleActivity = blocks.any((block) => block is ChatActivity);

        for (var bi = 0; bi < blocks.length; bi++) {
          final block = blocks[bi];
          if (block is TextPart && _hasNonWhitespace(block.text)) {
            final split = blockSplits[bi]!;
            final count = split.length;
            for (var ci = 0; ci < count; ci++) {
              final chunkKey = ValueKey<String>('${message.id}::b$bi::c$ci');
              keyIndices[chunkKey] = items.length;
              items.add(
                _AssistantChunkItem(
                  key: chunkKey,
                  data: split.chunkAt(ci),
                  bottomPadding: ci < count - 1 ? 11.0 : 0.0,
                ),
              );
            }
          } else if (block is TextPart) {
            continue;
          } else {
            final blockKey = ValueKey<String>('${message.id}::b$bi');
            keyIndices[blockKey] = items.length;
            items.add(
              _AssistantBlockItem(
                key: blockKey,
                block: block,
                streaming: message.streaming,
              ),
            );
          }
        }

        final footerKey = ValueKey<String>('${message.id}::ftr');
        keyIndices[footerKey] = items.length;
        items.add(
          _AssistantFooterItem(
            key: footerKey,
            message: message,
            isLast: isLast,
            hasEmbeddedArtifact: hasEmbeddedArtifact,
            hasVisibleActivity: hasVisibleActivity,
          ),
        );
        return;
      }
    }

    keyIndices[ValueKey<String>(message.id)] = items.length;
    items.add(message);
  }

  bool _canUseTailFastPath(List<ChatMessage> messages) {
    final previous = _lastMessages;
    if (previous == null ||
        _lastActivityDisplay != widget.activityDisplay ||
        messages.isEmpty ||
        messages.length != previous.length) {
      return false;
    }
    final lastIdx = messages.length - 1;
    for (var i = 0; i < lastIdx; i++) {
      if (!identical(messages[i], previous[i])) {
        return false;
      }
    }
    final oldLast = previous[lastIdx];
    final newLast = messages[lastIdx];
    return oldLast.id == newLast.id &&
        _sameLocalDay(oldLast.createdAt, newLast.createdAt);
  }

  List<Object> _buildItems(List<ChatMessage> messages) {
    if (identical(messages, _lastMessages) &&
        _lastActivityDisplay == widget.activityDisplay) {
      return _items;
    }

    if (_canUseTailFastPath(messages)) {
      _lastMessages = messages;
      final tailMessage = messages.last;
      final newTailItems = <Object>[];
      final newTailIndices = <Key, int>{};
      final activeTailSplitKeys = <String>{};
      _appendMessageItems(
        message: tailMessage,
        isLast: true,
        items: newTailItems,
        keyIndices: newTailIndices,
        activeSplitKeys: activeTailSplitKeys,
      );

      final items = _items;
      final keyIndices = _itemKeyIndices;
      final start = _lastTailItemStart;
      final oldTailLen = items.length - start;
      if (oldTailLen == newTailItems.length) {
        List<Key>? removedKeys;
        for (var i = 0; i < oldTailLen; i++) {
          final existingKey = _keyOfItem(items[start + i]);
          final next = newTailItems[i];
          items[start + i] = next;
          if (existingKey != _keyOfItem(next)) {
            (removedKeys ??= <Key>[]).add(existingKey);
          }
        }
        if (removedKeys != null) {
          for (final oldKey in removedKeys) {
            keyIndices.remove(oldKey);
          }
          for (final entry in newTailIndices.entries) {
            keyIndices[entry.key] = start + entry.value;
          }
        }
      } else {
        for (var i = start; i < items.length; i++) {
          keyIndices.remove(_keyOfItem(items[i]));
        }
        items.length = start;
        items.addAll(newTailItems);
        for (final entry in newTailIndices.entries) {
          keyIndices[entry.key] = start + entry.value;
        }
      }
      if (tailMessage.isAssistant) {
        final tailPrefix = '${tailMessage.id}::';
        _chunkSplits.removeWhere(
          (key, _) =>
              key.startsWith(tailPrefix) && !activeTailSplitKeys.contains(key),
        );
      }
      return items;
    }

    _lastMessages = messages;
    _lastActivityDisplay = widget.activityDisplay;
    final items = <Object>[];
    final keyIndices = <Key, int>{};
    final activeSplitKeys = <String>{};
    DateTime? previousDay;
    var lastTailStart = 0;
    for (var i = 0; i < messages.length; i++) {
      final message = messages[i];
      final local = message.createdAt.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      if (previousDay == null || day != previousDay) {
        keyIndices[ValueKey<int>(day.millisecondsSinceEpoch)] = items.length;
        items.add(message.createdAt);
        previousDay = day;
      }
      if (i == messages.length - 1) {
        lastTailStart = items.length;
      }
      _appendMessageItems(
        message: message,
        isLast: i == messages.length - 1,
        items: items,
        keyIndices: keyIndices,
        activeSplitKeys: activeSplitKeys,
      );
    }
    _chunkSplits.removeWhere((key, _) => !activeSplitKeys.contains(key));
    _lastTailItemStart = lastTailStart;
    _itemKeyIndices = keyIndices;
    return _items = items;
  }

  static Key _keyOfItem(Object item) {
    if (item is _AssistantHeaderItem) return item.key;
    if (item is _AssistantChunkItem) return item.key;
    if (item is _AssistantBlockItem) return item.key;
    if (item is _AssistantFooterItem) return item.key;
    if (item is DateTime) {
      final local = item.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      return ValueKey<int>(day.millisecondsSinceEpoch);
    }
    return ValueKey<String>((item as ChatMessage).id);
  }

  @override
  Widget build(BuildContext context) {
    final items = _buildItems(widget.messages);

    // A recovery started before any assistant bubble exists (cold start with
    // only the user message restored) still needs to show its status, so it
    // gets a trailing row of its own instead of being attached to a message.
    final lastMsg = widget.messages.isEmpty ? null : widget.messages.last;
    final standaloneRecovery = widget.recoveryPhase != ChatRecoveryPhase.none &&
        (lastMsg == null || lastMsg.isUser);
    final extra = standaloneRecovery ? 1 : 0;
    final totalCount = items.length + extra;

    // Reverse (bottom-anchored) keeps scroll offset 0.0 pinned directly above
    // the composer so keyboard resizes, composer height changes, and initial
    // session loads stay synchronized on every frame without jump timers.
    return SelectionArea(
      child: ListView.builder(
        controller: widget.scrollController,
        reverse: true,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(
          16,
          12 + widget.topPadding,
          16,
          10 + widget.bottomPadding,
        ),
        itemCount: totalCount,
        findChildIndexCallback: (key) {
          if (standaloneRecovery &&
              key == const ValueKey<String>('__standalone_recovery__')) {
            return 0;
          }
          final itemIndex = _itemKeyIndices[key];
          if (itemIndex == null) {
            return null;
          }
          return items.length - 1 - itemIndex + extra;
        },
        itemBuilder: (context, index) {
          if (standaloneRecovery && index == 0) {
            return Padding(
              key: const ValueKey<String>('__standalone_recovery__'),
              padding: const EdgeInsets.only(bottom: 12),
              child: ChatRecoveryStatus(
                phase: widget.recoveryPhase,
                serverRunning: widget.serverRunning,
              ),
            );
          }
          final itemIndex = items.length - 1 - (index - extra);
          final item = items[itemIndex];
          if (item is DateTime) {
            final local = item.toLocal();
            final day = DateTime(local.year, local.month, local.day);
            return _DayDivider(
              key: ValueKey<int>(day.millisecondsSinceEpoch),
              date: item,
            );
          }
          if (item is _AssistantHeaderItem) {
            return RepaintBoundary(
              key: item.key,
              child: _MemoizedAssistantHeaderRow(
                message: item.message,
                onRegenerate: widget.onRegenerate,
              ),
            );
          }
          if (item is _AssistantChunkItem) {
            return RepaintBoundary(
              key: item.key,
              child: _MemoizedMarkdownChunkRow(
                data: item.data,
                bottomPadding: item.bottomPadding,
              ),
            );
          }
          if (item is _AssistantBlockItem) {
            return RepaintBoundary(
              key: item.key,
              child: _AssistantBlockTile(
                block: item.block,
                streaming: item.streaming,
                activityDisplay: widget.activityDisplay,
                imageHeaders: widget.imageHeaders,
              ),
            );
          }
          if (item is _AssistantFooterItem) {
            return RepaintBoundary(
              key: item.key,
              child: _AssistantFooter(
                message: item.message,
                isLast: item.isLast,
                hasEmbeddedArtifact: item.hasEmbeddedArtifact,
                hasVisibleActivity: item.hasVisibleActivity,
                recoveryPhase: widget.recoveryPhase,
                serverRunning: widget.serverRunning,
                onResume: widget.onResume,
              ),
            );
          }
          final message = item as ChatMessage;
          final isLast = itemIndex == items.length - 1;
          return RepaintBoundary(
            key: ValueKey<String>(message.id),
            child: _MemoizedMessageRow(
              message: message,
              activityDisplay: widget.activityDisplay,
              recoveryPhase: widget.recoveryPhase,
              serverRunning: widget.serverRunning,
              imageHeaders: widget.imageHeaders,
              isLast: isLast,
              onRegenerate: widget.onRegenerate,
              onResume: widget.onResume,
              onEditUser: widget.onEditUser,
            ),
          );
        },
      ),
    );
  }
}

class _MemoizedAssistantHeaderRow extends StatefulWidget {
  const _MemoizedAssistantHeaderRow({
    required this.message,
    this.onRegenerate,
  });

  final ChatMessage message;
  final ValueChanged<ChatMessage>? onRegenerate;

  @override
  State<_MemoizedAssistantHeaderRow> createState() =>
      _MemoizedAssistantHeaderRowState();
}

class _MemoizedAssistantHeaderRowState
    extends State<_MemoizedAssistantHeaderRow> {
  Widget? _cached;
  AppColors? _lastColors;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colors = AppColors.of(context);
    if (!identical(colors, _lastColors)) {
      _lastColors = colors;
      _cached = null;
    }
  }

  @override
  void didUpdateWidget(covariant _MemoizedAssistantHeaderRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _latestText = widget.message.text;
    if (widget.message.streaming != oldWidget.message.streaming ||
        widget.message.modelName != oldWidget.message.modelName ||
        widget.message.createdAt != oldWidget.message.createdAt ||
        widget.message.id != oldWidget.message.id ||
        widget.onRegenerate != oldWidget.onRegenerate ||
        (!widget.message.streaming &&
            !identical(widget.message, oldWidget.message))) {
      _cached = null;
    }
  }

  late String _latestText = widget.message.text;

  @override
  Widget build(BuildContext context) {
    _latestText = widget.message.text;
    return _cached ??= Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 11),
      child: _AssistantHeader(
        message: widget.message,
        onRegenerate: widget.onRegenerate,
        copyTextGetter: () => _latestText,
      ),
    );
  }
}

class _MemoizedMarkdownChunkRow extends StatefulWidget {
  const _MemoizedMarkdownChunkRow({
    required this.data,
    required this.bottomPadding,
  });

  final String data;
  final double bottomPadding;

  @override
  State<_MemoizedMarkdownChunkRow> createState() =>
      _MemoizedMarkdownChunkRowState();
}

class _MemoizedMarkdownChunkRowState extends State<_MemoizedMarkdownChunkRow> {
  Widget? _cached;
  AppColors? _lastColors;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colors = AppColors.of(context);
    if (!identical(colors, _lastColors)) {
      _lastColors = colors;
      _cached = null;
    }
  }

  @override
  void didUpdateWidget(covariant _MemoizedMarkdownChunkRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.data != oldWidget.data ||
        widget.bottomPadding != oldWidget.bottomPadding) {
      _cached = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return _cached ??= Padding(
      padding: EdgeInsets.only(bottom: widget.bottomPadding),
      child: MarkdownChunkView(
        data: widget.data,
        selectable: false,
      ),
    );
  }
}

class _MemoizedMessageRow extends StatefulWidget {
  const _MemoizedMessageRow({
    required this.message,
    required this.activityDisplay,
    required this.recoveryPhase,
    required this.serverRunning,
    required this.imageHeaders,
    required this.isLast,
    required this.onRegenerate,
    required this.onResume,
    required this.onEditUser,
  });

  final ChatMessage message;
  final ActivityDisplay activityDisplay;
  final ChatRecoveryPhase recoveryPhase;
  final bool serverRunning;
  final Map<String, String>? imageHeaders;
  final bool isLast;
  final ValueChanged<ChatMessage>? onRegenerate;
  final ValueChanged<ChatMessage>? onResume;
  final ValueChanged<ChatMessage>? onEditUser;

  @override
  State<_MemoizedMessageRow> createState() => _MemoizedMessageRowState();
}

class _MemoizedMessageRowState extends State<_MemoizedMessageRow> {
  Widget? _cached;
  AppColors? _lastColors;
  double? _lastWidth;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colors = AppColors.of(context);
    final width =
        widget.message.isUser ? MediaQuery.sizeOf(context).width : 0.0;
    if (!identical(colors, _lastColors) ||
        (widget.message.isUser && width != _lastWidth)) {
      _lastColors = colors;
      _lastWidth = width;
      _cached = null;
    }
  }

  @override
  void didUpdateWidget(covariant _MemoizedMessageRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final recoveryChanged = widget.isLast &&
        (widget.recoveryPhase != oldWidget.recoveryPhase ||
            widget.serverRunning != oldWidget.serverRunning);
    if (!identical(widget.message, oldWidget.message) ||
        widget.activityDisplay != oldWidget.activityDisplay ||
        widget.isLast != oldWidget.isLast ||
        recoveryChanged ||
        !identical(widget.imageHeaders, oldWidget.imageHeaders) ||
        widget.onRegenerate != oldWidget.onRegenerate ||
        widget.onResume != oldWidget.onResume ||
        widget.onEditUser != oldWidget.onEditUser) {
      _cached = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return _cached ??= MessageView(
      message: widget.message,
      activityDisplay: widget.activityDisplay,
      recoveryPhase: widget.recoveryPhase,
      serverRunning: widget.serverRunning,
      imageHeaders: widget.imageHeaders,
      isLast: widget.isLast,
      onRegenerate: widget.onRegenerate,
      onResume: widget.onResume,
      onEditUser: widget.onEditUser,
    );
  }
}

class _DayDivider extends StatelessWidget {
  const _DayDivider({super.key, required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Expanded(child: Container(height: 1, color: colors.line)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              formatDayDivider(date),
              style: TextStyle(
                fontSize: 10.5,
                color: colors.subtle,
                letterSpacing: 0.2,
              ),
            ),
          ),
          Expanded(child: Container(height: 1, color: colors.line)),
        ],
      ),
    );
  }
}

class MessageView extends StatelessWidget {
  const MessageView({
    super.key,
    required this.message,
    required this.activityDisplay,
    this.recoveryPhase = ChatRecoveryPhase.none,
    this.serverRunning = false,
    this.imageHeaders,
    this.isLast = false,
    this.onRegenerate,
    this.onResume,
    this.onEditUser,
  });

  final ChatMessage message;
  final ActivityDisplay activityDisplay;
  final ChatRecoveryPhase recoveryPhase;
  final bool serverRunning;
  final Map<String, String>? imageHeaders;
  final bool isLast;
  final ValueChanged<ChatMessage>? onRegenerate;
  final ValueChanged<ChatMessage>? onResume;
  final ValueChanged<ChatMessage>? onEditUser;

  @override
  Widget build(BuildContext context) {
    if (message.isUser) {
      return _UserMessage(
        message: message,
        imageHeaders: imageHeaders,
        onEditUser: onEditUser,
      );
    }
    return _AssistantMessage(
      message: message,
      activityDisplay: activityDisplay,
      recoveryPhase: recoveryPhase,
      serverRunning: serverRunning,
      imageHeaders: imageHeaders,
      isLast: isLast,
      onRegenerate: onRegenerate,
      onResume: onResume,
    );
  }
}

class _UserMessage extends StatelessWidget {
  const _UserMessage({
    required this.message,
    this.imageHeaders,
    this.onEditUser,
  });

  final ChatMessage message;
  final Map<String, String>? imageHeaders;
  final ValueChanged<ChatMessage>? onEditUser;

  Future<void> _showActions(BuildContext context) async {
    final colors = AppColors.of(context);
    await showInstantModalSheet<void>(
      context: context,
      backgroundColor: colors.bg,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.copy_rounded, color: colors.muted),
                title: const Text('复制文本'),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: message.text));
                  Navigator.pop(sheetContext);
                  showAppSnack(context, '已复制');
                },
              ),
              if (!message.id.startsWith('local-'))
                ListTile(
                  leading: Icon(Icons.edit_outlined, color: colors.muted),
                  title: const Text('编辑重发'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    onEditUser?.call(message);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final hasImages = message.imageParts.isNotEmpty;
    return SelectionContainer.disabled(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16, top: 4),
        child: Align(
          alignment: Alignment.centerRight,
          child: GestureDetector(
            onLongPress: () => _showActions(context),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.84,
              ),
              child: Container(
                padding: const EdgeInsets.fromLTRB(15, 12, 15, 13),
                decoration: BoxDecoration(
                  color: colors.userBubble,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(20),
                    topRight: Radius.circular(20),
                    bottomLeft: Radius.circular(20),
                    bottomRight: Radius.circular(6),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasImages) ...[
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final image in message.imageParts)
                            _AttachmentImage(
                              attachment: image.attachment,
                              headers: imageHeaders,
                            ),
                        ],
                      ),
                      if (message.text.trim().isNotEmpty)
                        const SizedBox(height: 8),
                    ],
                    if (message.text.trim().isNotEmpty)
                      Text(
                        message.text,
                        style: TextStyle(
                          fontSize: 15.2,
                          height: 1.55,
                          color: colors.ink,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

List<Object> _buildAssistantBlocks(
  ChatMessage message,
  ActivityDisplay activityDisplay,
) {
  final parts = message.parts;
  if (activityDisplay == ActivityDisplay.hidden) {
    return [
      for (final part in parts)
        if (part is! ReasoningPart && part is! ToolCallPart) part,
    ];
  }
  final blocks = <Object>[];
  final steps = <ActivityStep>[];
  void flush() {
    if (steps.isEmpty) {
      return;
    }
    blocks.add(ChatActivity(steps: List.unmodifiable(steps)));
    steps.clear();
  }

  for (var index = 0; index < parts.length; index++) {
    final part = parts[index];
    if (part is ReasoningPart) {
      steps.add(
        ActivityStep.reasoning(
          key: '${message.id}-r$index',
          text: part.text,
          durationMs: part.durationMs,
        ),
      );
    } else if (part is ToolCallPart) {
      steps.add(
        ActivityStep.tool(
          key: '${message.id}-t$index-${part.call.id}',
          call: part.call,
        ),
      );
    } else if (part is TextPart && !_hasNonWhitespace(part.text)) {
      // An empty text part must not split the activity block.
    } else {
      flush();
      blocks.add(part);
    }
  }
  flush();
  return blocks;
}

class _AssistantHeader extends StatelessWidget {
  const _AssistantHeader({
    required this.message,
    this.onRegenerate,
    this.copyTextGetter,
  });

  final ChatMessage message;
  final ValueChanged<ChatMessage>? onRegenerate;
  final String Function()? copyTextGetter;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      children: [
        const AppLogo(size: 28),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'AstrBot',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.ink,
                ),
              ),
              Text(
                [
                  if (message.modelName?.trim().isNotEmpty == true)
                    message.modelName!,
                  formatMessageHeaderTime(message.createdAt),
                ].join(' · '),
                style: TextStyle(
                  fontSize: 10.5,
                  color: colors.subtle,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
        _MessageAction(
          icon: Icons.copy_rounded,
          tooltip: '复制 Markdown',
          onTap: () {
            Clipboard.setData(
              ClipboardData(text: copyTextGetter?.call() ?? message.text),
            );
            showAppSnack(context, '已复制 Markdown');
          },
        ),
        if (!message.streaming && _hasNonWhitespace(message.text))
          _ReadAloudAction(text: message.text),
        if (!message.streaming &&
            onRegenerate != null &&
            !message.id.startsWith('local-'))
          _MessageAction(
            icon: Icons.refresh_rounded,
            tooltip: '重新生成',
            onTap: () => onRegenerate!(message),
          ),
      ],
    );
  }
}

class _AssistantBlockTile extends StatelessWidget {
  const _AssistantBlockTile({
    required this.block,
    required this.streaming,
    required this.activityDisplay,
    this.imageHeaders,
  });

  final Object block;
  final bool streaming;
  final ActivityDisplay activityDisplay;
  final Map<String, String>? imageHeaders;

  @override
  Widget build(BuildContext context) {
    if (block is ChatActivity) {
      return ChatActivityGroup(
        activity: block as ChatActivity,
        streaming: streaming,
        display: activityDisplay,
      );
    }
    if (block is TextPart) {
      final textPart = block as TextPart;
      if (!_hasNonWhitespace(textPart.text)) {
        return const SizedBox.shrink();
      }
      return MarkdownMessage(
        data: textPart.text,
        selectable: false,
      );
    }
    if (block is ImagePart) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: _AttachmentImage(
          attachment: (block as ImagePart).attachment,
          headers: imageHeaders,
          large: true,
        ),
      );
    }
    if (block is ArtifactPart) {
      return ArtifactCard(artifact: (block as ArtifactPart).artifact);
    }
    if (block is ErrorPart) {
      return _ErrorBox(message: (block as ErrorPart).message);
    }
    return const SizedBox.shrink();
  }
}

class _AssistantFooter extends StatelessWidget {
  const _AssistantFooter({
    required this.message,
    required this.isLast,
    required this.hasEmbeddedArtifact,
    required this.hasVisibleActivity,
    required this.recoveryPhase,
    required this.serverRunning,
    this.onResume,
  });

  final ChatMessage message;
  final bool isLast;
  final bool hasEmbeddedArtifact;
  final bool hasVisibleActivity;
  final ChatRecoveryPhase recoveryPhase;
  final bool serverRunning;
  final ValueChanged<ChatMessage>? onResume;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final parts = message.parts;
    final hasText = _hasNonWhitespace(message.text);
    final isThinkingEmpty =
        message.streaming && !hasText && !hasVisibleActivity;
    final derivedArtifacts =
        hasEmbeddedArtifact ? const <ArtifactDocument>[] : message.artifacts;
    final showEmptyNotice = !message.streaming &&
        !message.stopped &&
        !hasText &&
        !hasVisibleActivity &&
        !parts.any((part) => part is ErrorPart);
    final showRecovery = isLast &&
        recoveryPhase != ChatRecoveryPhase.none &&
        (!message.streaming || recoveryPhase == ChatRecoveryPhase.visible);

    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 4 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showEmptyNotice)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 2),
              child: Text(
                '没有生成内容',
                style: TextStyle(
                  fontSize: 13,
                  color: colors.muted,
                ),
              ),
            ),
          if (isThinkingEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 2),
              child: Row(
                children: [
                  const LoadingDots(),
                  const SizedBox(width: 8),
                  Text(
                    '正在生成…',
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.muted,
                    ),
                  ),
                ],
              ),
            ),
          if (showRecovery)
            ChatRecoveryStatus(
              phase: recoveryPhase,
              serverRunning: serverRunning,
            ),
          for (final artifact in derivedArtifacts)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: ArtifactCard(artifact: artifact),
            ),
          if (message.stopped)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Container(
                padding: const EdgeInsets.fromLTRB(11, 8, 8, 8),
                decoration: BoxDecoration(
                  color: colors.surfaceSoft,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: colors.line),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.stop_circle_outlined,
                      size: 15,
                      color: colors.muted,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '已停止生成',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.muted,
                        ),
                      ),
                    ),
                    if (onResume != null)
                      TextButton(
                        onPressed: () => onResume!(message),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(52, 30),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text(
                          '继续生成',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AssistantMessage extends StatelessWidget {
  const _AssistantMessage({
    required this.message,
    required this.activityDisplay,
    this.recoveryPhase = ChatRecoveryPhase.none,
    this.serverRunning = false,
    this.imageHeaders,
    required this.isLast,
    this.onRegenerate,
    this.onResume,
  });

  final ChatMessage message;
  final ActivityDisplay activityDisplay;
  final ChatRecoveryPhase recoveryPhase;
  final bool serverRunning;
  final Map<String, String>? imageHeaders;
  final bool isLast;
  final ValueChanged<ChatMessage>? onRegenerate;
  final ValueChanged<ChatMessage>? onResume;

  @override
  Widget build(BuildContext context) {
    final parts = message.parts;
    final hasEmbeddedArtifact = parts.any((part) => part is ArtifactPart);
    final blocks = _buildAssistantBlocks(message, activityDisplay);
    final hasVisibleActivity = blocks.any((block) => block is ChatActivity);

    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AssistantHeader(
            message: message,
            onRegenerate: onRegenerate,
          ),
          const SizedBox(height: 11),
          for (final block in blocks)
            _AssistantBlockTile(
              block: block,
              streaming: message.streaming,
              activityDisplay: activityDisplay,
              imageHeaders: imageHeaders,
            ),
          _AssistantFooter(
            message: message,
            isLast: isLast,
            hasEmbeddedArtifact: hasEmbeddedArtifact,
            hasVisibleActivity: hasVisibleActivity,
            recoveryPhase: recoveryPhase,
            serverRunning: serverRunning,
            onResume: onResume,
          ),
        ],
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 2, bottom: 4),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: colors.dangerSoft,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: colors.danger.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 16, color: colors.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: colors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AttachmentImage extends StatelessWidget {
  const _AttachmentImage({
    required this.attachment,
    this.headers,
    this.large = false,
  });

  final AttachmentRef attachment;
  final Map<String, String>? headers;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final size = large ? 180.0 : 112.0;
    final cachePx =
        (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(112, 720);
    final path = attachment.localPath;
    final remoteUrl = attachment.remoteUrl;

    Widget? buildNetwork() {
      if (remoteUrl == null) {
        return null;
      }
      return Image.network(
        remoteUrl,
        headers: headers,
        fit: BoxFit.cover,
        cacheWidth: cachePx,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
      );
    }

    Widget? image;
    if (path != null && path.isNotEmpty) {
      image = Image.file(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: cachePx,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) =>
            buildNetwork() ?? const SizedBox.shrink(),
      );
    } else {
      image = buildNetwork();
    }
    if (image == null) {
      return const SizedBox.shrink();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: Container(
        width: size,
        height: size,
        color: colors.surfaceSoft,
        child: image,
      ),
    );
  }
}

class _MessageAction extends StatelessWidget {
  const _MessageAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: 16, color: colors.subtle),
        ),
      ),
    );
  }
}

class _ReadAloudAction extends ConsumerWidget {
  const _ReadAloudAction({required this.text});

  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _MessageAction(
      icon: Icons.volume_up_outlined,
      tooltip: '朗读',
      onTap: () async {
        final started = await ref.read(ttsServiceProvider).toggle(text);
        if (context.mounted) {
          showAppSnack(context, started ? '开始朗读' : '已停止朗读');
        }
      },
    );
  }
}
