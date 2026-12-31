import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/features/chat/domain/queued_prompt.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/composer.dart';

Future<QueuedPrompt?> showQueueEditSheet(
  BuildContext context, {
  required QueuedPrompt item,
  required Future<AttachmentRef?> Function() onPickAttachment,
}) {
  return showModalBottomSheet<QueuedPrompt>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => _QueueEditSheet(
      item: item,
      onPickAttachment: onPickAttachment,
    ),
  );
}

class _QueueEditSheet extends StatefulWidget {
  const _QueueEditSheet({
    required this.item,
    required this.onPickAttachment,
  });

  final QueuedPrompt item;
  final Future<AttachmentRef?> Function() onPickAttachment;

  @override
  State<_QueueEditSheet> createState() => _QueueEditSheetState();
}

class _QueueEditSheetState extends State<_QueueEditSheet> {
  late final TextEditingController _controller;
  late List<AttachmentRef> _attachments;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.item.text);
    _attachments = [...widget.item.attachments];
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _addAttachment() async {
    setState(() => _uploading = true);
    final uploaded = await widget.onPickAttachment();
    if (!mounted) {
      return;
    }
    setState(() {
      _uploading = false;
      if (uploaded != null) {
        _attachments.add(uploaded);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final canSave = !_uploading &&
        (_controller.text.trim().isNotEmpty || _attachments.isNotEmpty);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
        decoration: BoxDecoration(
          color: colors.bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '编辑队列消息',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: colors.ink,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              minLines: 2,
              maxLines: 6,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (var i = 0; i < _attachments.length; i++)
                  Chip(
                    label: Text(_attachments[i].name),
                    onDeleted: () => setState(() => _attachments.removeAt(i)),
                  ),
                ActionChip(
                  label: Text(_uploading ? '上传中' : '添加附件'),
                  onPressed: _uploading ? null : _addAttachment,
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: canSave
                  ? () => Navigator.pop(
                        context,
                        widget.item.copyWith(
                          text: _controller.text.trim(),
                          attachments: _attachments,
                        ),
                      )
                  : null,
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }
}

// Keep a reference so the analyzer sees composer types stay in this feature.
typedef QueueComposerAttachment = ComposerAttachment;
