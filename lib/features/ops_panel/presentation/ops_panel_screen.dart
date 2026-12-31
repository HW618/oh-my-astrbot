import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';
import 'package:oh_my_astrbot/core/models/plugin_market_models.dart';
import 'package:oh_my_astrbot/features/market/application/market_controller.dart';
import 'package:oh_my_astrbot/features/ops_panel/application/ops_controller.dart';
import 'package:oh_my_astrbot/shared/utils/formatters.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';

enum _OpsTab { overview, bot, mcp, plugin, skill }

class OpsPanelScreen extends ConsumerStatefulWidget {
  const OpsPanelScreen({super.key, this.initialTab});

  final String? initialTab;

  @override
  ConsumerState<OpsPanelScreen> createState() => _OpsPanelScreenState();
}

class _OpsPanelScreenState extends ConsumerState<OpsPanelScreen> {
  late _OpsTab _tab;
  String? _lastError;

  @override
  void initState() {
    super.initState();
    _tab = _OpsTab.values.firstWhere(
      (tab) => tab.name == widget.initialTab,
      orElse: () => _OpsTab.overview,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final hasCache = ref.read(opsControllerProvider).lastUpdated != null;
      ref.read(opsControllerProvider.notifier).load(silent: hasCache);
      if (_tab == _OpsTab.plugin) {
        ref.read(marketControllerProvider.notifier).load();
      }
    });
  }

  Future<void> _refresh() => ref.read(opsControllerProvider.notifier).load();

  void _selectTab(_OpsTab tab) {
    setState(() => _tab = tab);
    if (tab == _OpsTab.plugin) {
      ref.read(marketControllerProvider.notifier).load();
    }
  }

  bool _denied(String scope) {
    // Dashboard JWT sessions carry every scope. Stale API-key scope snapshots
    // must not lock the panel; a genuine 403 is surfaced by the request itself.
    return false;
  }

  Future<void> _toggleBot(BotInfo bot, bool value) async {
    await ref.read(opsControllerProvider.notifier).toggleBot(bot, value);
    _afterAction('Bot 已${value ? '启用' : '停用'}');
  }

  Future<void> _testBot(BotInfo bot) async {
    await ref.read(opsControllerProvider.notifier).testBot(bot);
    _afterAction('Bot 测试已提交');
  }

  Future<void> _toggleMcp(McpServerInfo server, bool value) async {
    await ref.read(opsControllerProvider.notifier).toggleMcp(server, value);
    _afterAction('MCP 已${value ? '启用' : '停用'}');
  }

  Future<void> _testMcp(McpServerInfo server) async {
    await ref.read(opsControllerProvider.notifier).testMcp(server);
    _afterAction('MCP 测试已提交');
  }

  Future<void> _togglePlugin(PluginInfo plugin, bool value) async {
    await ref.read(opsControllerProvider.notifier).togglePlugin(plugin, value);
    _afterAction('插件已${value ? '启用' : '停用'}');
  }

  Future<void> _reloadPlugin(PluginInfo plugin) async {
    await ref.read(opsControllerProvider.notifier).reloadPlugin(plugin);
    _afterAction('插件重载已提交');
  }

  Future<void> _toggleSkill(SkillInfo skill, bool value) async {
    await ref.read(opsControllerProvider.notifier).toggleSkill(skill, value);
    _afterAction('Skill 已${value ? '启用' : '停用'}');
  }

  void _afterAction(String message) {
    if (!mounted) {
      return;
    }
    final error = ref.read(opsControllerProvider).error;
    if (error != null) {
      showAppSnack(context, error, error: true);
      ref.read(opsControllerProvider.notifier).clearError();
    } else {
      showAppSnack(context, message);
    }
  }

  Future<void> _openImSheet() async {
    final state = ref.read(opsControllerProvider);
    final sent = await showInstantModalSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final colors = AppColors.of(sheetContext);
        return Container(
          height: MediaQuery.sizeOf(sheetContext).height * 0.74,
          decoration: BoxDecoration(
            color: colors.bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: ImMessageSheet(
            imBots: state.snapshot.imBots,
            canWrite: !_denied('im'),
          ),
        );
      },
    );
    if (sent == true && mounted) {
      showAppSnack(context, 'IM 消息已发送');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final profile = ref.watch(activeProfileProvider);
    final state = ref.watch(opsControllerProvider);
    final denied = [
      for (final scope in const ['bot', 'mcp', 'plugin', 'skill', 'im'])
        if (_denied(scope)) scope,
    ];

    ref.listen(opsControllerProvider, (previous, next) {
      if (next.error != null && next.error != previous?.error) {
        if (_lastError != next.error) {
          _lastError = next.error;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              showAppSnack(context, next.error!, error: true);
            }
          });
        }
      }
    });

    return Scaffold(
      backgroundColor: colors.bg,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
        ),
        title: Column(
          children: [
            const Text('轻运维'),
            Text(
              profile == null
                  ? '未连接'
                  : '${profile.name} · ${denied.isEmpty ? '管理权限可用' : '只读权限部分开放'}',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w400,
                color: colors.muted,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _openImSheet,
            icon: const Icon(Icons.send_outlined, size: 19),
            tooltip: '发送 IM 消息',
          ),
          IconButton(
            onPressed: state.loading ? null : _refresh,
            icon: state.loading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 1.8),
                  )
                : const Icon(Icons.refresh_rounded, size: 20),
            tooltip: '刷新',
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: colors.line),
        ),
      ),
      body: Column(
        children: [
          _TabBar(
            selected: _tab,
            onChanged: _selectTab,
          ),
          Expanded(
            child: RefreshIndicator(
              color: colors.accent,
              backgroundColor: colors.surface,
              onRefresh: _refresh,
              child: _buildTabBody(state, denied),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBody(OpsState state, List<String> denied) {
    final items = state.loading && state.lastUpdated == null
        ? const <Widget>[
            Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Center(child: CircularProgressIndicator()),
            ),
          ]
        : <Widget>[
            if (denied.isNotEmpty) _LockBanner(scopes: denied),
            ...switch (_tab) {
              _OpsTab.overview => _buildOverview(state, denied),
              _OpsTab.bot => _buildBots(state, denied),
              _OpsTab.mcp => _buildMcp(state, denied),
              _OpsTab.plugin => _buildPlugins(state, denied),
              _OpsTab.skill => _buildSkills(state, denied),
            },
          ];

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
      itemCount: items.length,
      itemBuilder: (context, index) => items[index],
    );
  }

  List<Widget> _buildOverview(OpsState state, List<String> denied) {
    final snapshot = state.snapshot;
    final colors = AppColors.of(context);
    return [
      _RuntimeCard(snapshot: snapshot),
      const SizedBox(height: 18),
      _SectionHeader(
        label: 'BOT 状态',
        trailing: '${snapshot.bots.length} 个',
      ),
      if (snapshot.bots.isEmpty)
        const _EmptyHint(text: '当前 Scope 无法读取 Bot 列表。')
      else
        for (final bot in snapshot.bots.take(3))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _BotCard(
              bot: bot,
              busy: state.isBusy(bot.id),
              canWrite: !denied.contains('bot'),
              onToggle: (value) => _toggleBot(bot, value),
              onTest: () => _testBot(bot),
            ),
          ),
      const SizedBox(height: 14),
      _SectionHeader(
        label: 'MCP 服务',
        trailing:
            '${snapshot.onlineMcpCount} 在线 · ${snapshot.mcpServers.length} 总',
      ),
      if (snapshot.mcpServers.isEmpty)
        const _EmptyHint(text: '当前 Scope 无法读取 MCP 列表。')
      else
        for (final server in snapshot.mcpServers.take(3))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _McpCard(
              server: server,
              busy: state.isBusy('mcp-${server.name}'),
              canWrite: !denied.contains('mcp'),
              onToggle: (value) => _toggleMcp(server, value),
              onTest: () => _testMcp(server),
            ),
          ),
      const SizedBox(height: 14),
      _SectionHeader(
        label: '插件',
        trailing:
            '${snapshot.enabledPluginCount} 启用 · ${snapshot.failedPluginCount} 失败',
      ),
      if (snapshot.plugins.isEmpty)
        const _EmptyHint(text: '当前 Scope 无法读取插件列表。')
      else
        for (final plugin in snapshot.plugins.take(4))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _PluginCard(
              plugin: plugin,
              busy: state.isBusy('plugin-${plugin.id}'),
              canWrite: !denied.contains('plugin'),
              onToggle: (value) => _togglePlugin(plugin, value),
              onReload: () => _reloadPlugin(plugin),
            ),
          ),
      const SizedBox(height: 14),
      Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.line),
        ),
        child: InkWell(
          onTap: _openImSheet,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: colors.accentSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.send_outlined,
                    size: 17,
                    color: colors.accent,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '发送 IM 主动消息',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colors.ink,
                        ),
                      ),
                      Text(
                        '通过 UMO 直接推送到 QQ / Telegram 等平台',
                        style: TextStyle(fontSize: 10.5, color: colors.muted),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded,
                    size: 18, color: colors.subtle),
              ],
            ),
          ),
        ),
      ),
      if (state.lastUpdated != null)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text(
            '更新于 ${formatClock(state.lastUpdated!)} · 下拉刷新',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10, color: colors.subtle),
          ),
        ),
    ];
  }

  List<Widget> _buildBots(OpsState state, List<String> denied) {
    final snapshot = state.snapshot;
    return [
      _SectionHeader(
        label: 'Bot 实例',
        trailing: '${snapshot.onlineBotCount}/${snapshot.bots.length} 在线',
      ),
      if (denied.contains('bot'))
        const _EmptyHint(text: '当前登录态缺少 Bot 权限，无法启停 Bot。'),
      if (snapshot.bots.isEmpty)
        const _EmptyHint(text: '暂无 Bot 数据。')
      else
        for (final bot in snapshot.bots)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _BotCard(
              bot: bot,
              busy: state.isBusy(bot.id),
              canWrite: !denied.contains('bot'),
              onToggle: (value) => _toggleBot(bot, value),
              onTest: () => _testBot(bot),
            ),
          ),
    ];
  }

  List<Widget> _buildMcp(OpsState state, List<String> denied) {
    final snapshot = state.snapshot;
    return [
      _SectionHeader(
        label: 'MCP Server',
        trailing: '${snapshot.onlineMcpCount} 在线',
      ),
      if (denied.contains('mcp'))
        const _EmptyHint(text: '当前登录态缺少 MCP 权限，无法启停 MCP。'),
      if (snapshot.mcpServers.isEmpty)
        const _EmptyHint(text: '暂无 MCP Server 数据。')
      else
        for (final server in snapshot.mcpServers)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _McpCard(
              server: server,
              busy: state.isBusy('mcp-${server.name}'),
              canWrite: !denied.contains('mcp'),
              onToggle: (value) => _toggleMcp(server, value),
              onTest: () => _testMcp(server),
            ),
          ),
    ];
  }

  List<Widget> _buildPlugins(OpsState state, List<String> denied) {
    final snapshot = state.snapshot;
    final market = ref.watch(marketControllerProvider);
    return [
      _MarketEntryCard(
        installedCount: market.installedCount > 0
            ? market.installedCount
            : snapshot.plugins.length,
        updateCount: market.updateCount,
        unsupported: market.unsupported && market.catalog == null,
        onTap: () => context.push('/market'),
      ),
      const SizedBox(height: 14),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('插件配置'),
        subtitle: const Text('编辑已安装插件的配置与日志级别'),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => context.push('/config-plugins?from=ops'),
      ),
      const SizedBox(height: 8),
      _SectionHeader(
        label: '插件',
        trailing:
            '${snapshot.enabledPluginCount} 启用 · ${snapshot.failedPluginCount} 失败',
      ),
      if (denied.contains('plugin'))
        const _EmptyHint(text: '当前登录态缺少插件权限，无法启停插件。'),
      if (snapshot.plugins.isEmpty)
        const _EmptyHint(text: '还没有插件，去插件市场看看。')
      else
        for (final plugin in snapshot.plugins)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _PluginCard(
              plugin: plugin,
              link: market.linkFor(plugin),
              busy: state.isBusy('plugin-${plugin.id}'),
              canWrite: !denied.contains('plugin'),
              onToggle: (value) => _togglePlugin(plugin, value),
              onReload: () => _reloadPlugin(plugin),
            ),
          ),
    ];
  }

  List<Widget> _buildSkills(OpsState state, List<String> denied) {
    final snapshot = state.snapshot;
    return [
      _SectionHeader(
        label: 'Skill',
        trailing: '${snapshot.skills.length} 个',
      ),
      if (denied.contains('skill'))
        const _EmptyHint(text: '当前登录态缺少 Skill 权限，无法启停 Skill。'),
      if (snapshot.skills.isEmpty)
        const _EmptyHint(text: '暂无 Skill 数据。')
      else
        for (final skill in snapshot.skills)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _SkillCard(
              skill: skill,
              busy: state.isBusy('skill-${skill.name}'),
              canWrite: !denied.contains('skill'),
              onToggle: (value) => _toggleSkill(skill, value),
            ),
          ),
    ];
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.selected, required this.onChanged});

  final _OpsTab selected;
  final ValueChanged<_OpsTab> onChanged;

  static const _labels = {
    _OpsTab.overview: '概览',
    _OpsTab.bot: 'Bot',
    _OpsTab.mcp: 'MCP',
    _OpsTab.plugin: '插件',
    _OpsTab.skill: 'Skill',
  };

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: colors.surfaceSoft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.line),
        ),
        child: Row(
          children: [
            for (final tab in _OpsTab.values)
              Expanded(
                child: GestureDetector(
                  onTap: () => onChanged(tab),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color:
                          selected == tab ? colors.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                      boxShadow: selected == tab
                          ? [
                              BoxShadow(
                                color: colors.shadow,
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      _labels[tab] ?? '',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight:
                            selected == tab ? FontWeight.w600 : FontWeight.w400,
                        color: selected == tab ? colors.ink : colors.muted,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RuntimeCard extends StatelessWidget {
  const _RuntimeCard({required this.snapshot});

  final OpsSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFFF7F4EC);
    const muted = Color(0xFFA8A49A);
    const accent = Color(0xFFD97757);
    const success = Color(0xFF8BB99F);
    return Container(
      padding: const EdgeInsets.fromLTRB(17, 15, 17, 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF2A2825), Color(0xFF141413)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: const Color(0x1AFFFFFF)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.dns_outlined, size: 15, color: muted),
              const SizedBox(width: 7),
              Text(
                'AstrBot 运行概览',
                style: TextStyle(
                  color: ink.withValues(alpha: 0.85),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: success.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    StatusDot(color: success, size: 5),
                    SizedBox(width: 5),
                    Text(
                      '运行中',
                      style: TextStyle(
                        color: success,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Text(
            snapshot.uptimeText ?? '持续运行',
            style: AppTheme.serif(
              size: 31,
              color: ink,
              height: 1.15,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            snapshot.lastRestartText == null
                ? '自托管实例状态正常'
                : '上次重启 ${snapshot.lastRestartText}',
            style: const TextStyle(color: muted, fontSize: 10.5),
          ),
          const SizedBox(height: 14),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.09)),
          const SizedBox(height: 12),
          Row(
            children: [
              _DarkMetric(
                value: '${snapshot.todayMessages ?? 0}',
                label: '今日消息',
              ),
              const SizedBox(width: 24),
              _DarkMetric(
                value: '${snapshot.enabledPluginCount}',
                label: '启用插件',
              ),
              const SizedBox(width: 24),
              _DarkMetric(
                value: '${snapshot.onlineMcpCount}',
                label: 'MCP 在线',
              ),
              const Spacer(),
              const CustomPaint(
                size: Size(74, 32),
                painter: _SparklinePainter(
                  values: [3.2, 3.8, 3.1, 5.0, 4.4, 6.2, 5.9, 7.4],
                  color: accent,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DarkMetric extends StatelessWidget {
  const _DarkMetric({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: AppTheme.mono(
            size: 17,
            weight: FontWeight.w600,
            color: const Color(0xFFF7F4EC),
          ),
        ),
        Text(
          label,
          style: const TextStyle(color: Color(0xFFA8A49A), fontSize: 9.5),
        ),
      ],
    );
  }
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) {
      return;
    }
    final maxValue = values.reduce((a, b) => a > b ? a : b);
    final minValue = values.reduce((a, b) => a < b ? a : b);
    final range =
        (maxValue - minValue).abs() < 0.01 ? 1.0 : maxValue - minValue;
    final path = Path();
    for (var index = 0; index < values.length; index++) {
      final x = size.width * index / (values.length - 1).clamp(1, 1000);
      final normalized = (values[index] - minValue) / range;
      final y = size.height - 3 - normalized * (size.height - 8);
      if (index == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, paint);

    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.22),
            color.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.color != color;
}

class _LockBanner extends StatelessWidget {
  const _LockBanner({required this.scopes});

  final List<String> scopes;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: colors.warningSoft,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: colors.warning.withValues(alpha: 0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline_rounded, size: 15, color: colors.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '当前登录态缺少 ${scopes.join(' / ')} 写权限：可查看状态，但对应启停操作将失败。',
              style: TextStyle(
                fontSize: 11,
                height: 1.5,
                color: colors.warning,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label, this.trailing});

  final String label;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label.toUpperCase(),
              style: TextStyle(
                fontSize: 10,
                letterSpacing: 1.1,
                fontWeight: FontWeight.w500,
                color: colors.subtle,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: TextStyle(fontSize: 10, color: colors.muted),
            ),
        ],
      ),
    );
  }
}

class _BotCard extends StatelessWidget {
  const _BotCard({
    required this.bot,
    required this.busy,
    required this.canWrite,
    required this.onToggle,
    required this.onTest,
  });

  final BotInfo bot;
  final bool busy;
  final bool canWrite;
  final ValueChanged<bool> onToggle;
  final VoidCallback onTest;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.surfaceSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child:
                Icon(Icons.smart_toy_outlined, size: 17, color: colors.muted),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        bot.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    AppPill(
                      label: bot.online ? '在线' : '离线',
                      color: bot.online ? colors.success : colors.muted,
                      background:
                          bot.online ? colors.successSoft : colors.surfaceSoft,
                      compact: true,
                    ),
                  ],
                ),
                if (bot.subtitle.isNotEmpty)
                  Text(
                    bot.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, color: colors.muted),
                  ),
              ],
            ),
          ),
          if (busy)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else ...[
            TextButton(
              onPressed: canWrite ? onTest : null,
              style: TextButton.styleFrom(
                minimumSize: const Size(34, 30),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                '测试',
                style: TextStyle(
                  fontSize: 10.5,
                  color: canWrite ? colors.accent : colors.subtle,
                ),
              ),
            ),
            Switch(
              value: bot.enabled,
              onChanged: canWrite ? onToggle : null,
            ),
          ],
        ],
      ),
    );
  }
}

class _McpCard extends StatelessWidget {
  const _McpCard({
    required this.server,
    required this.busy,
    required this.canWrite,
    required this.onToggle,
    required this.onTest,
  });

  final McpServerInfo server;
  final bool busy;
  final bool canWrite;
  final ValueChanged<bool> onToggle;
  final VoidCallback onTest;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.surfaceSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.construction_rounded,
              size: 17,
              color: colors.muted,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        server.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.mono(
                          size: 12.5,
                          weight: FontWeight.w600,
                          color: colors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    AppPill(
                      label: server.online ? '在线' : '离线',
                      color: server.online ? colors.success : colors.muted,
                      background: server.online
                          ? colors.successSoft
                          : colors.surfaceSoft,
                      compact: true,
                    ),
                    if (server.lastError != null) ...[
                      const SizedBox(width: 4),
                      AppPill(
                        label: '1 次超时',
                        color: colors.warning,
                        background: colors.warningSoft,
                        compact: true,
                      ),
                    ],
                  ],
                ),
                if (server.subtitle.isNotEmpty)
                  Text(
                    server.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, color: colors.muted),
                  ),
              ],
            ),
          ),
          if (busy)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else ...[
            TextButton(
              onPressed: canWrite ? onTest : null,
              style: TextButton.styleFrom(
                minimumSize: const Size(34, 30),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                '测试',
                style: TextStyle(
                  fontSize: 10.5,
                  color: canWrite ? colors.accent : colors.subtle,
                ),
              ),
            ),
            Switch(
              value: server.enabled,
              onChanged: canWrite ? onToggle : null,
            ),
          ],
        ],
      ),
    );
  }
}

class _PluginCard extends StatelessWidget {
  const _PluginCard({
    required this.plugin,
    this.link,
    required this.busy,
    required this.canWrite,
    required this.onToggle,
    required this.onReload,
  });

  final PluginInfo plugin;
  final InstalledMarketLink? link;
  final bool busy;
  final bool canWrite;
  final ValueChanged<bool> onToggle;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: plugin.failed
              ? colors.danger.withValues(alpha: 0.3)
              : colors.line,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: plugin.failed ? colors.dangerSoft : colors.surfaceSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.extension_outlined,
              size: 17,
              color: plugin.failed ? colors.danger : colors.muted,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        plugin.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: colors.ink,
                        ),
                      ),
                    ),
                    if (plugin.failed) ...[
                      const SizedBox(width: 6),
                      AppPill(
                        label: '失败',
                        color: colors.danger,
                        background: colors.dangerSoft,
                        compact: true,
                      ),
                    ],
                    if (link?.updateAvailable == true) ...[
                      const SizedBox(width: 6),
                      AppPill(
                        label: '可更新',
                        color: colors.accentDeep,
                        background: colors.accentSoft,
                        compact: true,
                      ),
                    ],
                  ],
                ),
                if (plugin.subtitle.isNotEmpty)
                  Text(
                    plugin.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, color: colors.muted),
                  ),
              ],
            ),
          ),
          if (busy)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else ...[
            IconButton(
              onPressed: canWrite ? onReload : null,
              icon: Icon(
                Icons.refresh_rounded,
                size: 17,
                color: canWrite ? colors.muted : colors.subtle,
              ),
              tooltip: '重载',
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              padding: EdgeInsets.zero,
            ),
            Switch(
              value: plugin.enabled,
              onChanged: canWrite ? onToggle : null,
            ),
          ],
        ],
      ),
    );
  }
}

class _MarketEntryCard extends StatelessWidget {
  const _MarketEntryCard({
    required this.installedCount,
    required this.updateCount,
    required this.unsupported,
    required this.onTap,
  });

  final int installedCount;
  final int updateCount;
  final bool unsupported;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 13, 12, 13),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [colors.accentFaint, colors.surface],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.accentSoft),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: colors.accent,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  Icons.storefront_rounded,
                  size: 21,
                  color: colors.onAccent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '发现更多插件',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: colors.ink,
                          ),
                        ),
                        if (updateCount > 0) ...[
                          const SizedBox(width: 6),
                          AppPill(
                            label: '$updateCount 可更新',
                            color: colors.accentDeep,
                            background: colors.accentSoft,
                            compact: true,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      unsupported
                          ? '当前 AstrBot 版本不支持插件市场'
                          : '浏览插件市场，安装后在这里启停与管理',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: colors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (installedCount > 0)
                Text(
                  '$installedCount 已安装',
                  style: TextStyle(fontSize: 10.5, color: colors.muted),
                ),
              Icon(
                Icons.chevron_right_rounded,
                size: 19,
                color: colors.accentDeep,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SkillCard extends StatelessWidget {
  const _SkillCard({
    required this.skill,
    required this.busy,
    required this.canWrite,
    required this.onToggle,
  });

  final SkillInfo skill;
  final bool busy;
  final bool canWrite;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.surfaceSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.school_outlined, size: 17, color: colors.muted),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  skill.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.ink,
                  ),
                ),
                if (skill.description != null && skill.description!.isNotEmpty)
                  Text(
                    skill.description!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, color: colors.muted),
                  ),
              ],
            ),
          ),
          if (busy)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Switch(
              value: skill.enabled,
              onChanged: canWrite ? onToggle : null,
            ),
        ],
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.line),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11.5, color: colors.muted),
      ),
    );
  }
}

class ImMessageSheet extends ConsumerStatefulWidget {
  const ImMessageSheet({
    super.key,
    required this.imBots,
    required this.canWrite,
  });

  final List<ImBotInfo> imBots;
  final bool canWrite;

  @override
  ConsumerState<ImMessageSheet> createState() => _ImMessageSheetState();
}

class _ImMessageSheetState extends ConsumerState<ImMessageSheet> {
  late final TextEditingController _umoController;
  final TextEditingController _messageController = TextEditingController();
  String? _botId;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _botId = widget.imBots.isNotEmpty ? widget.imBots.first.id : null;
    _umoController = TextEditingController();
  }

  @override
  void dispose() {
    _umoController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final umo = _umoController.text.trim();
    final message = _messageController.text.trim();
    if (umo.isEmpty) {
      setState(() => _error = '请填写目标 UMO。');
      return;
    }
    if (message.isEmpty) {
      setState(() => _error = '请填写消息内容。');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    await ref.read(opsControllerProvider.notifier).sendImMessage(
          umo: umo,
          message: message,
        );
    if (!mounted) {
      return;
    }
    final opsError = ref.read(opsControllerProvider).error;
    if (opsError != null) {
      setState(() {
        _sending = false;
        _error = opsError;
      });
      ref.read(opsControllerProvider.notifier).clearError();
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      children: [
        const SizedBox(height: 10),
        Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(
            color: colors.lineStrong,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 14, 14, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '发送 IM 消息',
                  style: AppTheme.serif(size: 23, color: colors.ink),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context, false),
                icon: Icon(Icons.close_rounded, size: 20, color: colors.muted),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
            children: [
              if (!widget.canWrite)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.dangerSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '当前登录态缺少 IM 权限，发送将失败。',
                    style: TextStyle(fontSize: 11, color: colors.danger),
                  ),
                ),
              const _SheetLabel(label: '目标 Bot', trailing: 'scope: im'),
              if (widget.imBots.isEmpty)
                TextField(
                  controller: _umoController,
                  decoration: const InputDecoration(
                    hintText: 'qq_official:FriendMessage:2******8',
                  ),
                )
              else
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    for (final bot in widget.imBots)
                      ChoiceChip(
                        label: Text(bot.name),
                        selected: _botId == bot.id,
                        onSelected: (_) => setState(() {
                          _botId = bot.id;
                          _umoController.clear();
                        }),
                      ),
                  ],
                ),
              const SizedBox(height: 14),
              const _SheetLabel(label: 'UMO'),
              TextField(
                controller: _umoController,
                decoration: const InputDecoration(
                  hintText: 'qq_official:FriendMessage:2******8',
                ),
              ),
              const SizedBox(height: 14),
              const _SheetLabel(label: '消息内容'),
              TextField(
                controller: _messageController,
                minLines: 4,
                maxLines: 6,
                decoration: const InputDecoration(
                  hintText: '今天的 AstrBot 巡检已完成，运行正常。',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 11, color: colors.danger),
                ),
              ],
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.accentFaint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(Icons.shield_outlined, size: 14, color: colors.accent),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '将通过 POST /api/v1/im/messages 主动推送，请确认 UMO 正确。',
                        style: TextStyle(
                          fontSize: 10.5,
                          height: 1.45,
                          color: colors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(
            22,
            10,
            22,
            14 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.line)),
          ),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _sending || !widget.canWrite ? null : _send,
              child: _sending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('发送消息'),
            ),
          ),
        ),
      ],
    );
  }
}

class _SheetLabel extends StatelessWidget {
  const _SheetLabel({required this.label, this.trailing});

  final String label;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label.toUpperCase(),
              style: TextStyle(
                fontSize: 9.5,
                letterSpacing: 0.9,
                color: colors.subtle,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: AppTheme.mono(size: 9, color: colors.subtle),
            ),
        ],
      ),
    );
  }
}
