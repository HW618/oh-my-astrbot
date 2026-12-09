import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';
import 'package:oh_my_astrbot/features/chat/application/command_catalog.dart';

/// `/` autocomplete shown above the composer.
///
/// Mirrors the AstrBot web chat: type `/` to list every command registered by
/// the core or a plugin, keep typing to filter, tap to insert. Skills are listed
/// for reference because AstrBot invokes them by itself; they are not commands.
class CommandPalette extends ConsumerWidget {
  const CommandPalette({
    super.key,
    required this.query,
    required this.onSelect,
    this.availableHeight,
  });

  /// Text typed after the leading `/`, without arguments.
  final String query;
  final ValueChanged<ChatCommand> onSelect;
  final double? availableHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final catalog = ref.watch(commandCatalogProvider);
    final loaded = catalog.valueOrNull;
    final needle = query.trim().toLowerCase();
    final commands = loaded == null
        ? const <ChatCommand>[]
        : (needle.isEmpty
            ? loaded.commands
            : loaded.commands
                .where((command) => command.matches(needle))
                .toList());
    final skills = loaded == null
        ? const <SkillInfo>[]
        : (needle.isEmpty
            ? loaded.skills
            : loaded.skills
                .where((skill) => _matchesSkill(skill, needle))
                .toList());

    final loading = catalog.isLoading && loaded == null;
    final empty = !loading && commands.isEmpty && skills.isEmpty;

    final visibleCommands = commands.take(40).toList();
    final visibleSkills = skills.take(12).toList();
    final rows = <Object>[
      if (visibleCommands.isNotEmpty) ...[
        _HeaderItem(
          label: '命令',
          trailing: '${commands.length} 个 · 全局可用',
        ),
        ...visibleCommands,
      ],
      if (visibleSkills.isNotEmpty) ...[
        _HeaderItem(
          label: '技能',
          trailing: '${skills.length} 个 · 由模型自动调用',
        ),
        ...visibleSkills,
      ],
    ];

    // Keep the panel short enough that the message list still has room while
    // the keyboard is open.
    final double maxHeight;
    if (availableHeight != null) {
      maxHeight = (availableHeight! - 16).clamp(120.0, 288.0);
    } else {
      final viewport = MediaQuery.sizeOf(context).height -
          MediaQuery.viewInsetsOf(context).bottom;
      maxHeight = (viewport - 220).clamp(120.0, 288.0);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: colors.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: loading
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            : empty
                ? _PaletteHint(
                    text: catalog.hasError
                        ? '无法读取命令列表，请检查实例连接'
                        : '没有匹配的命令',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    shrinkWrap: true,
                    itemCount: rows.length,
                    itemBuilder: (context, index) {
                      final item = rows[index];
                      if (item is _HeaderItem) {
                        return _SectionHeader(
                          label: item.label,
                          trailing: item.trailing,
                        );
                      }
                      if (item is ChatCommand) {
                        return _CommandTile(
                          command: item,
                          onTap: () => onSelect(item),
                        );
                      }
                      return _SkillTile(skill: item as SkillInfo);
                    },
                  ),
      ),
    );
  }

  bool _matchesSkill(SkillInfo skill, String needle) {
    if (needle.isEmpty) {
      return true;
    }
    if (skill.name.toLowerCase().contains(needle)) {
      return true;
    }
    return (skill.description ?? '').toLowerCase().contains(needle);
  }
}

class _HeaderItem {
  const _HeaderItem({required this.label, required this.trailing});

  final String label;
  final String trailing;
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label, required this.trailing});

  final String label;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
      child: Row(
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 1,
              color: colors.subtle,
            ),
          ),
          const Spacer(),
          Text(
            trailing,
            style: TextStyle(fontSize: 9.5, color: colors.subtle),
          ),
        ],
      ),
    );
  }
}

class _CommandTile extends StatelessWidget {
  const _CommandTile({required this.command, required this.onTap});

  final ChatCommand command;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 7, 12, 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '/${command.name}',
                        style: AppTheme.mono(
                          size: 12.5,
                          color: colors.ink,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          command.pluginLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9.5,
                            color: colors.subtle,
                          ),
                        ),
                      ),
                      if (command.isAdminOnly) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: colors.warningSoft,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'ADMIN',
                            style: AppTheme.mono(
                              size: 7.5,
                              color: colors.warning,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (command.description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        command.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.35,
                          color: colors.muted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.keyboard_return_rounded,
              size: 13,
              color: colors.subtle.withValues(alpha: 0.7),
            ),
          ],
        ),
      ),
    );
  }
}

class _SkillTile extends StatelessWidget {
  const _SkillTile({required this.skill});

  final SkillInfo skill;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final description = skill.description?.trim() ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 5, 12, 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.auto_awesome_outlined,
            size: 13,
            color: colors.subtle,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  skill.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.ink2,
                  ),
                ),
                if (description.isNotEmpty)
                  Text(
                    description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: colors.subtle,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PaletteHint extends StatelessWidget {
  const _PaletteHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      child: Text(
        text,
        style: TextStyle(fontSize: 11.5, color: colors.muted),
      ),
    );
  }
}
