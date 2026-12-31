import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/chat_history_parser.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/sessions/application/sessions_controller.dart';
import 'package:oh_my_astrbot/shared/utils/formatters.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';

class SessionsDrawer extends ConsumerStatefulWidget {
  const SessionsDrawer({
    super.key,
    required this.onOpenSession,
    required this.onNewChat,
  });

  final ValueChanged<ChatSession> onOpenSession;
  final VoidCallback onNewChat;

  @override
  ConsumerState<SessionsDrawer> createState() => _SessionsDrawerState();
}

class _SessionsDrawerState extends ConsumerState<SessionsDrawer> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final hasCached = ref.read(sessionsControllerProvider).sessions.isNotEmpty;
      ref.read(sessionsControllerProvider.notifier).refresh(silent: hasCached);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).pop();

  Future<void> _rename(ChatSession session) async {
    final controller = TextEditingController(text: session.displayTitle);
    final title = await showInstantDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('重命名会话'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(hintText: '会话名称'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.isEmpty) {
      return;
    }
    await ref.read(sessionsControllerProvider.notifier).rename(session, title);
  }

  Future<void> _delete(ChatSession session) async {
    final confirmed = await showInstantDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除会话'),
        content: Text('确定删除「${session.displayTitle}」？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.of(dialogContext).danger,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    await ref.read(sessionsControllerProvider.notifier).delete(session);
  }

  Future<void> _deleteSelected() async {
    final selected = ref.read(sessionsControllerProvider).selectedIds.length;
    if (selected == 0) {
      return;
    }
    final confirmed = await showInstantDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('批量删除'),
        content: Text('确定删除选中的 $selected 个会话？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.of(dialogContext).danger,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    await ref.read(sessionsControllerProvider.notifier).deleteSelected();
  }

  Future<void> _showSessionActions(ChatSession session) async {
    final colors = AppColors.of(context);
    await showInstantModalSheet<void>(
      context: context,
      backgroundColor: colors.bg,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.edit_outlined, color: colors.muted),
                title: const Text('重命名'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _rename(session);
                },
              ),
              ListTile(
                leading:
                    Icon(Icons.delete_outline_rounded, color: colors.danger),
                title: Text('删除', style: TextStyle(color: colors.danger)),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _delete(session);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _iconFor(String title) {
    final value = title.toLowerCase();
    if (value.contains('代码') ||
        value.contains('dart') ||
        value.contains('flutter')) {
      return Icons.code_rounded;
    }
    if (value.contains('巡检') || value.contains('状态') || value.contains('运维')) {
      return Icons.monitor_heart_outlined;
    }
    if (value.contains('mcp') || value.contains('工具')) {
      return Icons.construction_rounded;
    }
    if (value.contains('插件')) {
      return Icons.extension_outlined;
    }
    if (value.contains('知识') || value.contains('rag')) {
      return Icons.school_outlined;
    }
    if (value.contains('迁移') || value.contains('部署')) {
      return Icons.dns_outlined;
    }
    if (value.contains('周报') || value.contains('写作')) {
      return Icons.edit_outlined;
    }
    return Icons.chat_bubble_outline_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final state = ref.watch(sessionsControllerProvider);
    final profile = ref.watch(activeProfileProvider);
    final activeSessionId = ref.watch(
      chatControllerProvider.select((chat) => chat.session?.id),
    );
    final width = MediaQuery.sizeOf(context).width;
    final flatRows = <Object>[
      for (final group in state.groups) ...[
        group.label,
        ...group.sessions,
      ],
    ];

    return Drawer(
      width: width,
      backgroundColor: colors.bg,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topRight: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 10, 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '会话',
                      style: AppTheme.serif(
                        size: 29,
                        color: colors.ink,
                        letterSpacing: -0.4,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      ref
                          .read(sessionsControllerProvider.notifier)
                          .toggleSelectionMode();
                    },
                    child: Text(
                      state.selectionMode ? '完成' : '选择',
                      style: TextStyle(
                        color: colors.accent,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _close,
                    icon: Icon(Icons.close_rounded,
                        size: 20, color: colors.muted),
                    splashRadius: 20,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
              child: Row(
                children: [
                  const StatusDot(size: 6, glow: true),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      profile?.name ?? '未配置实例',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.muted,
                      ),
                    ),
                  ),
                  AppPill(
                    label: profile == null
                        ? '未连接'
                        : (profile.hasChatScope ? '已连接' : '待检测'),
                    color: profile?.hasChatScope == true
                        ? colors.success
                        : colors.muted,
                    background: profile?.hasChatScope == true
                        ? colors.successSoft
                        : colors.surfaceSoft,
                    dot: true,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => ref
                    .read(sessionsControllerProvider.notifier)
                    .setQuery(value),
                style: TextStyle(fontSize: 13.5, color: colors.ink),
                decoration: InputDecoration(
                  hintText: '搜索会话',
                  prefixIcon: Icon(Icons.search_rounded,
                      size: 18, color: colors.subtle),
                  prefixIconConstraints:
                      const BoxConstraints(minWidth: 42, minHeight: 20),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  fillColor: colors.surface,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: BorderSide(color: colors.line),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: BorderSide(color: colors.lineStrong),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: DashedAction(
                label: '新建对话',
                icon: Icons.add_rounded,
                height: 44,
                onTap: () {
                  _close();
                  widget.onNewChat();
                },
              ),
            ),
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(11, 8, 8, 8),
                  decoration: BoxDecoration(
                    color: colors.dangerSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline_rounded,
                          size: 14, color: colors.danger),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          state.error!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.danger,
                            fontSize: 10.5,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: state.loading && state.sessions.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : state.sessions.isEmpty
                      ? _EmptySessions(onNewChat: widget.onNewChat)
                      : RefreshIndicator(
                          color: colors.accent,
                          backgroundColor: colors.surface,
                          onRefresh: () => ref
                              .read(sessionsControllerProvider.notifier)
                              .refresh(),
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(10, 4, 10, 18),
                            itemCount: flatRows.length,
                            itemBuilder: (context, index) {
                              final row = flatRows[index];
                              if (row is String) {
                                return _GroupLabel(label: row);
                              }
                              final session = row as ChatSession;
                              return _SessionTile(
                                key: ValueKey<String>(session.id),
                                session: session,
                                icon: _iconFor(session.displayTitle),
                                active: activeSessionId == session.id,
                                selectionMode: state.selectionMode,
                                selected:
                                    state.selectedIds.contains(session.id),
                                onTap: () {
                                  if (state.selectionMode) {
                                    ref
                                        .read(sessionsControllerProvider
                                            .notifier)
                                        .toggleSelected(session.id);
                                  } else {
                                    _close();
                                    widget.onOpenSession(session);
                                  }
                                },
                                onLongPress: () {
                                  if (state.selectionMode) {
                                    ref
                                        .read(sessionsControllerProvider
                                            .notifier)
                                        .toggleSelected(session.id);
                                  } else {
                                    _showSessionActions(session);
                                  }
                                },
                              );
                            },
                          ),
                        ),
            ),
            if (state.selectionMode)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: BoxDecoration(
                  color: colors.surface,
                  border: Border(top: BorderSide(color: colors.line)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '已选 ${state.selectedIds.length} 项',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.muted,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => ref
                          .read(sessionsControllerProvider.notifier)
                          .exitSelectionMode(),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 4),
                    FilledButton(
                      onPressed:
                          state.selectedIds.isEmpty ? null : _deleteSelected,
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.danger,
                        minimumSize: const Size(64, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      child: const Text('删除'),
                    ),
                  ],
                ),
              )
            else
              Container(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: colors.line)),
                ),
                child: Column(
                  children: [
                    _FooterRow(
                      icon: Icons.psychology_outlined,
                      title: '人格管理',
                      subtitle: '浏览、查看与应用人格',
                      onTap: () {
                        _close();
                        context.push('/personas');
                      },
                    ),
                    _FooterRow(
                      icon: Icons.storefront_outlined,
                      title: '插件市场',
                      subtitle: '发现、安装与更新插件',
                      accent: true,
                      onTap: () {
                        _close();
                        context.push('/market');
                      },
                    ),
                    _FooterRow(
                      icon: Icons.monitor_heart_outlined,
                      title: '轻运维',
                      subtitle: 'Bot · MCP · 插件 · Skill',
                      onTap: () {
                        _close();
                        context.push('/ops');
                      },
                    ),
                    _FooterRow(
                      icon: Icons.tune_outlined,
                      title: '配置管理',
                      subtitle: 'AI 配置与插件配置',
                      onTap: () {
                        _close();
                        context.push('/config-manager');
                      },
                    ),
                    _FooterRow(
                      icon: Icons.settings_outlined,
                      title: '设置',
                      subtitle: profile == null
                          ? '连接 AstrBot 实例'
                          : '${profile.name} · v0.3.0',
                      onTap: () {
                        _close();
                        context.push('/settings');
                      },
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

class _GroupLabel extends StatelessWidget {
  const _GroupLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 13, 10, 6),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.8,
          color: colors.subtle,
        ),
      ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({
    super.key,
    required this.session,
    required this.icon,
    required this.active,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final ChatSession session;
  final IconData icon;
  final bool active;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Material(
        color: active && !selectionMode ? colors.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(13),
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 9, 10, 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color:
                    active && !selectionMode ? colors.line : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                if (active && !selectionMode)
                  Container(
                    width: 3,
                    height: 30,
                    margin: const EdgeInsets.only(right: 7),
                    decoration: BoxDecoration(
                      color: colors.accent,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: active && !selectionMode
                        ? colors.accentSoft
                        : colors.surfaceSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    icon,
                    size: 16,
                    color:
                        active && !selectionMode ? colors.accent : colors.muted,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.2,
                          fontWeight: FontWeight.w600,
                          color: colors.ink,
                        ),
                      ),
                      if (session.preview.trim().isNotEmpty &&
                          session.preview.trim() !=
                              session.displayTitle.trim()) ...[
                        const SizedBox(height: 1.5),
                        Text(
                          ChatHistoryParser.plainPreviewText(session.preview),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: colors.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                if (selectionMode)
                  Container(
                    width: 19,
                    height: 19,
                    decoration: BoxDecoration(
                      color: selected ? colors.accent : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: selected ? colors.accent : colors.lineStrong,
                        width: 1.4,
                      ),
                    ),
                    child: selected
                        ? Icon(Icons.check_rounded,
                            size: 13, color: colors.onAccent)
                        : null,
                  )
                else
                  Text(
                    formatSessionStamp(session.updatedAt),
                    style: TextStyle(
                      fontSize: 9.5,
                      color: colors.subtle,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FooterRow extends StatelessWidget {
  const _FooterRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.accent = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 9, 14, 9),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: accent ? colors.accentSoft : colors.surfaceSoft,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(
                icon,
                size: 16,
                color: accent ? colors.accentDeep : colors.muted,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.ink,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 10, color: colors.subtle),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 17, color: colors.subtle),
          ],
        ),
      ),
    );
  }
}

class _EmptySessions extends StatelessWidget {
  const _EmptySessions({required this.onNewChat});

  final VoidCallback onNewChat;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.forum_outlined, size: 34, color: colors.subtle),
                    const SizedBox(height: 10),
                    Text(
                      '还没有会话',
                      style: AppTheme.serif(size: 19, color: colors.ink),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '发送第一条消息后，会话会出现在这里。',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11.5, color: colors.muted),
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton(
                      onPressed: onNewChat,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(120, 40),
                      ),
                      child: const Text('新建对话'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
