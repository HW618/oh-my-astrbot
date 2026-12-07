import 'package:material_ui/material_ui.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/shared/widgets/code_block.dart';
import 'package:url_launcher/url_launcher.dart';

class MarkdownMessage extends StatelessWidget {
  const MarkdownMessage({
    super.key,
    required this.data,
    this.selectable = true,
    this.compact = false,
    this.color,
    this.fontSize,
  });

  final String data;
  final bool selectable;
  final bool compact;
  final Color? color;
  final double? fontSize;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final bodyColor = color ?? colors.ink;
    final size = fontSize ?? (compact ? 13.5 : 15.2);
    final baseStyle = TextStyle(
      fontSize: size,
      height: compact ? 1.6 : 1.7,
      color: bodyColor,
      fontFamilyFallback: AppTheme.sansFallback,
    );

    final styleSheet = MarkdownStyleSheet(
      p: baseStyle,
      pPadding: const EdgeInsets.only(bottom: 2),
      a: baseStyle.copyWith(
        color: colors.accent,
        decoration: TextDecoration.underline,
        decorationColor: colors.accent.withValues(alpha: 0.4),
      ),
      em: baseStyle.copyWith(fontStyle: FontStyle.italic),
      strong: baseStyle.copyWith(
        fontWeight: FontWeight.w700,
        color: colors.ink,
      ),
      del: baseStyle.copyWith(decoration: TextDecoration.lineThrough),
      h1: AppTheme.serif(
        size: size + 7,
        color: colors.ink,
        height: 1.3,
      ),
      h1Padding: const EdgeInsets.only(top: 6, bottom: 4),
      h2: AppTheme.serif(size: size + 5, color: colors.ink, height: 1.3),
      h2Padding: const EdgeInsets.only(top: 5, bottom: 3),
      h3: AppTheme.serif(size: size + 3, color: colors.ink, height: 1.3),
      h3Padding: const EdgeInsets.only(top: 4, bottom: 2),
      h4: baseStyle.copyWith(fontWeight: FontWeight.w700, fontSize: size + 1),
      h5: baseStyle.copyWith(fontWeight: FontWeight.w700),
      h6: baseStyle.copyWith(
        fontWeight: FontWeight.w700,
        color: colors.muted,
      ),
      code: AppTheme.mono(
        size: size - 2.4,
        color: colors.codeFg,
        height: 1.5,
      ),
      codeblockPadding: EdgeInsets.zero,
      codeblockDecoration: const BoxDecoration(color: Colors.transparent),
      blockSpacing: compact ? 8 : 11,
      listBullet: baseStyle.copyWith(
        color: colors.accent,
        fontWeight: FontWeight.w700,
      ),
      listIndent: 20,
      listBulletPadding: const EdgeInsets.only(right: 7),
      blockquote: baseStyle.copyWith(color: colors.ink2),
      blockquotePadding: const EdgeInsets.fromLTRB(13, 2, 4, 2),
      blockquoteDecoration: BoxDecoration(
        border: Border(
          left: BorderSide(
              color: colors.accent.withValues(alpha: 0.55), width: 3),
        ),
      ),
      tableHead: baseStyle.copyWith(
        fontWeight: FontWeight.w700,
        fontSize: size - 1,
      ),
      tableBody: baseStyle.copyWith(fontSize: size - 1),
      tableBorder: TableBorder.all(color: colors.line, width: 1),
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      tableColumnWidth: const IntrinsicColumnWidth(),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.line)),
      ),
    );

    return MarkdownBody(
      data: data,
      selectable: selectable,
      styleSheet: styleSheet,
      builders: {'code': _CodeElementBuilder(colors: colors)},
      onTapLink: (text, href, title) => _openLink(context, href),
      sizedImageBuilder: (config) =>
          _buildImage(context, config.uri, config.alt),
    );
  }

  Future<void> _openLink(BuildContext context, String? href) async {
    final value = href?.trim();
    if (value == null || value.isEmpty) {
      return;
    }
    final uri = Uri.tryParse(value);
    if (uri == null) {
      return;
    }
    if (!const {'http', 'https', 'mailto'}.contains(uri.scheme)) {
      return;
    }
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法打开该链接')),
      );
    }
  }

  Widget _buildImage(BuildContext context, Uri uri, String? alt) {
    final colors = AppColors.of(context);
    if (uri.scheme == 'http' || uri.scheme == 'https') {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.network(
          uri.toString(),
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) => Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.surfaceSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              alt ?? '图片加载失败',
              style: TextStyle(color: colors.muted, fontSize: 12),
            ),
          ),
        ),
      );
    }
    return Text(alt ?? uri.toString());
  }
}

class _CodeElementBuilder extends MarkdownElementBuilder {
  _CodeElementBuilder({required this.colors});

  final AppColors colors;

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final text = element.textContent;
    if (text.isEmpty) {
      return const SizedBox.shrink();
    }
    final isBlock =
        element.attributes.containsKey('class') || text.contains('\n');
    if (!isBlock) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: colors.surfaceSoft,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          text,
          style: AppTheme.mono(
            size: 12.3,
            color: colors.accentDeep,
            height: 1.45,
          ),
        ),
      );
    }
    final rawClass = element.attributes['class'] ?? '';
    final language = rawClass.replaceFirst('language-', '');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: CodeBlock(code: text, language: language),
    );
  }
}
