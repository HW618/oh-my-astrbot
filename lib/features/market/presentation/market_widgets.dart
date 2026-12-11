import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';
import 'package:oh_my_astrbot/core/models/plugin_market_models.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';
import 'package:url_launcher/url_launcher.dart';

/// Chinese-friendly compact counts used by market cards and detail stats.
String formatMarketCount(int value) {
  if (value < 0) {
    return '0';
  }
  if (value >= 100000000) {
    final value100m = value / 100000000;
    return '${value100m.toStringAsFixed(value100m >= 10 ? 0 : 1)}亿';
  }
  if (value >= 10000) {
    final value10k = value / 10000;
    return '${value10k.toStringAsFixed(value10k >= 100 ? 0 : 1)}万';
  }
  return '$value';
}

String formatMarketRelative(DateTime? value) {
  if (value == null) {
    return '未知';
  }
  final local = value.toLocal();
  final now = DateTime.now();
  final difference = now.difference(local);
  if (difference.inMinutes < 1) {
    return '刚刚';
  }
  if (difference.inHours < 1) {
    return '${difference.inMinutes} 分钟前';
  }
  if (difference.inDays < 1) {
    return '${difference.inHours} 小时前';
  }
  if (difference.inDays < 30) {
    return '${difference.inDays} 天前';
  }
  return '${local.month} 月 ${local.day} 日';
}

/// Market logo with a deterministic monogram fallback for the 55% of entries
/// that ship without an image.
class MarketLogo extends StatelessWidget {
  const MarketLogo({
    super.key,
    required this.plugin,
    this.size = 44,
    this.radius,
  });

  final MarketPlugin plugin;
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final corner = radius ?? size * 0.28;
    final fallback = _Monogram(plugin: plugin, size: size, radius: corner);
    final url = plugin.logoUrl;
    if (url == null) {
      return fallback;
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(corner),
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 3).round(),
        errorBuilder: (_, __, ___) => fallback,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) {
            return child;
          }
          return Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: colors.surfaceSoft,
              borderRadius: BorderRadius.circular(corner),
            ),
          );
        },
      ),
    );
  }
}

class _Monogram extends StatelessWidget {
  const _Monogram({
    required this.plugin,
    required this.size,
    required this.radius,
  });

  final MarketPlugin plugin;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final palette = <Color>[
      colors.accent,
      colors.success,
      colors.warning,
      colors.ink2,
    ];
    final color = palette[plugin.key.hashCode.abs() % palette.length];
    final title = plugin.displayName.trim();
    final initial = title.isEmpty ? '?' : title.substring(0, 1).toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withValues(alpha: 0.96),
            color.withValues(alpha: 0.72),
          ],
        ),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Text(
        initial,
        style: TextStyle(
          fontSize: size * 0.42,
          fontWeight: FontWeight.w600,
          color: colors.onAccent,
          fontFamilyFallback: AppTheme.serifFallback,
        ),
      ),
    );
  }
}

class MarketSheetHandle extends StatelessWidget {
  const MarketSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Center(
      child: Container(
        width: 38,
        height: 4,
        margin: const EdgeInsets.only(top: 10, bottom: 12),
        decoration: BoxDecoration(
          color: colors.lineStrong,
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    );
  }
}

Widget marketSheetContainer(BuildContext context, {required Widget child}) {
  final colors = AppColors.of(context);
  return Container(
    decoration: BoxDecoration(
      color: colors.bg,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
    ),
    child: SafeArea(
      top: false,
      child: child,
    ),
  );
}

class MarketInfoRow extends StatelessWidget {
  const MarketInfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
    this.trailing,
    this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 17, color: colors.subtle),
          const SizedBox(width: 10),
          Text(
            label,
            style: TextStyle(fontSize: 12.5, color: colors.muted),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: valueColor ?? colors.ink2,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 6),
            trailing!,
          ] else if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 17, color: colors.subtle),
          ],
        ],
      ),
    );
    if (onTap == null) {
      return content;
    }
    return InkWell(onTap: onTap, child: content);
  }
}

Future<void> openMarketLink(
  BuildContext context,
  String? url, {
  String label = '链接',
}) async {
  final uri = url == null ? null : Uri.tryParse(url);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    showAppSnack(context, '暂时没有可打开的$label', error: true);
    return;
  }
  final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!launched && context.mounted) {
    showAppSnack(context, '无法打开$label', error: true);
  }
}

Future<void> copyPluginKey(BuildContext context, MarketPlugin plugin) async {
  await Clipboard.setData(ClipboardData(text: plugin.key));
  if (context.mounted) {
    showAppSnack(context, '已复制 ${plugin.key}');
  }
}

/// Install (or update) confirmation sheet.
///
/// Returns `true` only when the user explicitly confirms.
Future<bool?> showMarketInstallConfirm({
  required BuildContext context,
  required MarketPlugin plugin,
  InstalledMarketLink? link,
}) {
  return showInstantModalSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => _InstallConfirmSheet(plugin: plugin, link: link),
  );
}

class _InstallConfirmSheet extends StatelessWidget {
  const _InstallConfirmSheet({required this.plugin, this.link});

  final MarketPlugin plugin;
  final InstalledMarketLink? link;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final installed = link?.installed;
    final updating = link?.updateAvailable == true && installed != null;
    final compatible = plugin.isCompatible;
    return marketSheetContainer(
      context,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MarketSheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          updating ? '更新插件' : '安装插件',
                          style: AppTheme.serif(
                            size: 21,
                            weight: FontWeight.w600,
                            color: colors.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          updating
                              ? '${installed.version ?? '当前版本'} → ${plugin.version ?? '最新版本'}'
                              : '确认来源与兼容性后再安装',
                          style: TextStyle(fontSize: 11.5, color: colors.muted),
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
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        MarketLogo(plugin: plugin, size: 46),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                plugin.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: colors.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${plugin.author} · v${plugin.version ?? '—'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: colors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    MarketCompatibilityNote(plugin: plugin),
                    const SizedBox(height: 12),
                    Container(
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: colors.line),
                      ),
                      child: Column(
                        children: [
                          MarketInfoRow(
                            icon: Icons.folder_outlined,
                            label: '安装位置',
                            value: plugin.installDirectory,
                          ),
                          Divider(height: 1, color: colors.line),
                          const MarketInfoRow(
                            icon: Icons.public_rounded,
                            label: '安装来源',
                            value: '官方插件市场',
                          ),
                          if (installed != null) ...[
                            Divider(height: 1, color: colors.line),
                            MarketInfoRow(
                              icon: Icons.history_rounded,
                              label: '当前版本',
                              value: installed.version ?? '未知',
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.warningSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.shield_outlined,
                            size: 16,
                            color: colors.warning,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              updating
                                  ? '更新会重新加载插件，进行中的对话不受影响。'
                                  : '插件会以服务器权限运行第三方代码。请确认作者与仓库可信，再继续安装。',
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.55,
                                color: colors.ink2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => openMarketLink(
                          context,
                          plugin.repo,
                          label: '源代码仓库',
                        ),
                        icon: const Icon(Icons.open_in_new_rounded, size: 14),
                        label: const Text('先在浏览器查看仓库'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          textStyle: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, false),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                      ),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: compatible
                          ? () => Navigator.pop(context, true)
                          : null,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 46),
                      ),
                      child: Text(updating ? '确认更新' : '确认安装'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MarketCompatibilityNote extends StatelessWidget {
  const MarketCompatibilityNote({super.key, required this.plugin});

  final MarketPlugin plugin;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final compatible = plugin.isCompatible;
    final version = plugin.astrbotVersion;
    final text = compatible
        ? (version == null || version.isEmpty
            ? '兼容当前实例'
            : '兼容当前实例 · 需要 AstrBot ≥ $version')
        : (plugin.supportMessage ??
            (version == null || version.isEmpty
                ? '与当前实例不兼容'
                : '需要 AstrBot ≥ $version'));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: compatible ? colors.successSoft : colors.dangerSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            compatible
                ? Icons.check_circle_outline_rounded
                : Icons.error_outline_rounded,
            size: 17,
            color: compatible ? colors.success : colors.danger,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: compatible ? colors.success : colors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class UninstallChoice {
  const UninstallChoice({
    required this.deleteConfig,
    required this.deleteData,
  });

  final bool deleteConfig;
  final bool deleteData;
}

/// Uninstall confirmation. The two switches mean "keep", so both default to on.
Future<UninstallChoice?> showMarketUninstallConfirm({
  required BuildContext context,
  required PluginInfo plugin,
}) {
  return showInstantModalSheet<UninstallChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => _UninstallSheet(
      plugin: plugin,
    ),
  );
}

class _UninstallSheet extends StatefulWidget {
  const _UninstallSheet({required this.plugin});

  final PluginInfo plugin;

  @override
  State<_UninstallSheet> createState() => _UninstallSheetState();
}

class _UninstallSheetState extends State<_UninstallSheet> {
  bool _keepConfig = true;
  bool _keepData = true;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final directory = widget.plugin.rootDirName ?? widget.plugin.apiHandle;
    return marketSheetContainer(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MarketSheetHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '卸载插件',
                    style: AppTheme.serif(
                      size: 21,
                      weight: FontWeight.w600,
                      color: colors.ink,
                    ),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.plugin.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '将删除 plugins/$directory，插件的命令与监听会立即停止。此操作不可撤销。',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.55,
                    color: colors.muted,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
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
                          value: _keepConfig,
                          onChanged: (value) =>
                              setState(() => _keepConfig = value),
                          title: const Text(
                            '保留配置',
                            style: TextStyle(fontSize: 13),
                          ),
                          subtitle: Text(
                            '重装后无需重新填写配置',
                            style:
                                TextStyle(fontSize: 10.5, color: colors.muted),
                          ),
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        Divider(height: 1, color: colors.line),
                        SwitchListTile.adaptive(
                          value: _keepData,
                          onChanged: (value) =>
                              setState(() => _keepData = value),
                          title: const Text(
                            '保留数据',
                            style: TextStyle(fontSize: 13),
                          ),
                          subtitle: Text(
                            '缓存、数据库与用户数据不会被删除',
                            style:
                                TextStyle(fontSize: 10.5, color: colors.muted),
                          ),
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 14),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 46),
                    ),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(
                      context,
                      UninstallChoice(
                        deleteConfig: !_keepConfig,
                        deleteData: !_keepData,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.danger,
                      foregroundColor: colors.onAccent,
                      minimumSize: const Size(0, 46),
                    ),
                    child: const Text('卸载插件'),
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
