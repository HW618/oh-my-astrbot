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

class _MessageListViewState extends State<MessageListView> {
  List<ChatMessage>? _lastMessages;
  List<Object> _items = const [];
  Map<Key, int> _itemKeyIndices = const {};

  List<Object> _buildItems(List<ChatMessage> messages) {
    if (identical(messages, _lastMessages)) {
      return _items;
    }
    _lastMessages = messages;
    final items = <Object>[];
    final keyIndices = <Key, int>{};
    DateTime? previousDay;
    for (final message in messages) {
      final local = message.createdAt.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      if (previousDay == null || day != previousDay) {
        keyIndices[ValueKey<int>(day.millisecondsSinceEpoch)] = items.length;
        items.add(message.createdAt);
        previousDay = day;
      }
      keyIndices[ValueKey<String>(message.id)] = items.length;
      items.add(message);
    }
    _itemKeyIndices = keyIndices;
    return _items = items;
  }

  @override
  Widget build(BuildContext context) {
    final items = _buildItems(widget.messages);

    // A recovery started before any assistant bubble exists (cold start with
    // only the user message restored) still needs to show its status, so it
    // gets a trailing row of its own instead of being attached to a message.
    final standaloneRecovery = widget.recoveryPhase != ChatRecoveryPhase.none &&
        (items.isEmpty ||
            (items.last is ChatMessage && (items.last as ChatMessage).isUser));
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

  List<Object> _buildBlocks(List<MessagePart> parts) {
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
      } else if (part is TextPart && part.text.trim().isEmpty) {
        // An empty text part must not split the activity block.
      } else {
        flush();
        blocks.add(part);
      }
    }
    flush();
    return blocks;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final parts = message.parts;
    final derivedArtifacts = message.artifacts;
    final hasEmbeddedArtifact = parts.any((part) => part is ArtifactPart);
    final blocks = _buildBlocks(parts);
    final hasVisibleActivity = blocks.any((block) => block is ChatActivity);
    final isThinkingEmpty =
        message.streaming && message.text.trim().isEmpty && !hasVisibleActivity;

    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 4 : 18, top: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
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
                  Clipboard.setData(ClipboardData(text: message.text));
                  showAppSnack(context, '已复制 Markdown');
                },
              ),
              if (!message.streaming && message.text.trim().isNotEmpty)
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
          ),
          const SizedBox(height: 11),
          for (final block in blocks)
            if (block is ChatActivity)
              ChatActivityGroup(
                activity: block,
                streaming: message.streaming,
                display: activityDisplay,
              )
            else if (block is TextPart && block.text.trim().isNotEmpty)
              MarkdownMessage(
                data: block.text,
                selectable: false,
              )
            else if (block is ImagePart)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _AttachmentImage(
                  attachment: block.attachment,
                  headers: imageHeaders,
                  large: true,
                ),
              )
            else if (block is ArtifactPart)
              ArtifactCard(artifact: block.artifact)
            else if (block is ErrorPart)
              _ErrorBox(message: block.message),
          if (!message.streaming &&
              !message.stopped &&
              message.text.trim().isEmpty &&
              !hasVisibleActivity &&
              !parts.any((part) => part is ErrorPart))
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
          if (isLast &&
              recoveryPhase != ChatRecoveryPhase.none &&
              (!message.streaming ||
                  recoveryPhase == ChatRecoveryPhase.visible))
            ChatRecoveryStatus(
              phase: recoveryPhase,
              serverRunning: serverRunning,
            ),
          if (!hasEmbeddedArtifact)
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
