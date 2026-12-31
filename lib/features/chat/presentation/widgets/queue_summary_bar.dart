import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/features/chat/domain/queued_prompt.dart';

class QueueSummaryBar extends StatelessWidget {
  const QueueSummaryBar({
    super.key,
    required this.items,
    required this.phase,
    this.pauseReason,
    this.onEdit,
    this.onDelete,
    this.onContinue,
  });

  final List<QueuedPrompt> items;
  final QueuePhase phase;
  final String? pauseReason;
  final ValueChanged<QueuedPrompt>? onEdit;
  final ValueChanged<QueuedPrompt>? onDelete;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const SizedBox.shrink();
    }
    final colors = AppColors.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '待发送 ${items.length}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.ink,
                ),
              ),
              const Spacer(),
              if (phase == QueuePhase.paused)
                TextButton(
                  onPressed: onContinue,
                  child: const Text('继续队列'),
                ),
            ],
          ),
          if (pauseReason != null && phase == QueuePhase.paused)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                pauseReason!,
                style: TextStyle(fontSize: 11, color: colors.warning),
              ),
            ),
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Text(
                    '${i + 1}.',
                    style: TextStyle(fontSize: 11, color: colors.muted),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      items[i].attachments.isEmpty
                          ? items[i].summary
                          : '${items[i].summary} · ${items[i].attachments.length} 个附件',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: colors.ink2),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed:
                        onEdit == null ? null : () => onEdit!(items[i]),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed:
                        onDelete == null ? null : () => onDelete!(items[i]),
                    icon: const Icon(Icons.close_rounded, size: 16),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
