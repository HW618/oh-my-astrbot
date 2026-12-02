import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';

class CodeBlock extends StatelessWidget {
  const CodeBlock({
    super.key,
    required this.code,
    this.language = '',
    this.maxHeight,
    this.showHeader = true,
    this.dense = false,
  });

  final String code;
  final String language;
  final double? maxHeight;
  final bool showHeader;
  final bool dense;

  String get _languageLabel {
    final normalized = language.trim().toLowerCase();
    if (normalized.isEmpty || normalized == 'plain' || normalized == 'text') {
      return 'CODE';
    }
    return normalized.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final content = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(
        dense ? 12 : 14,
        showHeader ? 10 : (dense ? 10 : 13),
        dense ? 12 : 14,
        dense ? 12 : 14,
      ),
      child: SelectableText(
        code,
        style: AppTheme.mono(
          size: dense ? 11.5 : 12.2,
          color: colors.codeFg,
          height: 1.6,
        ),
      ),
    );

    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.codeBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.codeFg.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showHeader)
            Container(
              padding: const EdgeInsets.fromLTRB(13, 8, 6, 7),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: colors.codeFg.withValues(alpha: 0.08),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Text(
                    _languageLabel,
                    style: AppTheme.mono(
                      size: 9.2,
                      letterSpacing: 1,
                      color: colors.codeFg.withValues(alpha: 0.5),
                    ),
                  ),
                  const Spacer(),
                  _CopyButton(
                    text: code,
                    color: colors.codeFg.withValues(alpha: 0.65),
                    tooltip: '复制代码',
                  ),
                ],
              ),
            ),
          if (maxHeight != null)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight!),
              child: SingleChildScrollView(child: content),
            )
          else
            content,
        ],
      ),
    );
  }
}

class _CopyButton extends StatelessWidget {
  const _CopyButton({
    required this.text,
    this.color,
    this.tooltip,
  });

  final String text;
  final Color? color;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = InkWell(
      onTap: () async {
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) {
          final colors = AppColors.of(context);
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline_rounded,
                      size: 17,
                      color: colors.success,
                    ),
                    const SizedBox(width: 8),
                    const Text('已复制到剪贴板'),
                  ],
                ),
              ),
            );
        }
      },
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(
          Icons.copy_rounded,
          size: 14,
          color: color ?? AppColors.of(context).subtle,
        ),
      ),
    );
    if (tooltip == null) {
      return button;
    }
    return Tooltip(message: tooltip!, child: button);
  }
}
