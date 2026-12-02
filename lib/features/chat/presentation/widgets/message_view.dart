import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/artifact_card.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/thinking_card.dart';
import 'package:oh_my_astrbot/shared/utils/formatters.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';
import 'package:oh_my_astrbot/shared/widgets/markdown_message.dart';

class MessageListView extends StatelessWidget {
  const MessageListView({
    super.key,
    required this.messages,
    required this.scrollController,
    required this.showReasoning,
    this.imageHeaders,
    this.onRegenerate,
    this.onResume,
    this.onEditUser,
  });

  final List<ChatMessage> messages;
  final ScrollController scrollController;
  final bool showReasoning;
  final Map<String, String>? imageHeaders;
  final ValueChanged<ChatMessage>? onRegenerate;
  final ValueChanged<ChatMessage>? onResume;
  final ValueChanged<ChatMessage>? onEditUser;

  @override
  Widget build(BuildContext context) {
    final items = <Object>[];
    DateTime? previousDay;
    for (final message in messages) {
      final day = DateTime(
        message.createdAt.year,
        message.createdAt.month,
        message.createdAt.day,
      );
      if (previousDay == null || day != previousDay) {
        items.add(day);
        previousDay = day;
      }
      items.add(message);
    }

    return ListView.builder(
      controller: scrollController,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        if (item is DateTime) {
          return _DayDivider(date: item);
        }
        final message = item as ChatMessage;
        final isLast = index == items.length - 1;
        return MessageView(
          message: message,
          showReasoning: showReasoning,
          imageHeaders: imageHeaders,
          isLast: isLast,
          onRegenerate: onRegenerate,
          onResume: onResume,
          onEditUser: onEditUser,
        );
      },
    );
  }
}

class _DayDivider extends StatelessWidget {
  const _DayDivider({required this.date});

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
    required this.showReasoning,
    this.imageHeaders,
    this.isLast = false,
    this.onRegenerate,
    this.onResume,
    this.onEditUser,
  });

  final ChatMessage message;
  final bool showReasoning;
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
      showReasoning: showReasoning,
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
    await showModalBottomSheet<void>(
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
    return Padding(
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
                    SelectableText(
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
    );
  }
}

class _AssistantMessage extends StatelessWidget {
  const _AssistantMessage({
    required this.message,
    required this.showReasoning,
    this.imageHeaders,
    required this.isLast,
    this.onRegenerate,
    this.onResume,
  });

  final ChatMessage message;
  final bool showReasoning;
  final Map<String, String>? imageHeaders;
  final bool isLast;
  final ValueChanged<ChatMessage>? onRegenerate;
  final ValueChanged<ChatMessage>? onResume;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final parts = message.parts;
    final derivedArtifacts = message.artifacts;
    final hasEmbeddedArtifact = parts.any((part) => part is ArtifactPart);
    final isThinkingEmpty = message.streaming &&
        message.text.trim().isEmpty &&
        message.toolParts.isEmpty &&
        (!showReasoning || message.reasoningText.isEmpty);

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
          for (final part in parts) ...[
            if (part is ReasoningPart && showReasoning)
              ThinkingCard(
                part: part,
                streaming: message.streaming,
                toolCount: message.toolParts.length,
              ),
            if (part is TextPart && part.text.trim().isNotEmpty)
              MarkdownMessage(
                data: part.text,
                selectable: true,
              ),
            if (part is ToolCallPart) ToolCallCard(call: part.call),
            if (part is ImagePart)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _AttachmentImage(
                  attachment: part.attachment,
                  headers: imageHeaders,
                  large: true,
                ),
              ),
            if (part is ArtifactPart) ArtifactCard(artifact: part.artifact),
            if (part is ErrorPart) _ErrorBox(message: part.message),
          ],
          if (isThinkingEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 2),
              child: Row(
                children: [
                  const LoadingDots(),
                  const SizedBox(width: 8),
                  Text(
                    showReasoning && message.reasoningText.isNotEmpty
                        ? '思考中…'
                        : '正在生成…',
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.muted,
                    ),
                  ),
                ],
              ),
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
    Widget? image;
    final path = attachment.localPath;
    if (path != null && File(path).existsSync()) {
      image = Image.file(File(path), fit: BoxFit.cover);
    } else if (attachment.remoteUrl != null) {
      image = Image.network(
        attachment.remoteUrl!,
        headers: headers,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
      );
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
