import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/activity_display.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/sessions/application/sessions_controller.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final profilesState = ref.watch(profilesControllerProvider);
    final settings = ref.watch(settingsControllerProvider);
    final active = profilesState.active;
    final credentials = active == null
        ? const AsyncData<bool>(false)
        : ref.watch(hasCredentialsProvider(active.id));
    final credentialsSaved = credentials.valueOrNull ?? false;
    final trusted = profilesState.profiles
        .where((profile) => profile.certFingerprint != null)
        .toList();

    return Scaffold(
      backgroundColor: colors.bg,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
        ),
        title: Column(
          children: [
            const Text('设置'),
            Text(
              active == null ? '未连接' : '${active.name} · v0.3.0',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w400,
                color: colors.muted,
              ),
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: colors.line),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
        children: [
          SectionLabel(
            label: '服务器实例',
            trailing: Text(
              '${profilesState.profiles.length} 个',
              style: TextStyle(fontSize: 10.5, color: colors.accent),
            ),
          ),
          for (final profile in profilesState.profiles)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: _ProfileCard(
                profile: profile,
                active: profile.id == profilesState.activeId,
                onTap: () async {
                  if (profile.id == profilesState.activeId) {
                    return;
                  }
                  await ref
                      .read(profilesControllerProvider.notifier)
                      .setActive(profile.id);
                  ref.read(chatControllerProvider.notifier).newChat();
                  await ref.read(sessionsControllerProvider.notifier).refresh();
                  if (context.mounted) {
                    showAppSnack(context, '已切换到 ${profile.name}');
                  }
                },
                onEdit: () => context.push('/connect', extra: profile),
                onDelete: () => _deleteProfile(context, ref, profile),
              ),
            ),
          DashedAction(
            label: '添加实例',
            onTap: () => context.push('/connect'),
            height: 50,
          ),
          const SizedBox(height: 24),
          const SectionLabel(label: '配置管理'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('AI 配置'),
            subtitle: const Text('编辑现有 Config Profile 的 AI 字段'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push('/config-ai?from=settings'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('插件配置'),
            subtitle: const Text('打开已安装插件的配置列表'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push('/config-plugins?from=settings'),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 8),
            child: Text(
              '系统配置与安全配置 API 存在，但 v0.3.0 主动排除，不会打开系统配置编辑器。',
              style: TextStyle(fontSize: 12, color: colors.muted),
            ),
          ),
          const SizedBox(height: 24),
          SectionLabel(
            label: '外观',
            trailing: Text(
              switch (settings.themeMode) {
                ThemeMode.light => '浅色',
                ThemeMode.dark => '深色',
                ThemeMode.system => '跟随系统',
              },
              style: TextStyle(fontSize: 10.5, color: colors.accent),
            ),
          ),
          _ThemeSegmented(
            value: settings.themeMode,
            onChanged: (mode) => ref
                .read(settingsControllerProvider.notifier)
                .setThemeMode(mode),
          ),
          const SizedBox(height: 24),
          SectionLabel(
            label: '对话',
            trailing: Text(
              settings.streamingEnabled ? 'SSE' : '整段',
              style: AppTheme.mono(
                size: 9.5,
                letterSpacing: 0.6,
                color: colors.accent,
              ),
            ),
          ),
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.line),
            ),
            child: Column(
              children: [
                _SettingsTile(
                  icon: Icons.show_chart_rounded,
                  title: '流式输出',
                  subtitle: '逐块渲染，支持断线续接',
                  trailing: Switch(
                    value: settings.streamingEnabled,
                    onChanged: (value) => ref
                        .read(settingsControllerProvider.notifier)
                        .setStreamingEnabled(value),
                  ),
                ),
                _divider(colors),
                _ActivityDisplayTile(
                  value: settings.activityDisplay,
                  onChanged: (value) => ref
                      .read(settingsControllerProvider.notifier)
                      .setActivityDisplay(value),
                ),
                _divider(colors),
                _SettingsTile(
                  icon: Icons.vertical_align_bottom_rounded,
                  title: '自动跟随滚动',
                  subtitle: '上滑阅读时暂停跟随',
                  trailing: Switch(
                    value: settings.autoScroll,
                    onChanged: (value) => ref
                        .read(settingsControllerProvider.notifier)
                        .setAutoScroll(value),
                  ),
                ),
                _divider(colors),
                _SettingsTile(
                  icon: Icons.edit_outlined,
                  title: '草稿自动保存',
                  subtitle: '按会话缓存在本地',
                  trailing: Switch(
                    value: settings.saveDrafts,
                    onChanged: (value) => ref
                        .read(settingsControllerProvider.notifier)
                        .setSaveDrafts(value),
                  ),
                ),
                _divider(colors),
                _SettingsTile(
                  icon: Icons.waves_rounded,
                  title: '触觉反馈',
                  subtitle: '发送、切换与信任操作',
                  trailing: Switch(
                    value: settings.haptics,
                    onChanged: (value) => ref
                        .read(settingsControllerProvider.notifier)
                        .setHaptics(value),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          SectionLabel(
            label: '安全',
            trailing: Text(
              '${trusted.length} 张证书',
              style: TextStyle(fontSize: 10.5, color: colors.accent),
            ),
          ),
          if (trusted.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.line),
              ),
              child: Row(
                children: [
                  Icon(Icons.verified_user_outlined,
                      size: 18, color: colors.subtle),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '暂无已信任的自签名证书。',
                      style: TextStyle(fontSize: 12, color: colors.muted),
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.line),
              ),
              child: Column(
                children: [
                  for (var index = 0; index < trusted.length; index++) ...[
                    if (index > 0) _divider(colors),
                    _TrustedCertTile(
                      profile: trusted[index],
                      onTap: () => _showCert(context, ref, trusted[index]),
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 24),
          const SectionLabel(label: '登录'),
          if (active == null)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.line),
              ),
              child: Row(
                children: [
                  Icon(Icons.login_rounded, size: 18, color: colors.subtle),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '尚未选择实例。',
                      style: TextStyle(fontSize: 12, color: colors.muted),
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.line),
              ),
              child: Column(
                children: [
                  _SettingsTile(
                    icon: Icons.person_outline_rounded,
                    title: '面板账号',
                    subtitle:
                        '${active.username} · ${credentialsSaved ? '7 天静默登录' : '请重新登录'}',
                    trailing: AppPill(
                      label: credentialsSaved ? '已保存密码' : '需登录',
                      color: credentialsSaved ? colors.success : colors.warning,
                      background: credentialsSaved
                          ? colors.successSoft
                          : colors.warningSoft,
                      compact: true,
                    ),
                  ),
                  _divider(colors),
                  _SettingsTile(
                    icon: Icons.logout_rounded,
                    title: '退出登录',
                    subtitle: '删除已保存的面板密码与 JWT',
                    trailing: TextButton(
                      onPressed: () => _clearCredentials(context, ref, active),
                      child: Text(
                        '清除',
                        style: TextStyle(fontSize: 11.5, color: colors.danger),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 24),
          const SectionLabel(label: '关于'),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const AppLogo(size: 36, radius: 10),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Oh My AstrBot',
                            style: AppTheme.serif(size: 17, color: colors.ink),
                          ),
                          Text(
                            'Claude 式 AstrBot 移动工作台',
                            style:
                                TextStyle(fontSize: 10.5, color: colors.muted),
                          ),
                        ],
                      ),
                    ),
                    AppPill(
                      label: 'v0.3.0',
                      color: colors.muted,
                      background: colors.surfaceSoft,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: 13),
                Divider(color: colors.line, height: 1),
                const SizedBox(height: 11),
                const _AboutRow(label: '接口', value: 'AstrBot OpenAPI v1'),
                const SizedBox(height: 7),
                const _AboutRow(label: '架构', value: 'Flutter · Riverpod · Dio'),
                const SizedBox(height: 7),
                const _AboutRow(label: '设计', value: 'Claude Mobile 暖纸质感'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _divider(AppColors colors) => Divider(color: colors.line, height: 1);

  Future<void> _clearCredentials(
    BuildContext context,
    WidgetRef ref,
    ServerProfile profile,
  ) async {
    final confirmed = await showInstantDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('退出登录'),
        content: Text('删除「${profile.name}」本地保存的面板密码与 JWT？下次使用需要重新登录。'),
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
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    await ref.read(bootstrapProvider).profiles.deleteCredentials(profile.id);
    ref.invalidate(apiClientProvider);
    ref.invalidate(hasCredentialsProvider(profile.id));
    if (context.mounted) {
      showAppSnack(context, '已清除登录凭据');
    }
  }

  Future<void> _deleteProfile(
    BuildContext context,
    WidgetRef ref,
    ServerProfile profile,
  ) async {
    final confirmed = await showInstantDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除实例'),
        content: Text('删除「${profile.name}」及其本地登录凭据？此操作不可撤销。'),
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
    final wasActive =
        ref.read(profilesControllerProvider).activeId == profile.id;
    await ref.read(profilesControllerProvider.notifier).delete(profile.id);
    if (!context.mounted) {
      return;
    }
    if (wasActive) {
      ref.read(chatControllerProvider.notifier).newChat();
      await ref.read(sessionsControllerProvider.notifier).refresh();
    }
    if (ref.read(profilesControllerProvider).profiles.isEmpty) {
      if (!context.mounted) {
        return;
      }
      context.go('/connect');
    } else if (context.mounted) {
      showAppSnack(context, '实例已删除');
    }
  }

  Future<void> _showCert(
    BuildContext context,
    WidgetRef ref,
    ServerProfile profile,
  ) async {
    final fingerprint = profile.certFingerprint;
    if (fingerprint == null) {
      return;
    }
    final remove = await showInstantDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = AppColors.of(dialogContext);
        return AlertDialog(
          title: const Text('已信任证书'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                profile.host,
                style: TextStyle(fontSize: 12.5, color: colors.ink2),
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: colors.surfaceSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _prettyFingerprint(fingerprint),
                  style: AppTheme.mono(
                    size: 10.8,
                    height: 1.6,
                    color: colors.ink2,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('关闭'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: colors.danger),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('移除信任'),
            ),
          ],
        );
      },
    );
    if (remove == true) {
      await ref.read(profilesControllerProvider.notifier).updateProfile(
            profile.copyWith(clearCertFingerprint: true),
          );
      if (context.mounted) {
        showAppSnack(context, '已移除证书信任');
      }
    }
  }

  String _prettyFingerprint(String fingerprint) {
    final parts = fingerprint.split(':');
    final lines = <String>[];
    for (var index = 0; index < parts.length; index += 8) {
      final end = (index + 8).clamp(0, parts.length);
      lines.add(parts.sublist(index, end).join(':'));
    }
    return lines.join('\n');
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.profile,
    required this.active,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  final ServerProfile profile;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Material(
      color: active ? colors.accentFaint : colors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        onLongPress: onDelete,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 12, 12, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: active ? colors.accent : colors.line,
              width: active ? 1.3 : 1,
            ),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: colors.surfaceSoft,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      Icons.dns_outlined,
                      size: 18,
                      color: active ? colors.accent : colors.muted,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                profile.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  color: colors.ink,
                                ),
                              ),
                            ),
                            if (active) ...[
                              const SizedBox(width: 6),
                              AppPill(
                                label: '当前',
                                color: colors.accent,
                                background: colors.accentSoft,
                                compact: true,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 1),
                        Text(
                          profile.baseUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.mono(
                            size: 10,
                            color: colors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (active)
                    Icon(
                      Icons.check_circle_rounded,
                      size: 18,
                      color: colors.success,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  AppPill(
                    label: profile.grantedScopes.isEmpty ? '待检测' : '管理员登录',
                    color: colors.muted,
                    background: colors.surfaceSoft,
                    compact: true,
                  ),
                  if (profile.deniedScopes.isNotEmpty) ...[
                    const SizedBox(width: 5),
                    AppPill(
                      label: '缺少部分权限',
                      color: colors.warning,
                      background: colors.warningSoft,
                      compact: true,
                    ),
                  ],
                  const Spacer(),
                  TextButton(
                    onPressed: onEdit,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(38, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      active ? '编辑' : '切换',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: active ? colors.accent : colors.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemeSegmented extends StatelessWidget {
  const _ThemeSegmented({required this.value, required this.onChanged});

  final ThemeMode value;
  final ValueChanged<ThemeMode> onChanged;

  static const _options = [
    (mode: ThemeMode.light, label: '浅色'),
    (mode: ThemeMode.dark, label: '深色'),
    (mode: ThemeMode.system, label: '跟随系统'),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surfaceSoft,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: [
          for (final option in _options)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(option.mode),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: value == option.mode
                        ? colors.surface
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: value == option.mode
                        ? [
                            BoxShadow(
                              color: colors.shadow,
                              blurRadius: 5,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    option.label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: value == option.mode
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: value == option.mode ? colors.ink : colors.muted,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ActivityDisplayTile extends StatelessWidget {
  const _ActivityDisplayTile({required this.value, required this.onChanged});

  final ActivityDisplay value;
  final ValueChanged<ActivityDisplay> onChanged;

  static const _labels = {
    ActivityDisplay.autoCollapse: '自动折叠',
    ActivityDisplay.alwaysExpand: '始终展开',
    ActivityDisplay.hidden: '隐藏',
  };

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(13, 11, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: colors.surfaceSoft,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 16,
                  color: colors.muted,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '过程展示',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.ink,
                      ),
                    ),
                    Text(
                      '思考与工具步骤的折叠方式',
                      style: TextStyle(fontSize: 10.5, color: colors.subtle),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final mode in ActivityDisplay.values) ...[
                if (mode != ActivityDisplay.values.first)
                  const SizedBox(width: 6),
                Expanded(
                  child: _ActivityOption(
                    label: _labels[mode]!,
                    selected: mode == value,
                    onTap: () => onChanged(mode),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ActivityOption extends StatelessWidget {
  const _ActivityOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? colors.accentFaint : colors.surfaceSoft,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color:
                selected ? colors.accent.withValues(alpha: 0.4) : colors.line,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? colors.accent : colors.muted,
          ),
        ),
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(13, 11, 10, 11),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: colors.surfaceSoft,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 16, color: colors.muted),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.ink,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 10.5, color: colors.subtle),
                ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class _TrustedCertTile extends StatelessWidget {
  const _TrustedCertTile({required this.profile, required this.onTap});

  final ServerProfile profile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(13, 12, 12, 12),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: colors.surfaceSoft,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(
                Icons.shield_outlined,
                size: 16,
                color: colors.success,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile.name,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.ink,
                    ),
                  ),
                  Text(
                    profile.host,
                    style: AppTheme.mono(size: 9.5, color: colors.muted),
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

class _AboutRow extends StatelessWidget {
  const _AboutRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      children: [
        SizedBox(
          width: 48,
          child: Text(
            label,
            style: TextStyle(fontSize: 11, color: colors.subtle),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(fontSize: 11, color: colors.ink2),
          ),
        ),
      ],
    );
  }
}
