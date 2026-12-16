import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';
import 'package:oh_my_astrbot/features/market/application/market_controller.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';

import 'market_widgets.dart';

/// Opens the install/update sheet. It observes the controller session so it
/// can also be reopened after backgrounding with "后台安装".
Future<void> showMarketSessionSheet(BuildContext context) {
  ProviderScope.containerOf(context, listen: false)
      .read(marketControllerProvider.notifier)
      .setInstallSheetOpen(true);
  return showInstantModalSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const MarketSessionSheet(),
  );
}

class MarketSessionSheet extends ConsumerStatefulWidget {
  const MarketSessionSheet({super.key});

  @override
  ConsumerState<MarketSessionSheet> createState() => _MarketSessionSheetState();
}

class _MarketSessionSheetState extends ConsumerState<MarketSessionSheet> {
  Timer? _timer;
  late final MarketController _controller;

  @override
  void initState() {
    super.initState();
    _controller = ref.read(marketControllerProvider.notifier);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    Future.microtask(() => _controller.setInstallSheetOpen(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final state = ref.watch(marketControllerProvider);
    final session = state.session;
    return marketSheetContainer(
      context,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MarketSheetHandle(),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
                child: session == null
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: Center(
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.accent,
                          ),
                        ),
                      )
                    : session.isRunning
                        ? _BuildProgress(
                            session: session,
                            onBackground: () => Navigator.pop(context),
                          )
                        : _BuildResult(session: session),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BuildProgress extends StatelessWidget {
  const _BuildProgress({required this.session, required this.onBackground});

  final MarketSession session;
  final VoidCallback onBackground;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final seconds = DateTime.now().difference(session.startedAt).inSeconds;
    final elapsed =
        '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        Center(
          child: Container(
            width: 78,
            height: 78,
            decoration: BoxDecoration(
              color: colors.accentFaint,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: colors.accent.withValues(alpha: 0.18),
                  blurRadius: 26,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Icon(
              Icons.extension_rounded,
              size: 34,
              color: colors.accent,
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          session.progressTitle,
          textAlign: TextAlign.center,
          style: AppTheme.serif(
            size: 24,
            weight: FontWeight.w600,
            color: colors.ink,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          '${session.plugin.displayName} · v${session.plugin.version ?? '—'}',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: colors.muted),
        ),
        const SizedBox(height: 22),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            minHeight: 5,
            backgroundColor: colors.surfaceSoft,
            color: colors.accent,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '已用 $elapsed',
          textAlign: TextAlign.center,
          style: AppTheme.mono(size: 12, color: colors.muted),
        ),
        const SizedBox(height: 10),
        Text(
          _phaseCopy(seconds, session.kind),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            height: 1.6,
            color: colors.ink2,
          ),
        ),
        if (seconds >= 90) ...[
          const SizedBox(height: 10),
          Text(
            '可以关闭此页，稍后在插件列表查看结果。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: colors.warning),
          ),
        ],
        const SizedBox(height: 20),
        OutlinedButton(
          onPressed: onBackground,
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
          child: const Text('后台安装'),
        ),
        const SizedBox(height: 8),
        Text(
          '安装会在服务器继续，可随时回来查看进度。',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 10.5, color: colors.subtle),
        ),
      ],
    );
  }

  static String _phaseCopy(int seconds, MarketSessionKind kind) {
    final updating = kind == MarketSessionKind.update;
    if (seconds < 15) {
      return updating
          ? '服务器正在下载新版本并准备重新加载插件，通常需要 10–60 秒。'
          : '服务器正在下载并加载插件，通常需要 10–60 秒。';
    }
    if (seconds < 45) {
      return updating ? '仍在更新，服务器正在解压并重新加载插件。' : '仍在安装，服务器正在解压与加载。';
    }
    return updating ? '比平时更久，更新仍在继续。你可以先离开此页。' : '比平时更久，安装仍在继续。你可以先离开此页。';
  }
}

class _BuildResult extends ConsumerWidget {
  const _BuildResult({required this.session});

  final MarketSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final controller = ref.read(marketControllerProvider.notifier);
    final result = session.result;
    final updating = session.kind == MarketSessionKind.update;
    final success = session.phase == MarketSessionPhase.success;
    final unknown = session.phase == MarketSessionPhase.unknown;
    final partial = success && result?.failed == true;

    final Color tone = success && !partial
        ? colors.success
        : unknown
            ? colors.warning
            : colors.danger;
    final IconData icon = success && !partial
        ? Icons.check_rounded
        : unknown
            ? Icons.help_outline_rounded
            : Icons.close_rounded;
    final title = success
        ? (partial
            ? (updating ? '已更新，但加载失败' : '已安装，但加载失败')
            : session.message != null
                ? (updating ? '更新已提交' : '安装已提交')
                : (updating ? '更新成功' : '安装成功'))
        : unknown
            ? '尚未收到服务器结果'
            : (updating ? '更新失败' : '安装失败');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Center(
          child: Container(
            width: 66,
            height: 66,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tone.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 30, color: tone),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: AppTheme.serif(
            size: 23,
            weight: FontWeight.w600,
            color: colors.ink,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          success && result != null
              ? '${session.plugin.displayName} v${result.version ?? session.plugin.version ?? '—'}'
              : session.plugin.displayName,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: colors.muted),
        ),
        if (session.message != null && success) ...[
          const SizedBox(height: 12),
          Text(
            session.message!,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.55,
              color: colors.muted,
            ),
          ),
        ],
        if (!success && session.message != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: unknown ? colors.warningSoft : colors.dangerSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              session.message!,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.55,
                color: unknown ? colors.warning : colors.danger,
              ),
            ),
          ),
        ],
        if (unknown) ...[
          const SizedBox(height: 10),
          Text(
            '请求超时或网络中断，安装可能仍在服务器继续。请刷新插件列表确认结果，不要重复发起安装。',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.55,
              color: colors.muted,
            ),
          ),
        ],
        if (success &&
            result != null &&
            !partial &&
            session.message == null) ...[
          const SizedBox(height: 16),
          _ResultCard(session: session, result: result),
          if (session.kind == MarketSessionKind.install) ...[
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.line),
              ),
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                child: SwitchListTile.adaptive(
                  value: result.enabled,
                  onChanged: session.enabling
                      ? null
                      : (value) => controller.setSessionEnabled(value),
                  title: const Text(
                    '立即启用插件',
                    style: TextStyle(fontSize: 13),
                  ),
                  subtitle: Text(
                    session.enabling
                        ? '正在同步启用状态…'
                        : (result.enabled
                            ? '已启用，命令与监听已生效'
                            : '安装已完成，启用后命令与监听才会生效'),
                    style: TextStyle(fontSize: 10.5, color: colors.muted),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                ),
              ),
            ),
            if (session.enableError != null) ...[
              const SizedBox(height: 6),
              Text(
                session.enableError!,
                style: TextStyle(fontSize: 11, color: colors.danger),
              ),
            ],
          ],
        ],
        if (partial) ...[
          const SizedBox(height: 16),
          Text(
            '插件已写入实例，但本次加载失败。可尝试重载；如果仍失败，请查看插件详情或服务器日志。',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.55,
              color: colors.muted,
            ),
          ),
        ],
        const SizedBox(height: 22),
        if (success && !partial) ...[
          FilledButton(
            onPressed: () {
              controller.clearSession();
              Navigator.pop(context);
            },
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            child: const Text('完成'),
          ),
          if (result != null) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                final key = session.plugin.key;
                controller.clearSession();
                Navigator.pop(context);
                context.push(
                  '/market/detail?key=${Uri.encodeComponent(key)}',
                );
              },
              child: const Text('查看插件详情'),
            ),
          ],
          if (session.kind == MarketSessionKind.install && result != null) ...[
            const SizedBox(height: 2),
            TextButton(
              onPressed: () {
                controller.clearSession();
                Navigator.pop(context);
                context.go('/chat');
              },
              child: const Text('去对话试用 /help'),
            ),
          ],
        ] else if (success && partial) ...[
          FilledButton(
            onPressed: () => _reload(context, controller),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            child: const Text('重载插件'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () {
              final key = session.plugin.key;
              controller.clearSession();
              Navigator.pop(context);
              context.push('/market/detail?key=${Uri.encodeComponent(key)}');
            },
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
            child: const Text('查看插件详情'),
          ),
        ] else if (unknown) ...[
          FilledButton(
            onPressed: () => _refreshInstalled(context, controller),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            child: const Text('刷新插件列表'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () {
              controller.clearSession();
              Navigator.pop(context);
            },
            child: const Text('知道了'),
          ),
        ] else ...[
          FilledButton(
            onPressed: () => _retry(controller),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            child: const Text('重试'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => _copyError(context, session.message),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
            child: const Text('复制错误'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () {
              controller.clearSession();
              Navigator.pop(context);
            },
            child: const Text('返回市场'),
          ),
        ],
      ],
    );
  }

  Future<void> _reload(
    BuildContext context,
    MarketController controller,
  ) async {
    final result = session.result;
    if (result == null) {
      return;
    }
    final error = await controller.reloadInstalled(result);
    if (!context.mounted) {
      return;
    }
    showAppSnack(
      context,
      error ?? '重载已提交',
      error: error != null,
    );
  }

  Future<void> _refreshInstalled(
    BuildContext context,
    MarketController controller,
  ) async {
    controller.clearSession();
    Navigator.pop(context);
    await controller.load();
    if (context.mounted) {
      showAppSnack(context, '已刷新插件列表');
    }
  }

  void _retry(MarketController controller) {
    final previous = session.previous;
    controller.clearSession();
    controller.setInstallSheetOpen(true);
    if (session.kind == MarketSessionKind.update && previous != null) {
      unawaited(controller.startUpdate(session.plugin, previous));
    } else {
      unawaited(
        controller.startInstall(
          session.plugin,
          enable: session.enableOnSuccess,
        ),
      );
    }
  }

  Future<void> _copyError(BuildContext context, String? message) async {
    await Clipboard.setData(ClipboardData(text: message ?? '未知错误'));
    if (context.mounted) {
      showAppSnack(context, '错误信息已复制');
    }
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.session, required this.result});

  final MarketSession session;
  final PluginInfo result;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final plugin = session.plugin;
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        children: [
          MarketInfoRow(
            icon: Icons.circle,
            label: '状态',
            value: result.failed == true ? '加载失败' : '已加载',
            valueColor: result.failed == true ? colors.danger : colors.success,
          ),
          Divider(height: 1, color: colors.line),
          MarketInfoRow(
            icon: Icons.tag_rounded,
            label: '版本',
            value: 'v${result.version ?? plugin.version ?? '—'}',
          ),
          Divider(height: 1, color: colors.line),
          MarketInfoRow(
            icon: Icons.folder_outlined,
            label: '安装位置',
            value: plugin.installDirectory,
          ),
        ],
      ),
    );
  }
}
