import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';

class ArtifactCard extends StatelessWidget {
  const ArtifactCard({super.key, required this.artifact});

  final ArtifactDocument artifact;

  IconData get _icon {
    if (artifact.isMermaid) {
      return Icons.account_tree_outlined;
    }
    if (artifact.isSvg) {
      return Icons.polyline_outlined;
    }
    return Icons.code_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/artifact', extra: artifact),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      colors.accent.withValues(alpha: 0.16),
                      colors.accent.withValues(alpha: 0.04),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: colors.accent.withValues(alpha: 0.18),
                  ),
                ),
                child: Icon(_icon, size: 20, color: colors.accent),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      artifact.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.serif(size: 14.5, color: colors.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${artifact.displayLanguage} · 沙箱预览',
                      style: AppTheme.mono(size: 9.8, color: colors.subtle),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: colors.surfaceSoft,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: colors.line),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.play_arrow_rounded,
                        size: 13, color: colors.accent),
                    const SizedBox(width: 2),
                    Text(
                      '预览',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colors.accent,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
