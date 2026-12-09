import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/shared/utils/formatters.dart';

class ComposerAttachment {
  const ComposerAttachment({
    required this.name,
    this.localPath,
    this.mimeType,
    this.ref,
    this.uploading = false,
    this.error,
  });

  final String name;
  final String? localPath;
  final String? mimeType;
  final AttachmentRef? ref;
  final bool uploading;
  final String? error;

  bool get isImage {
    final mime = mimeType?.toLowerCase() ?? '';
    if (mime.startsWith('image/')) {
      return true;
    }
    final lower = name.toLowerCase();
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.heic');
  }

  ComposerAttachment copyWith({
    String? name,
    String? localPath,
    String? mimeType,
    AttachmentRef? ref,
    bool? uploading,
    String? error,
    bool clearError = false,
  }) =>
      ComposerAttachment(
        name: name ?? this.name,
        localPath: localPath ?? this.localPath,
        mimeType: mimeType ?? this.mimeType,
        ref: ref ?? this.ref,
        uploading: uploading ?? this.uploading,
        error: clearError ? null : (error ?? this.error),
      );
}

class Composer extends StatefulWidget {
  const Composer({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.sending,
    required this.attachments,
    required this.onChanged,
    required this.onSend,
    required this.onStop,
    required this.onPickImage,
    required this.onPickCamera,
    required this.onPickFile,
    required this.onRemoveAttachment,
    required this.onMic,
    this.enabled = true,
    this.listening = false,
    this.hintText = '继续追问…',
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool sending;
  final List<ComposerAttachment> attachments;
  final ValueChanged<String> onChanged;
  final void Function(String text, List<AttachmentRef> attachments) onSend;
  final VoidCallback onStop;
  final VoidCallback onPickImage;
  final VoidCallback onPickCamera;
  final VoidCallback onPickFile;
  final ValueChanged<int> onRemoveAttachment;
  final VoidCallback onMic;
  final bool enabled;
  final bool listening;
  final String hintText;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  bool _canSend = false;
  bool _uploading = false;
  late String _lastText;

  @override
  void initState() {
    super.initState();
    _lastText = widget.controller.text;
    _sync(notifyChanged: false);
    widget.controller.addListener(_sync);
  }

  @override
  void didUpdateWidget(covariant Composer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_sync);
      _lastText = widget.controller.text;
      widget.controller.addListener(_sync);
    }
    _uploading = widget.attachments.any((item) => item.uploading);
    _canSend = widget.controller.text.trim().isNotEmpty ||
        widget.attachments.any((item) => item.ref != null);
  }

  void _sync({bool notifyChanged = true}) {
    final currentText = widget.controller.text;
    final hasText = currentText.trim().isNotEmpty;
    final hasAttachment = widget.attachments.any((item) => item.ref != null);
    final uploading = widget.attachments.any((item) => item.uploading);
    final next = (hasText || hasAttachment) && !uploading;
    if (next != _canSend || uploading != _uploading) {
      setState(() {
        _canSend = next;
        _uploading = uploading;
      });
    }
    if (notifyChanged && currentText != _lastText) {
      _lastText = currentText;
      widget.onChanged(currentText);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    super.dispose();
  }

  void _send() {
    if (!_canSend || widget.sending) {
      return;
    }
    final refs = widget.attachments
        .where((item) => item.ref != null)
        .map((item) => item.ref!)
        .toList();
    widget.onSend(widget.controller.text, refs);
  }

  Future<void> _showAttachmentMenu() async {
    final colors = AppColors.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.bg,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '添加附件',
                style: AppTheme.serif(size: 20, color: colors.ink),
              ),
              const SizedBox(height: 4),
              Text(
                '图片、文档与代码文件都可以交给 AstrBot。',
                style: TextStyle(color: colors.muted, fontSize: 12.5),
              ),
              const SizedBox(height: 14),
              _AttachOption(
                icon: Icons.photo_library_outlined,
                label: '从相册选择',
                subtitle: '支持多选图片',
                onTap: () {
                  Navigator.pop(sheetContext);
                  widget.onPickImage();
                },
              ),
              _AttachOption(
                icon: Icons.photo_camera_outlined,
                label: '拍照',
                subtitle: '调用系统相机',
                onTap: () {
                  Navigator.pop(sheetContext);
                  widget.onPickCamera();
                },
              ),
              _AttachOption(
                icon: Icons.insert_drive_file_outlined,
                label: '选择文件',
                subtitle: '文档、代码、压缩包等',
                onTap: () {
                  Navigator.pop(sheetContext);
                  widget.onPickFile();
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
    final text = widget.controller.text.trim();
    final showMic =
        text.isEmpty && widget.attachments.isEmpty && !widget.sending;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Container(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color:
                    widget.focusNode.hasFocus ? colors.lineStrong : colors.line,
              ),
              boxShadow: [
                BoxShadow(
                  color: colors.shadow,
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.attachments.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
                    child: SizedBox(
                      height: 62,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: widget.attachments.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (context, index) => _AttachmentTile(
                          attachment: widget.attachments[index],
                          onRemove: () => widget.onRemoveAttachment(index),
                        ),
                      ),
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 3),
                      child: IconButton(
                        onPressed: widget.enabled ? _showAttachmentMenu : null,
                        icon: const Icon(Icons.add_rounded, size: 22),
                        color: colors.muted,
                        tooltip: '添加附件',
                        splashRadius: 22,
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: TextField(
                          controller: widget.controller,
                          focusNode: widget.focusNode,
                          enabled: widget.enabled,
                          minLines: 1,
                          maxLines: 5,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          style: TextStyle(
                            fontSize: 15.2,
                            height: 1.45,
                            color: colors.ink,
                          ),
                          cursorColor: colors.accent,
                          decoration: InputDecoration(
                            hintText: widget.hintText,
                            hintStyle: TextStyle(
                              color: colors.subtle,
                              fontSize: 15,
                            ),
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            isDense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 10),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 6, bottom: 3),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 160),
                        child: widget.sending
                            ? _RoundAction(
                                key: const ValueKey('stop'),
                                icon: Icons.stop_rounded,
                                background: colors.ink,
                                foreground: colors.bg,
                                tooltip: '停止生成',
                                onTap: widget.onStop,
                                iconSize: 19,
                              )
                            : showMic
                                ? _RoundAction(
                                    key: const ValueKey('mic'),
                                    icon: widget.listening
                                        ? Icons.stop_rounded
                                        : Icons.mic_none_rounded,
                                    background: widget.listening
                                        ? colors.accent
                                        : Colors.transparent,
                                    foreground: widget.listening
                                        ? colors.onAccent
                                        : colors.muted,
                                    tooltip: widget.listening ? '停止录音' : '语音输入',
                                    onTap: widget.onMic,
                                    iconSize: 21,
                                  )
                                : _RoundAction(
                                    key: const ValueKey('send'),
                                    icon: Icons.arrow_upward_rounded,
                                    background: _canSend
                                        ? colors.accent
                                        : colors.surfaceSoft,
                                    foreground: _canSend
                                        ? colors.onAccent
                                        : colors.subtle,
                                    tooltip: _uploading ? '附件上传中' : '发送',
                                    onTap: _canSend ? _send : null,
                                    iconSize: 19,
                                  ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 7, 16, 6),
          child: Text(
            'AstrBot 可能会出错，请核查重要信息',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10.5,
              color: colors.subtle.withValues(alpha: 0.9),
            ),
          ),
        ),
      ],
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    super.key,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.tooltip,
    required this.onTap,
    this.iconSize = 19,
  });

  final IconData icon;
  final Color background;
  final Color foreground;
  final String tooltip;
  final VoidCallback? onTap;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: background,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 37,
            height: 37,
            child: Icon(icon, size: iconSize, color: foreground),
          ),
        ),
      ),
    );
  }
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({required this.attachment, required this.onRemove});

  final ComposerAttachment attachment;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final path = attachment.localPath;
    final cachePx =
        (58 * MediaQuery.devicePixelRatioOf(context)).round().clamp(58, 256);
    final fallback = Center(
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.insert_drive_file_outlined,
              size: 18,
              color: colors.muted,
            ),
            const SizedBox(height: 2),
            Text(
              truncateText(attachment.name, 8),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 8.5,
                color: colors.muted,
              ),
            ),
          ],
        ),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 58,
          height: 58,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: colors.surfaceSoft,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: attachment.error != null ? colors.danger : colors.line,
            ),
          ),
          child: attachment.isImage && path != null && path.isNotEmpty
              ? Image.file(
                  File(path),
                  fit: BoxFit.cover,
                  cacheWidth: cachePx,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => fallback,
                )
              : fallback,
        ),
        if (attachment.uploading)
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: colors.bg.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          ),
        Positioned(
          top: -6,
          right: -6,
          child: GestureDetector(
            onTap: onRemove,
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: colors.ink,
                shape: BoxShape.circle,
                border: Border.all(color: colors.bg, width: 1.5),
              ),
              child: Icon(
                Icons.close_rounded,
                size: 11,
                color: colors.bg,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AttachOption extends StatelessWidget {
  const _AttachOption({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.line),
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: colors.surfaceSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 18, color: colors.accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.ink,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: colors.subtle,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
