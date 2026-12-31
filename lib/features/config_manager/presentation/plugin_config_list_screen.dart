import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';
import 'package:oh_my_astrbot/features/config_manager/presentation/config_nav.dart';
import 'package:oh_my_astrbot/features/ops_panel/application/ops_controller.dart';

class PluginConfigListScreen extends ConsumerStatefulWidget {
  const PluginConfigListScreen({super.key, this.from});

  final String? from;

  @override
  ConsumerState<PluginConfigListScreen> createState() =>
      _PluginConfigListScreenState();
}

class _PluginConfigListScreenState
    extends ConsumerState<PluginConfigListScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(opsControllerProvider.notifier).ensurePluginsLoaded();
    });
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(configReturnPath(widget.from));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final ops = ref.watch(opsControllerProvider);
    final plugins = ops.snapshot.plugins;
    return Scaffold(
      backgroundColor: colors.bg,
      appBar: AppBar(
        leading: IconButton(
          onPressed: _back,
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
        ),
        title: const Text('插件配置'),
      ),
      body: ops.loading && plugins.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : plugins.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        ops.error ?? '当前实例没有已安装插件。',
                        style: TextStyle(color: colors.muted),
                        textAlign: TextAlign.center,
                      ),
                      if (ops.error != null)
                        TextButton(
                          onPressed: () =>
                              ref.read(opsControllerProvider.notifier).load(),
                          child: const Text('重试'),
                        ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
                  itemCount: plugins.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final plugin = plugins[index];
                    return _PluginRow(
                      plugin: plugin,
                      onTap: () => context.push(
                        '/plugin-config?plugin=${Uri.encodeComponent(plugin.apiHandle)}&from=${configFromQuery(widget.from)}',
                      ),
                    );
                  },
                ),
    );
  }
}

class _PluginRow extends StatelessWidget {
  const _PluginRow({required this.plugin, required this.onTap});

  final PluginInfo plugin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.line),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plugin.name,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.ink,
                      ),
                    ),
                    Text(
                      plugin.apiHandle,
                      style: TextStyle(fontSize: 11, color: colors.muted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.subtle),
            ],
          ),
        ),
      ),
    );
  }
}
