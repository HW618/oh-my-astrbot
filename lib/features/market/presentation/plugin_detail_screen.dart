import 'dart:async';

import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';
import 'package:oh_my_astrbot/core/models/plugin_market_models.dart';
import 'package:oh_my_astrbot/features/market/application/market_controller.dart';
import 'package:oh_my_astrbot/features/market/presentation/market_session_sheet.dart';
import 'package:oh_my_astrbot/features/market/presentation/market_widgets.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';

class PluginDetailScreen extends ConsumerStatefulWidget {
  const PluginDetailScreen({super.key, required this.marketKey});

  final String marketKey;

  @override
  ConsumerState<PluginDetailScreen> createState() => _PluginDetailScreenState();
}

class _PluginDetailScreenState extends ConsumerState<PluginDetailScreen> {
  bool _expanded = false;
  bool _enabling = false;
  bool _uninstalling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = ref.read(marketControllerProvider);
      if (state.catalog == null) {
        ref.read(marketControllerProvider.notifier).load();
      }
    });
  }

  MarketController get _controller =>
      ref.read(marketControllerProvider.notifier);

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final state = ref.watch(marketControllerProvider);
    final plugin = state.pluginByKey(widget.marketKey);
    if (plugin == null) {
      return Scaffold(
        backgroundColor: colors.bg,
        appBar: _appBar(context, null),
        body: Center(
          child: state.loading || state.catalog == null
              ? CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.accent,
                )
              : Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.extension_off_outlined,
                        size: 40,
                        color: colors.subtle,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '插件不存在或已下架',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '市场数据可能已更新，返回列表重新选择。',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: colors.muted),
                      ),
                      const SizedBox(height: 18),
                      OutlinedButton(
                        onPressed: () => context.pop(),
                        child: const Text('返回市场'),
                      ),
                    ],
                  ),
                ),
        ),
      );
    }

    final link = state.linkByKey(plugin.key);
    final installed = link?.installed;
    final categoryLabel = _categoryLabel(state.catalog, plugin.category);

    return Scaffold(
      backgroundColor: colors.bg,
      appBar: _appBar(context, plugin),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 26),
        children: [
          _Hero(plugin: plugin, installed: installed, link: link),
          const SizedBox(height: 14),
          _StatsRow(plugin: plugin, installed: installed),
          const SizedBox(height: 14),
          MarketCompatibilityNote(plugin: plugin),
          const SizedBox(height: 16),
          const SectionLabel(label: '插件介绍'),
          if (plugin.description == null || plugin.description!.trim().isEmpty)
            Text(
              '该插件没有提供描述，可前往源代码仓库了解详情。',
              style:
                  TextStyle(fontSize: 12.5, height: 1.65, color: colors.muted),
            )
          else ...[
            Text(
              plugin.description!.trim(),
              maxLines: _expanded ? null : 6,
              overflow: _expanded ? null : TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.7,
                color: colors.ink2,
              ),
            ),
            if (plugin.description!.trim().length > 120)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  child: Text(_expanded ? '收起' : '展开全文'),
                ),
              ),
          ],
          if (plugin.tags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in plugin.tags.take(8)) _Tag(label: '#$tag'),
                if (categoryLabel != null)
                  _Tag(label: categoryLabel, accent: true),
                for (final platform in plugin.supportPlatforms.take(4))
                  _Tag(label: platform),
              ],
            ),
          ],
          const SizedBox(height: 18),
          const SectionLabel(label: '来源与信息'),
          Container(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.line),
            ),
            child: Column(
              children: [
                MarketInfoRow(
                  icon: Icons.extension_outlined,
                  label: '插件标识',
                  value: plugin.key,
                  onTap: () => copyPluginKey(context, plugin),
                ),
                Divider(height: 1, color: colors.line),
                MarketInfoRow(
                  icon: Icons.code_rounded,
                  label: '源代码仓库',
                  value: _shortRepo(plugin.repo),
                  onTap: plugin.repo == null
                      ? null
                      : () => openMarketLink(
                            context,
                            plugin.repo,
                            label: '源代码仓库',
                          ),
                ),
                if (plugin.changelogUrl != null || installed != null) ...[
                  Divider(height: 1, color: colors.line),
                  MarketInfoRow(
                    icon: Icons.receipt_long_outlined,
                    label: '更新日志',
                    value: installed != null ? '查看版本变更' : '在浏览器查看',
                    onTap: () => _showChangelog(plugin, installed),
                  ),
                ],
                if (installed != null) ...[
                  Divider(height: 1, color: colors.line),
                  MarketInfoRow(
                    icon: Icons.download_done_rounded,
                    label: '安装来源',
                    value: switch (installed.installMethod) {
                      'market' => '官方插件市场',
                      null || '' => '本地或手动安装',
                      _ => installed.installMethod!,
                    },
                  ),
                  Divider(height: 1, color: colors.line),
                  MarketInfoRow(
                    icon: Icons.folder_outlined,
                    label: '插件目录',
                    value: 'plugins/${installed.rootDirName ?? plugin.name}',
                  ),
                ],
              ],
            ),
          ),
          if (installed != null) ...[
            const SizedBox(height: 18),
            const SectionLabel(label: '已安装管理'),
            _InstalledManagement(
              plugin: plugin,
              installed: installed,
              link: link,
              enabling: _enabling,
              onToggle: (value) => _toggleEnabled(installed, value),
              onReadme: () => _showReadme(installed),
              onReload: () => _reload(installed),
              onUninstall:
                  _uninstalling ? null : () => _uninstall(plugin, installed),
              uninstalling: _uninstalling,
            ),
          ],
        ],
      ),
      bottomNavigationBar: _buildBottomBar(context, plugin, link),
    );
  }

  PreferredSizeWidget _appBar(BuildContext context, MarketPlugin? plugin) {
    final colors = AppColors.of(context);
    return AppBar(
      leading: IconButton(
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
      ),
      title: Column(
        children: [
          const Text('插件详情'),
          Text(
            plugin?.author ?? '插件市场',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w400,
              color: colors.muted,
            ),
          ),
        ],
      ),
      actions: [
        if (plugin != null)
          PopupMenuButton<String>(
            icon: Icon(Icons.more_horiz_rounded, color: colors.ink2),
            onSelected: (value) {
              if (value == 'copy') {
                copyPluginKey(context, plugin);
              } else if (value == 'repo') {
                openMarketLink(context, plugin.repo, label: '源代码仓库');
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'copy', child: Text('复制插件标识')),
              if (plugin.repo != null)
                const PopupMenuItem(value: 'repo', child: Text('在浏览器打开仓库')),
            ],
          ),
        const SizedBox(width: 4),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: colors.line),
      ),
    );
  }

  Widget _buildBottomBar(
    BuildContext context,
    MarketPlugin plugin,
    InstalledMarketLink? link,
  ) {
    final colors = AppColors.of(context);
    final installed = link?.installed;
    final canAct = ref.watch(marketControllerProvider).session == null;
    Widget button;
    if (!plugin.isCompatible) {
      button = FilledButton(
        onPressed: null,
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        child: const Text('与当前实例不兼容'),
      );
    } else if (installed != null && link?.updateAvailable == true) {
      button = FilledButton(
        onPressed: canAct ? () => _update(plugin, link!) : null,
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        child: Text('更新到 v${plugin.version ?? '最新'}'),
      );
    } else if (installed != null) {
      button = OutlinedButton(
        onPressed: null,
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        child: Text(
          link?.localNewer == true
              ? '已安装（本地版本更高）'
              : '已是最新 v${installed.version ?? '—'}',
        ),
      );
    } else {
      button = FilledButton(
        onPressed: canAct ? () => _install(plugin) : null,
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        child: const Text('安装插件'),
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: colors.bg,
        border: Border(top: BorderSide(color: colors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!plugin.isCompatible) ...[
              Text(
                plugin.supportMessage ??
                    (plugin.astrbotVersion == null
                        ? '当前实例版本不满足插件要求。'
                        : '需要 AstrBot ≥ ${plugin.astrbotVersion}，升级后再安装。'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: colors.danger),
              ),
              const SizedBox(height: 8),
            ],
            SizedBox(width: double.infinity, child: button),
          ],
        ),
      ),
    );
  }

  Future<void> _install(MarketPlugin plugin) async {
    final confirmed = await showMarketInstallConfirm(
      context: context,
      plugin: plugin,
    );
    if (confirmed != true || !mounted) {
      return;
    }
    unawaited(_controller.startInstall(plugin));
    await showMarketSessionSheet(context);
  }

  Future<void> _update(MarketPlugin plugin, InstalledMarketLink link) async {
    final confirmed = await showMarketInstallConfirm(
      context: context,
      plugin: plugin,
      link: link,
    );
    if (confirmed != true || !mounted) {
      return;
    }
    unawaited(_controller.startUpdate(plugin, link.installed));
    await showMarketSessionSheet(context);
  }

  Future<void> _toggleEnabled(PluginInfo installed, bool value) async {
    setState(() => _enabling = true);
    final error = await _controller.setInstalledEnabled(installed, value);
    if (!mounted) {
      return;
    }
    setState(() => _enabling = false);
    if (error != null) {
      showAppSnack(context, error, error: true);
    } else {
      showAppSnack(context, '插件已${value ? '启用' : '停用'}');
    }
  }

  Future<void> _reload(PluginInfo installed) async {
    final error = await _controller.reloadInstalled(installed);
    if (!mounted) {
      return;
    }
    showAppSnack(context, error ?? '重载已提交', error: error != null);
  }

  Future<void> _uninstall(MarketPlugin plugin, PluginInfo installed) async {
    final choice = await showMarketUninstallConfirm(
      context: context,
      plugin: installed,
    );
    if (choice == null || !mounted) {
      return;
    }
    setState(() => _uninstalling = true);
    final error = await _controller.uninstall(
      installed,
      deleteConfig: choice.deleteConfig,
      deleteData: choice.deleteData,
    );
    if (!mounted) {
      return;
    }
    setState(() => _uninstalling = false);
    if (error != null) {
      showAppSnack(context, error, error: true);
      return;
    }
    showAppSnack(context, '已卸载 ${plugin.displayName}');
    context.pop();
  }

  Future<void> _showReadme(PluginInfo installed) {
    return showInstantModalSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _TextSheet(
        title: '使用说明',
        subtitle: installed.name,
        loader: () => _controller.readmeFor(installed),
        emptyText: '该插件没有提供使用说明，可前往源代码仓库查看。',
      ),
    );
  }

  Future<void> _showChangelog(
      MarketPlugin plugin, PluginInfo? installed) async {
    if (installed == null) {
      await openMarketLink(context, plugin.changelogUrl, label: '更新日志');
      return;
    }
    if (!mounted) {
      return;
    }
    await showInstantModalSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _TextSheet(
        title: '更新日志',
        subtitle: installed.name,
        loader: () => _controller.changelogFor(installed),
        emptyText: plugin.changelogUrl == null
            ? '该插件没有提供更新日志。'
            : '服务端没有返回更新日志，可在浏览器查看。',
        fallbackUrl: plugin.changelogUrl,
      ),
    );
  }

  static String _shortRepo(String? repo) {
    if (repo == null || repo.isEmpty) {
      return '未提供';
    }
    var value = repo.trim();
    value = value.replaceFirst(RegExp(r'^https?://'), '');
    if (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  static String? _categoryLabel(MarketCatalog? catalog, String? id) {
    if (catalog == null || id == null) {
      return null;
    }
    for (final category in catalog.categories) {
      if (category.id == id) {
        return category.label;
      }
    }
    return MarketCategory.labels[id] ?? id;
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.plugin, this.installed, this.link});

  final MarketPlugin plugin;
  final PluginInfo? installed;
  final InstalledMarketLink? link;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final current = installed;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MarketLogo(plugin: plugin, size: 74, radius: 20),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                plugin.displayName,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.serif(
                  size: 23,
                  weight: FontWeight.w600,
                  color: colors.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${plugin.author} · v${plugin.version ?? '—'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: colors.muted),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (current != null)
                    AppPill(
                      label: current.failed
                          ? '加载失败'
                          : (current.enabled ? '已启用' : '已停用'),
                      color: current.failed
                          ? colors.danger
                          : (current.enabled ? colors.success : colors.muted),
                      background: current.failed
                          ? colors.dangerSoft
                          : (current.enabled
                              ? colors.successSoft
                              : colors.surfaceSoft),
                      compact: true,
                    ),
                  if (link?.updateAvailable == true)
                    AppPill(
                      label: '可更新',
                      color: colors.accentDeep,
                      background: colors.accentSoft,
                      compact: true,
                    ),
                  if (!plugin.isCompatible)
                    AppPill(
                      label: '不兼容',
                      color: colors.danger,
                      background: colors.dangerSoft,
                      compact: true,
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.plugin, this.installed});

  final MarketPlugin plugin;
  final PluginInfo? installed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: [
          _Stat(
            label: '安装量',
            value: formatMarketCount(plugin.downloads),
          ),
          _Divider(color: colors.line),
          _Stat(label: 'Star', value: formatMarketCount(plugin.stars)),
          _Divider(color: colors.line),
          _Stat(
            label: installed == null ? '分类' : '已安装',
            value: installed == null
                ? ((plugin.category == null
                        ? null
                        : MarketCategory.labels[plugin.category!]) ??
                    '其他')
                : 'v${installed!.version ?? '—'}',
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.mono(
              size: 14,
              weight: FontWeight.w600,
              color: colors.ink,
            ),
          ),
          const SizedBox(height: 3),
          Text(label, style: TextStyle(fontSize: 10, color: colors.muted)),
        ],
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 26, color: color);
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, this.accent = false});

  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: accent ? colors.accentSoft : colors.surfaceSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          color: accent ? colors.accentDeep : colors.muted,
        ),
      ),
    );
  }
}

class _InstalledManagement extends StatelessWidget {
  const _InstalledManagement({
    required this.plugin,
    required this.installed,
    required this.link,
    required this.enabling,
    required this.onToggle,
    required this.onReadme,
    required this.onReload,
    required this.onUninstall,
    required this.uninstalling,
  });

  final MarketPlugin plugin;
  final PluginInfo installed;
  final InstalledMarketLink? link;
  final bool enabling;
  final ValueChanged<bool> onToggle;
  final VoidCallback onReadme;
  final VoidCallback onReload;
  final VoidCallback? onUninstall;
  final bool uninstalling;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.line),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: Column(
          children: [
            SwitchListTile.adaptive(
              value: installed.enabled,
              onChanged: enabling ? null : onToggle,
              title: const Text('启用插件', style: TextStyle(fontSize: 13)),
              subtitle: Text(
                enabling
                    ? '正在同步…'
                    : (installed.enabled ? '命令与监听已生效' : '启用后命令与监听才会生效'),
                style: TextStyle(fontSize: 10.5, color: colors.muted),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            Divider(height: 1, color: colors.line),
            MarketInfoRow(
              icon: Icons.update_rounded,
              label: '版本状态',
              value: link?.updateAvailable == true
                  ? '可更新至 v${plugin.version}'
                  : (link?.localNewer == true ? '本地版本更高' : '已是最新'),
              valueColor: link?.updateAvailable == true
                  ? colors.accentDeep
                  : colors.ink2,
            ),
            if (installed.updateDisabledReason != null &&
                installed.updateDisabledReason!.isNotEmpty) ...[
              Divider(height: 1, color: colors.line),
              MarketInfoRow(
                icon: Icons.info_outline_rounded,
                label: '更新受限',
                value: installed.updateDisabledReason!,
              ),
            ],
            Divider(height: 1, color: colors.line),
            MarketInfoRow(
              icon: Icons.menu_book_outlined,
              label: '使用说明',
              value: '查看 README',
              onTap: onReadme,
            ),
            Divider(height: 1, color: colors.line),
            MarketInfoRow(
              icon: Icons.restart_alt_rounded,
              label: '重新加载',
              value: installed.failed ? '修复加载失败' : '重新载入插件',
              onTap: onReload,
            ),
            Divider(height: 1, color: colors.line),
            MarketInfoRow(
              icon: Icons.delete_outline_rounded,
              label: '卸载插件',
              value: uninstalling ? '正在卸载…' : '保留配置与数据',
              onTap: onUninstall,
              valueColor: colors.danger,
            ),
          ],
        ),
      ),
    );
  }
}

class _TextSheet extends StatefulWidget {
  const _TextSheet({
    required this.title,
    required this.subtitle,
    required this.loader,
    required this.emptyText,
    this.fallbackUrl,
  });

  final String title;
  final String subtitle;
  final Future<String?> Function() loader;
  final String emptyText;
  final String? fallbackUrl;

  @override
  State<_TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends State<_TextSheet> {
  late final Future<String?> _future = widget.loader();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return marketSheetContainer(
      context,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MarketSheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: AppTheme.serif(
                            size: 20,
                            weight: FontWeight.w600,
                            color: colors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: colors.subtle,
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: FutureBuilder<String?>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 46),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.hasError) {
                    return _Message(
                      text: snapshot.error.toString(),
                      color: colors.danger,
                    );
                  }
                  final content = snapshot.data;
                  if (content == null || content.trim().isEmpty) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _Message(text: widget.emptyText, color: colors.muted),
                        if (widget.fallbackUrl != null)
                          TextButton(
                            onPressed: () => openMarketLink(
                              context,
                              widget.fallbackUrl,
                              label: '更新日志',
                            ),
                            child: const Text('在浏览器查看'),
                          ),
                      ],
                    );
                  }
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                    child: MarkdownBody(
                      data: content,
                      selectable: true,
                      styleSheet: MarkdownStyleSheet(
                        p: TextStyle(
                          fontSize: 12.5,
                          height: 1.65,
                          color: colors.ink2,
                        ),
                        h1: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                          color: colors.ink,
                        ),
                        h2: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: colors.ink,
                        ),
                        h3: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.ink,
                        ),
                        code: AppTheme.mono(
                          size: 11.5,
                          color: colors.ink2,
                        ).copyWith(backgroundColor: colors.surfaceSoft),
                        codeblockDecoration: BoxDecoration(
                          color: colors.surfaceSoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        blockquoteDecoration: BoxDecoration(
                          color: colors.surfaceSoft,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        a: TextStyle(
                          color: colors.accent,
                          decoration: TextDecoration.underline,
                          decorationColor: colors.accent,
                        ),
                      ),
                      onTapLink: (text, href, title) =>
                          openMarketLink(context, href, label: '链接'),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12.5, height: 1.65, color: color),
      ),
    );
  }
}
