import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/activity_display.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/shared/utils/formatters.dart';
import 'package:oh_my_astrbot/shared/widgets/code_block.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';
import 'package:oh_my_astrbot/shared/widgets/markdown_message.dart';

enum ActivityStepKind { reasoning, tool }

/// One reasoning segment or tool call inside an assistant turn.
class ActivityStep {
  const ActivityStep.reasoning({
    required this.key,
    required this.text,
    this.durationMs,
  })  : kind = ActivityStepKind.reasoning,
        call = null;

  const ActivityStep.tool({
    required this.key,
    required ToolCallInfo this.call,
  })  : kind = ActivityStepKind.tool,
        text = '',
        durationMs = null;

  final String key;
  final ActivityStepKind kind;
  final String text;
  final int? durationMs;
  final ToolCallInfo? call;

  bool get isFailed => call?.status == ToolCallStatus.error;

  int? get effectiveDurationMs => kind == ActivityStepKind.tool
      ? (call?.durationMs ?? durationMs)
      : durationMs;

  String get title => kind == ActivityStepKind.reasoning ? '思考' : call!.name;
}

/// The contiguous reasoning / tool activity that precedes an answer.
class ChatActivity {
  const ChatActivity({required this.steps});

  final List<ActivityStep> steps;

  int get failedCount => steps.where((step) => step.isFailed).length;

  /// Total time only when every step reported a duration; a partial sum would
  /// be a misleading comparison against the wall clock.
  int? get durationMs {
    var total = 0;
    for (final step in steps) {
      final value = step.effectiveDurationMs;
      if (value == null || value <= 0) {
        return null;
      }
      total += value;
    }
    return total > 0 ? total : null;
  }
}

/// Two-level progressive disclosure for reasoning and tool calls.
class ChatActivityGroup extends StatefulWidget {
  const ChatActivityGroup({
    super.key,
    required this.activity,
    required this.streaming,
    required this.display,
  });

  final ChatActivity activity;
  final bool streaming;
  final ActivityDisplay display;

  @override
  State<ChatActivityGroup> createState() => _ChatActivityGroupState();
}

class _ActivityDisclosureState {
  const _ActivityDisclosureState({
    required this.groupExpanded,
    required this.stepStates,
  });

  final bool? groupExpanded;
  final Map<String, bool> stepStates;
}

class _ChatActivityGroupState extends State<ChatActivityGroup> {
  bool? _userGroupExpanded;
  final Map<String, bool> _userStepStates = {};
  bool _restoredFromStorage = false;

  String? get _storageKey => widget.activity.steps.isEmpty
      ? null
      : 'chat-activity:${widget.activity.steps.first.key}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restoredFromStorage) {
      return;
    }
    _restoredFromStorage = true;
    final key = _storageKey;
    if (key == null) {
      return;
    }
    final stored = PageStorage.maybeOf(context)?.readState(
      context,
      identifier: key,
    );
    if (stored is _ActivityDisclosureState) {
      _userGroupExpanded = stored.groupExpanded;
      _userStepStates
        ..clear()
        ..addAll(stored.stepStates);
    }
  }

  void _persistState() {
    final key = _storageKey;
    if (key == null) {
      return;
    }
    PageStorage.maybeOf(context)?.writeState(
      context,
      _ActivityDisclosureState(
        groupExpanded: _userGroupExpanded,
        stepStates: Map<String, bool>.from(_userStepStates),
      ),
      identifier: key,
    );
  }

  bool get _autoGroupExpanded =>
      widget.activity.failedCount > 0 ||
      widget.streaming ||
      widget.display == ActivityDisplay.alwaysExpand;

  bool get _groupExpanded => _userGroupExpanded ?? _autoGroupExpanded;

  bool _stepExpanded(ActivityStep step, int index) {
    final manual = _userStepStates[step.key];
    if (manual != null) {
      return manual;
    }
    if (widget.display == ActivityDisplay.alwaysExpand) {
      return true;
    }
    if (step.isFailed) {
      return true;
    }
    if (widget.streaming && index == widget.activity.steps.length - 1) {
      return step.kind == ActivityStepKind.reasoning;
    }
    return false;
  }

  void _toggleGroup() {
    setState(() {
      _userGroupExpanded = !_groupExpanded;
    });
    _persistState();
  }

  void _toggleStep(ActivityStep step, int index) {
    setState(() {
      _userStepStates[step.key] = !_stepExpanded(step, index);
      _userGroupExpanded ??= true;
    });
    _persistState();
  }

  String get _summary {
    final chunks = <String>['思考与工具 · ${widget.activity.steps.length} 步'];
    if (!widget.streaming) {
      final duration = widget.activity.durationMs;
      if (duration != null) {
        chunks.add(formatDuration(duration));
      }
      if (widget.activity.failedCount > 0) {
        chunks.add('${widget.activity.failedCount} 个失败');
      }
      return chunks.join(' · ');
    }
    final steps = widget.activity.steps;
    if (steps.isEmpty) {
      return '思考中…';
    }
    final last = steps.last;
    if (last.kind == ActivityStepKind.reasoning) {
      return '思考中…';
    }
    return switch (last.call!.status) {
      ToolCallStatus.running => '正在执行 ${last.call!.name}…',
      _ => '正在继续生成…',
    };
  }

  @override
  Widget build(BuildContext context) {
    if (widget.display == ActivityDisplay.hidden ||
        widget.activity.steps.isEmpty) {
      return const SizedBox.shrink();
    }
    final colors = AppColors.of(context);
    final steps = widget.activity.steps;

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
            onTap: _toggleGroup,
            borderRadius: BorderRadius.circular(13),
            child: SizedBox(
              height: 34,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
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
                        _summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.3,
                          color: colors.ink2,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Icon(
                      _groupExpanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: colors.subtle,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_groupExpanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var index = 0; index < steps.length; index++)
                    _ActivityStepRow(
                      step: steps[index],
                      expanded: _stepExpanded(steps[index], index),
                      onToggle: () => _toggleStep(steps[index], index),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ActivityStepRow extends StatelessWidget {
  const _ActivityStepRow({
    required this.step,
    required this.expanded,
    required this.onToggle,
  });

  final ActivityStep step;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final call = step.call;
    final statusColor = switch (call?.status) {
      ToolCallStatus.success => colors.success,
      ToolCallStatus.running => colors.warning,
      ToolCallStatus.error => colors.danger,
      null => colors.subtle,
    };
    final meta = <String>[];
    if (call != null) {
      meta.add(switch (call.status) {
        ToolCallStatus.success => '成功',
        ToolCallStatus.running => '执行中',
        ToolCallStatus.error => '失败',
      });
    }
    final duration = formatDuration(step.effectiveDurationMs);
    if (duration.isNotEmpty) {
      meta.add(duration);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onToggle,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            child: SizedBox(
              height: 30,
              child: Row(
                children: [
                  Icon(
                    step.kind == ActivityStepKind.reasoning
                        ? Icons.auto_awesome_rounded
                        : Icons.construction_rounded,
                    size: 14,
                    color: step.kind == ActivityStepKind.reasoning
                        ? colors.accent
                        : colors.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      step.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.mono(
                        size: 12,
                        weight: FontWeight.w500,
                        color: colors.ink2,
                      ),
                    ),
                  ),
                  if (meta.isNotEmpty)
                    Text(
                      meta.join(' · '),
                      style: TextStyle(
                        fontSize: 10.5,
                        color: call != null ? statusColor : colors.subtle,
                      ),
                    ),
                  const SizedBox(width: 4),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: colors.subtle,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 2, 8, 10),
            child: _ActivityStepDetail(step: step),
          ),
      ],
    );
  }
}

class _ActivityStepDetail extends StatelessWidget {
  const _ActivityStepDetail({required this.step});

  final ActivityStep step;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (step.kind == ActivityStepKind.reasoning) {
      if (step.text.trim().isEmpty) {
        return const SizedBox.shrink();
      }
      return MarkdownMessage(
        data: step.text,
        compact: true,
        color: colors.muted,
        selectable: false,
      );
    }

    final call = step.call!;
    final hasContent = (call.argumentsText?.trim().isNotEmpty ?? false) ||
        (call.resultText?.trim().isNotEmpty ?? false) ||
        call.error != null;
    if (!hasContent) {
      return Text(
        '暂无更多输出',
        style: TextStyle(color: colors.subtle, fontSize: 12),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (call.argumentsText?.trim().isNotEmpty ?? false) ...[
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
        if (call.resultText?.trim().isNotEmpty ?? false) ...[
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
      ],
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
      style: AppTheme.mono(size: 9, letterSpacing: 0.9, color: color),
    );
  }
}

/// The inline status row for a turn that lost its stream.
class ChatRecoveryStatus extends StatelessWidget {
  const ChatRecoveryStatus({
    super.key,
    required this.phase,
    required this.serverRunning,
  });

  final ChatRecoveryPhase phase;
  final bool serverRunning;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = switch (phase) {
      ChatRecoveryPhase.none => null,
      ChatRecoveryPhase.silent => '思考中…',
      ChatRecoveryPhase.visible =>
        serverRunning ? '仍在生成，正在恢复…' : '正在恢复连接…',
      ChatRecoveryPhase.coldStart => '正在恢复完整回答…',
    };
    if (text == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 2),
      child: Row(
        children: [
          const LoadingDots(size: 4),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              style: TextStyle(fontSize: 12, color: colors.muted),
            ),
          ),
        ],
      ),
    );
  }
}
