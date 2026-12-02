import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';

class EmptyChatView extends StatelessWidget {
  const EmptyChatView({
    super.key,
    required this.profileName,
    required this.modelLabel,
    required this.onSuggestion,
  });

  final String profileName;
  final String modelLabel;
  final ValueChanged<String> onSuggestion;

  static const _suggestions = [
    (icon: Icons.monitor_heart_outlined, label: '检查服务器状态'),
    (icon: Icons.code_rounded, label: '解释一段代码'),
    (icon: Icons.chat_bubble_outline_rounded, label: '整理今天的消息'),
    (icon: Icons.description_outlined, label: '生成巡检报告'),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 32 - 10) / 2;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 30, 22, 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 50),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                const AppLogo(size: 60),
                const SizedBox(height: 20),
                Text(
                  'NEW CONVERSATION',
                  style: AppTheme.mono(
                    size: 10,
                    letterSpacing: 1.5,
                    color: colors.subtle,
                  ),
                ),
                const SizedBox(height: 9),
                Text(
                  '今天想聊点什么？',
                  style: AppTheme.serif(
                    size: 33,
                    color: colors.ink,
                    height: 1.25,
                    letterSpacing: -0.6,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '你的 AstrBot 已就绪，$profileName · $modelLabel。',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.55,
                    color: colors.muted,
                  ),
                ),
                const SizedBox(height: 24),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final suggestion in _suggestions)
                      SizedBox(
                        width: width,
                        height: 94,
                        child: Material(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            onTap: () => onSuggestion(suggestion.label),
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: colors.line),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(
                                      color: colors.surfaceSoft,
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Icon(
                                      suggestion.icon,
                                      size: 15,
                                      color: colors.accent,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    suggestion.label,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      height: 1.35,
                                      fontWeight: FontWeight.w600,
                                      color: colors.ink2,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
