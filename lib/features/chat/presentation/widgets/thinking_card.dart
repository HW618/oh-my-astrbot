import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/shared/utils/formatters.dart';
import 'package:oh_my_astrbot/shared/widgets/code_block.dart';
import 'package:oh_my_astrbot/shared/widgets/markdown_message.dart';

class ThinkingCard extends StatefulWidget {
  const ThinkingCard({
    super.key,
    required this.part,
    required this.streaming,
    this.toolCount = 0,
  });

  final ReasoningPart part;
  final bool streaming;
  final int toolCount;

  @override
  State<ThinkingCard> createState() => _ThinkingCardState();
}

class _ThinkingCardState extends State<ThinkingCard> {
  late bool _expanded = widget.streaming;

  @override
  void didUpdateWidget(covariant ThinkingCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streaming && !widget.streaming) {
      setState(() => _expanded = false);
    }
    if (!oldWidget.streaming && widget.streaming) {
      setState(() => _expanded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final duration = widget.part.durationMs;
    final summary = widget.streaming
        ? '思考中…'
        : duration != null && duration > 0
            ? '已思考 ${formatDuration(duration)}'
            : '已思考';
    final suffix = widget.toolCount > 0 ? ' · 调用了 ${widget.toolCount} 个工具' : '';

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(
        color: colors.accentFaint,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: colors.accent.withValues(alpha: 0.16)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(13),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Row(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: 15,
                    color: colors.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$summary$suffix',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: colors.ink2,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: colors.subtle,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            firstChild: const SizedBox(width: double.infinity),
            secondChild: Padding(
              padding: const EdgeInsets.fromLTRB(13, 0, 13, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                      height: 1, color: colors.accent.withValues(alpha: 0.12)),
                  const SizedBox(height: 9),
                  MarkdownMessage(
                    data: widget.part.text,
                    compact: true,
                    color: colors.muted,
                  ),
                ],
              ),
            ),
            crossFadeState: _expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 180),
            sizeCurve: Curves.easeOutCubic,
          ),
        ],
      ),
    );
  }
}

class ToolCallCard extends StatefulWidget {
  const ToolCallCard({super.key, required this.call});

  final ToolCallInfo call;

  @override
  State<ToolCallCard> createState() => _ToolCallCardState();
}

class _ToolCallCardState extends State<ToolCallCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final call = widget.call;
    final statusColor = switch (call.status) {
      ToolCallStatus.success => colors.success,
      ToolCallStatus.running => colors.warning,
      ToolCallStatus.error => colors.danger,
    };
    final statusBackground = switch (call.status) {
      ToolCallStatus.success => colors.successSoft,
      ToolCallStatus.running => colors.warningSoft,
      ToolCallStatus.error => colors.dangerSoft,
    };
    final statusLabel = switch (call.status) {
      ToolCallStatus.success => '成功',
      ToolCallStatus.running => '执行中',
      ToolCallStatus.error => '失败',
    };
    final duration = formatDuration(call.durationMs);

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.line),
        boxShadow: [
          BoxShadow(
            color: colors.shadow,
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: colors.surfaceSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.construction_rounded,
                      size: 17,
                      color: colors.ink2,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          call.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.mono(
                            size: 12.8,
                            weight: FontWeight.w600,
                            color: colors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          call.argumentsSummary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.mono(
                            size: 10.5,
                            color: colors.subtle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: statusBackground,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (call.status == ToolCallStatus.running)
                          SizedBox(
                            width: 8,
                            height: 8,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.5,
                              color: statusColor,
                            ),
                          )
                        else
                          Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                        const SizedBox(width: 5),
                        Text(
                          duration.isEmpty
                              ? statusLabel
                              : '$statusLabel · $duration',
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 2),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: colors.subtle,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            firstChild: const SizedBox(width: double.infinity),
            secondChild: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Divider(color: colors.line, height: 1),
                  const SizedBox(height: 10),
                  if (call.argumentsText != null &&
                      call.argumentsText!.trim().isNotEmpty) ...[
                    _MiniLabel(label: '参数 · ARGUMENTS', color: colors.subtle),
                    const SizedBox(height: 6),
                    CodeBlock(
                      code: prettyJson(call.argumentsText!),
                      language: 'json',
                      maxHeight: 200,
                      dense: true,
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (call.resultText != null &&
                      call.resultText!.trim().isNotEmpty) ...[
                    _MiniLabel(label: '结果 · RESULT', color: colors.subtle),
                    const SizedBox(height: 6),
                    CodeBlock(
                      code: prettyJson(call.resultText!),
                      language: 'result',
                      maxHeight: 240,
                      dense: true,
                    ),
                  ],
                  if (call.error != null) ...[
                    _MiniLabel(label: '错误 · ERROR', color: colors.danger),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colors.dangerSoft,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        call.error!,
                        style: TextStyle(
                          color: colors.danger,
                          fontSize: 12,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                  if (call.argumentsText == null &&
                      call.resultText == null &&
                      call.error == null)
                    Text(
                      '暂无更多输出',
                      style: TextStyle(color: colors.subtle, fontSize: 12),
                    ),
                ],
              ),
            ),
            crossFadeState: _expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 180),
            sizeCurve: Curves.easeOutCubic,
          ),
        ],
      ),
    );
  }
}

class _MiniLabel extends StatelessWidget {
  const _MiniLabel({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: AppTheme.mono(
        size: 9,
        letterSpacing: 0.9,
        color: color,
      ),
    );
  }
}
