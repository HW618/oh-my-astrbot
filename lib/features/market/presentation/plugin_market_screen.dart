import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/plugin_market_models.dart';
import 'package:oh_my_astrbot/features/market/application/market_controller.dart';
import 'package:oh_my_astrbot/features/market/presentation/market_session_sheet.dart';
import 'package:oh_my_astrbot/features/market/presentation/market_widgets.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';

class PluginMarketScreen extends ConsumerStatefulWidget {
  const PluginMarketScreen({super.key});

  @override
  ConsumerState<PluginMarketScreen> createState() => _PluginMarketScreenState();
}

class _PluginMarketScreenState extends ConsumerState<PluginMarketScreen> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(marketControllerProvider.notifier).load();
    });
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) {
      return;
    }
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 420) {
      ref.read(marketControllerProvider.notifier).loadMore();
    }
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        ref.read(marketControllerProvider.notifier).setQuery(value);
      }
    });
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchController.clear();
    ref.read(marketControllerProvider.notifier).clearFilters();
  }

  void _openDetail(MarketPlugin plugin) {
    context.push('/market/detail?key=${Uri.encodeComponent(plugin.key)}');
  }

  Future<void> _startInstall(
    MarketPlugin plugin,
    InstalledMarketLink? link,
  ) async {
    final confirmed = await showMarketInstallConfirm(
      context: context,
      plugin: plugin,
      link: link,
    );
    if (confirmed != true || !mounted) {
      return;
    }
    final controller = ref.read(marketControllerProvider.notifier);
    if (link != null && link.updateAvailable) {
      unawaited(controller.startUpdate(plugin, link.installed));
    } else {
      unawaited(controller.startInstall(plugin));
    }
    await showMarketSessionSheet(context);
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/chat');
    }
  }

  void _openInstalledManagement() {
    final inOps = GoRouter.of(context)
        .routerDelegate
        .currentConfiguration
        .matches
        .any((match) => match.matchedLocation == '/ops');
    if (inOps) {
      context.pop();
    } else {
      context.push('/ops?tab=plugin');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final state = ref.watch(marketControllerProvider);

    ref.listen(marketControllerProvider, (previous, next) {
      final session = next.session;
      if (session == null || !session.isTerminal) {
        return;
      }
      if (next.installSheetOpen) {
        return;
      }
      if (previous?.session?.isTerminal == true) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          showMarketSessionSheet(context);
        }
      });
    });

    return Scaffold(
      backgroundColor: colors.bg,
      appBar: AppBar(
        leading: IconButton(
          onPressed: _back,
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
        ),
        title: Column(
          children: [
            const Text('插件市场'),
            Text(
              _subtitle(state),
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
            onPressed: state.refreshing
                ? null
                : () => ref.read(marketControllerProvider.notifier).refresh(),
            icon: state.refreshing
                ? SizedBox(
                    width: 17,
                    height: 17,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.muted,
                    ),
                  )
                : Icon(Icons.refresh_rounded, size: 20, color: colors.ink2),
          ),
          const SizedBox(width: 6),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: colors.line),
        ),
      ),
      body: Column(
        children: [
          if (state.session?.isRunning == true && !state.installSheetOpen)
            _SessionStrip(
              session: state.session!,
              onTap: () => showMarketSessionSheet(context),
            ),
          if (state.unsupported && state.catalog != null)
            _NoticeBar(
              icon: Icons.info_outline_rounded,
              text: '当前 AstrBot 版本不支持市场刷新，正在显示缓存数据。',
              color: colors.warning,
            )
          else if (state.fromCache && state.catalog != null)
            _NoticeBar(
              icon: Icons.cloud_off_rounded,
              text: state.error != null
                  ? '刷新失败，显示 ${formatMarketRelative(state.fetchedAt)}的缓存'
                  : state.cacheIsOld
                      ? '显示 ${formatMarketRelative(state.fetchedAt)}的缓存，可能已过期'
                      : '显示 ${formatMarketRelative(state.fetchedAt)}的缓存',
              color: colors.warning,
              actionLabel: '刷新',
              onAction: () =>
                  ref.read(marketControllerProvider.notifier).refresh(),
            )
          else if (state.error != null && state.catalog != null)
            _NoticeBar(
              icon: Icons.sync_problem_rounded,
              text: '刷新失败：${state.error}',
              color: colors.warning,
              actionLabel: '重试',
              onAction: () =>
                  ref.read(marketControllerProvider.notifier).refresh(),
            ),
          _Header(
            state: state,
            searchController: _searchController,
            onQueryChanged: _onQueryChanged,
            onClearSearch: _clearSearch,
            onCategory: (value) =>
                ref.read(marketControllerProvider.notifier).setCategory(value),
            onSort: (value) =>
                ref.read(marketControllerProvider.notifier).setSort(value),
            onOpenInstalled: _openInstalledManagement,
          ),
          Expanded(child: _buildBody(state, colors)),
          if (state.installedCount > 0)
            _SummaryBar(state: state, onManage: _openInstalledManagement),
        ],
      ),
    );
  }

  String _subtitle(MarketState state) {
    if (state.unsupported) {
      return '当前版本不支持插件市场';
    }
    final catalog = state.catalog;
    if (catalog == null) {
      return state.loading ? '正在获取插件市场…' : '插件市场';
    }
    final source = state.fromCache
        ? '缓存于 ${formatMarketRelative(state.fetchedAt)}'
        : '更新于 ${formatMarketRelative(state.fetchedAt)}';
    return '${catalog.length} 个插件 · $source';
  }

  Widget _buildBody(MarketState state, AppColors colors) {
    if (state.loading && state.catalog == null) {
      return const _SkeletonList();
    }
    if (state.unsupported && state.catalog == null) {
      return _MarketEmpty(
        icon: Icons.system_update_alt_rounded,
        title: '当前 AstrBot 版本不支持插件市场',
        message: '升级 AstrBot 后即可在这里浏览与安装插件。\n升级前仍可在 WebUI 管理已安装插件。',
        actionLabel: '重新检查',
        onAction: () => ref
            .read(marketControllerProvider.notifier)
            .load(forceRefresh: true),
      );
    }
    if (state.catalog == null) {
      return _MarketEmpty(
        icon: Icons.cloud_off_rounded,
        title: '无法获取插件市场',
        message: state.error ?? '检查实例网络后重试。',
        actionLabel: '重试',
        onAction: () => ref
            .read(marketControllerProvider.notifier)
            .load(forceRefresh: true),
      );
    }
    if (state.catalog!.isEmpty) {
      return _MarketEmpty(
        icon: Icons.inventory_2_outlined,
        title: '市场暂时没有可展示的插件',
        message: '稍后再试，或刷新插件市场。',
        actionLabel: '刷新',
        onAction: () => ref.read(marketControllerProvider.notifier).refresh(),
      );
    }
    if (state.filtered.isEmpty) {
      return _MarketEmpty(
        icon: Icons.search_off_rounded,
        title: state.query.trim().isEmpty
            ? '这个分类下暂时没有插件'
            : '没有找到「${state.query.trim()}」',
        message: '试试作者名、插件名或更短的关键词。',
        actionLabel: '清除筛选',
        onAction: _clearSearch,
      );
    }

    final visible = state.visible;
    return RefreshIndicator(
      color: colors.accent,
      backgroundColor: colors.surface,
      onRefresh: () => ref.read(marketControllerProvider.notifier).refresh(),
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
        itemCount: visible.length + (state.hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= visible.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.subtle,
                ),
              ),
            );
          }
          final plugin = visible[index];
          final link = state.linkByKey(plugin.key);
          return Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: _MarketCard(
              plugin: plugin,
              link: link,
              highlighted: state.highlightKey == plugin.key,
              canAct: state.session == null && !state.writeBusy,
              onTap: () => _openDetail(plugin),
              onInstall: () => _startInstall(plugin, link),
            ),
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.state,
    required this.searchController,
    required this.onQueryChanged,
    required this.onClearSearch,
    required this.onCategory,
    required this.onSort,
    required this.onOpenInstalled,
  });

  final MarketState state;
  final TextEditingController searchController;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClearSearch;
  final ValueChanged<String?> onCategory;
  final ValueChanged<MarketSort> onSort;
  final VoidCallback onOpenInstalled;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final categories = state.catalog?.categories ?? const <MarketCategory>[];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            controller: searchController,
            onChanged: onQueryChanged,
            textInputAction: TextInputAction.search,
            style: TextStyle(fontSize: 13.5, color: colors.ink),
            decoration: InputDecoration(
              hintText: '搜索插件、作者或标签',
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 19,
                color: colors.subtle,
              ),
              suffixIcon: ValueListenableBuilder<TextEditingValue>(
                valueListenable: searchController,
                builder: (context, value, _) => value.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        onPressed: onClearSearch,
                        icon: Icon(
                          Icons.close_rounded,
                          size: 17,
                          color: colors.subtle,
                        ),
                      ),
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
          ),
        ),
        if (categories.isNotEmpty)
          SizedBox(
            height: 42,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              itemCount: categories.length + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return _CategoryChip(
                    label: '全部',
                    selected: state.category == null,
                    onTap: () => onCategory(null),
                  );
                }
                final category = categories[index - 1];
                return _CategoryChip(
                  label: category.label,
                  selected: state.category == category.id,
                  onTap: () => onCategory(category.id),
                );
              },
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 6),
          child: Row(
            children: [
              PopupMenuButton<MarketSort>(
                initialValue: state.sort,
                onSelected: onSort,
                itemBuilder: (context) => [
                  for (final sort in MarketSort.values)
                    PopupMenuItem(
                      value: sort,
                      child: Text('${sort.label}排序'),
                    ),
                ],
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: colors.surfaceSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.local_fire_department_outlined,
                        size: 14,
                        color: colors.accent,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        state.sort.label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: colors.ink2,
                        ),
                      ),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: colors.subtle,
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              if (state.installedCount > 0)
                TextButton(
                  onPressed: onOpenInstalled,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 30),
                    textStyle: const TextStyle(fontSize: 11.5),
                  ),
                  child: Text('已安装 ${state.installedCount} · 去管理'),
                ),
            ],
          ),
        ),
        Divider(height: 1, color: colors.line),
      ],
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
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
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? colors.ink : colors.surfaceSoft,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? colors.onAccent : colors.ink2,
          ),
        ),
      ),
    );
  }
}

class _MarketCard extends StatelessWidget {
  const _MarketCard({
    required this.plugin,
    required this.link,
    required this.highlighted,
    required this.canAct,
    required this.onTap,
    required this.onInstall,
  });

  final MarketPlugin plugin;
  final InstalledMarketLink? link;
  final bool highlighted;
  final bool canAct;
  final VoidCallback onTap;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final installed = link?.installed;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: highlighted
                  ? colors.accent.withValues(alpha: 0.55)
                  : colors.line,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MarketLogo(plugin: plugin, size: 46),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            plugin.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: colors.ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        if (!plugin.isCompatible)
                          AppPill(
                            label: '不兼容',
                            color: colors.danger,
                            background: colors.dangerSoft,
                            compact: true,
                          )
                        else if (link?.updateAvailable == true)
                          AppPill(
                            label: '可更新',
                            color: colors.accentDeep,
                            background: colors.accentSoft,
                            compact: true,
                          )
                        else if (installed != null)
                          AppPill(
                            label: '已安装',
                            color: colors.success,
                            background: colors.successSoft,
                            compact: true,
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      plugin.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: colors.muted),
                    ),
                    if (plugin.description != null &&
                        plugin.description!.trim().isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        plugin.description!.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.45,
                          color: colors.ink2,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _Metric(
                          icon: Icons.download_rounded,
                          text: formatMarketCount(plugin.downloads),
                        ),
                        const SizedBox(width: 10),
                        _Metric(
                          icon: Icons.star_outline_rounded,
                          text: formatMarketCount(plugin.stars),
                        ),
                        if (installed?.version != null) ...[
                          const SizedBox(width: 10),
                          _Metric(
                            icon: Icons.check_circle_outline_rounded,
                            text: '已装 v${installed!.version}',
                          ),
                        ],
                        const Spacer(),
                        _CardAction(
                          plugin: plugin,
                          link: link,
                          canAct: canAct,
                          onInstall: onInstall,
                        ),
                      ],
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

class _CardAction extends StatelessWidget {
  const _CardAction({
    required this.plugin,
    required this.link,
    required this.canAct,
    required this.onInstall,
  });

  final MarketPlugin plugin;
  final InstalledMarketLink? link;
  final bool canAct;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (!plugin.isCompatible) {
      return Text(
        '不兼容',
        style: TextStyle(fontSize: 11, color: colors.danger),
      );
    }
    if (link?.updateAvailable != true && link != null) {
      return Text(
        '已安装',
        style: TextStyle(fontSize: 11, color: colors.subtle),
      );
    }
    final label = link?.updateAvailable == true ? '更新' : '安装';
    return SizedBox(
      height: 30,
      child: FilledButton(
        onPressed: canAct ? onInstall : null,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 30),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: const TextStyle(fontSize: 11.5),
        ),
        child: Text(label),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: colors.subtle),
        const SizedBox(width: 3),
        Text(
          text,
          style: TextStyle(fontSize: 10, color: colors.muted),
        ),
      ],
    );
  }
}

class _SessionStrip extends StatefulWidget {
  const _SessionStrip({required this.session, required this.onTap});

  final MarketSession session;
  final VoidCallback onTap;

  @override
  State<_SessionStrip> createState() => _SessionStripState();
}

class _SessionStripState extends State<_SessionStrip> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final session = widget.session;
    final seconds = DateTime.now().difference(session.startedAt).inSeconds;
    final elapsed =
        '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
        width: double.infinity,
        color: colors.accentFaint,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        child: Row(
          children: [
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.accent,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                '${session.progressTitle} ${session.plugin.displayName} · $elapsed',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: colors.accentDeep),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 17,
              color: colors.accentDeep,
            ),
          ],
        ),
      ),
    );
  }
}

class _NoticeBar extends StatelessWidget {
  const _NoticeBar({
    required this.icon,
    required this.text,
    required this.color,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final Color color;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      width: double.infinity,
      color: color.withValues(alpha: 0.1),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      child: Row(
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, color: colors.ink2),
            ),
          ),
          if (actionLabel != null)
            GestureDetector(
              onTap: onAction,
              child: Text(
                actionLabel!,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SummaryBar extends StatelessWidget {
  const _SummaryBar({required this.state, required this.onManage});

  final MarketState state;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(
        color: colors.bg,
        border: Border(top: BorderSide(color: colors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Icon(Icons.extension_outlined, size: 15, color: colors.muted),
            const SizedBox(width: 6),
            Text(
              '已安装 ${state.installedCount}',
              style: TextStyle(fontSize: 11.5, color: colors.ink2),
            ),
            if (state.updateCount > 0) ...[
              const SizedBox(width: 8),
              Text(
                '· ${state.updateCount} 个可更新',
                style: TextStyle(fontSize: 11.5, color: colors.accentDeep),
              ),
            ],
            const Spacer(),
            TextButton(
              onPressed: onManage,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 30),
                textStyle: const TextStyle(fontSize: 11.5),
              ),
              child: const Text('去管理'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SkeletonList extends StatelessWidget {
  const _SkeletonList();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      itemCount: 6,
      itemBuilder: (context, index) => Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.line),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: colors.surfaceSoft,
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 130,
                      height: 11,
                      decoration: BoxDecoration(
                        color: colors.surfaceSoft,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: 80,
                      height: 9,
                      decoration: BoxDecoration(
                        color: colors.surfaceSoft,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 9,
                      decoration: BoxDecoration(
                        color: colors.surfaceSoft,
                        borderRadius: BorderRadius.circular(4),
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

class _MarketEmpty extends StatelessWidget {
  const _MarketEmpty({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(32, 70, 32, 32),
      children: [
        Icon(icon, size: 42, color: colors.subtle),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: AppTheme.serif(
            size: 20,
            weight: FontWeight.w600,
            color: colors.ink,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, height: 1.6, color: colors.muted),
        ),
        const SizedBox(height: 20),
        Center(
          child: OutlinedButton(
            onPressed: onAction,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(120, 42),
            ),
            child: Text(actionLabel),
          ),
        ),
      ],
    );
  }
}
