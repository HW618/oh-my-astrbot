import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/persona_manager/application/persona_catalog.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';

class PersonaDetailScreen extends ConsumerStatefulWidget {
  const PersonaDetailScreen({super.key, required this.personaId});

  final String personaId;

  @override
  ConsumerState<PersonaDetailScreen> createState() =>
      _PersonaDetailScreenState();
}

class _PersonaDetailScreenState extends ConsumerState<PersonaDetailScreen> {
  bool _applying = false;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final catalog = ref.read(personaCatalogProvider);
      if (!catalog.hasPersonas && !catalog.loading) {
        ref.read(personaCatalogProvider.notifier).load();
      }
    });
  }

  PersonaInfo? _find(PersonaCatalogState catalog) {
    final id = widget.personaId;
    for (final persona in catalog.personas) {
      if (persona.id == id) {
        return persona;
      }
    }
    return null;
  }

  Future<void> _apply(PersonaInfo persona) async {
    if (_applying) {
      return;
    }
    setState(() => _applying = true);
    final current = ref.read(chatControllerProvider).selection;
    final selection = ChatSelection(
      configId: current.configId,
      configName: current.configName,
      personaId: persona.id,
      personaName: persona.name,
      providerId: current.providerId,
      providerName: current.providerName,
      modelId: current.modelId,
      modelName: current.modelName,
    );
    final result =
        await ref.read(chatControllerProvider.notifier).applySelection(
              selection,
            );
    if (!mounted) {
      return;
    }
    setState(() => _applying = false);
    if (result.isFailure) {
      showAppSnack(context, result.message ?? '配置应用失败', error: true);
      return;
    }
    if (result.isPending) {
      showAppSnack(context, result.message ?? '人格已本地选中');
      return;
    }
    showAppSnack(context, '配置已应用');
  }

  Future<void> _delete(PersonaInfo persona) async {
    if (_deleting) {
      return;
    }
    final confirmed = await showInstantDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除人格'),
        content: Text('确定删除人格「${persona.id}」吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete-persona'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.of(dialogContext).danger,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _deleting = true);
    try {
      await ref.read(personaCatalogProvider.notifier).deletePersona(persona.id);
      if (!mounted) {
        return;
      }
      showAppSnack(context, '人格已删除');
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/personas');
      }
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _deleting = false);
      showAppSnack(context, error.message, error: true);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _deleting = false);
      showAppSnack(context, error.toString(), error: true);
    }
  }

  void _openEditor(PersonaInfo persona) {
    context.push('/personas/editor?id=${Uri.encodeComponent(persona.id)}');
  }

  String _sourceLabel(String? source) {
    switch (source) {
      case 'plugin':
        return '插件';
      case 'mcp':
        return 'MCP';
      case 'local':
        return '本地技能';
      case 'astrbot':
        return '内置';
      default:
        return source ?? '';
    }
  }

  String _capabilityTrailing(
    List<PersonaSelectionEntry>? entries,
    List<String> labels,
  ) {
    if (entries == null) {
      return '全部';
    }
    if (entries.isEmpty) {
      return '不使用';
    }
    return '${labels.length} 项';
  }

  List<String> _capabilityLabels(
    List<PersonaSelectionEntry>? entries,
  ) {
    if (entries == null) {
      return const ['全部可用'];
    }
    if (entries.isEmpty) {
      return const [];
    }
    final labels = <String>[];
    for (final entry in entries) {
      if (entry.isLegacy) {
        final name = entry.legacyName?.trim() ?? '';
        if (name.isNotEmpty) {
          labels.add(name);
        }
        continue;
      }
      final prefix = entry.sourceId?.trim().isNotEmpty == true
          ? entry.sourceId!.trim()
          : _sourceLabel(entry.source);
      if (entry.items == null) {
        labels.add('$prefix · 全部');
      } else if (entry.items!.isEmpty) {
        labels.add('$prefix · 不使用');
      } else {
        for (final name in entry.items!) {
          labels.add('$prefix · $name');
        }
      }
    }
    return labels.isEmpty ? const ['不使用'] : labels;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final catalog = ref.watch(personaCatalogProvider);
    final persona = _find(catalog);

    if (persona == null) {
      return Scaffold(
        backgroundColor: colors.bg,
        appBar: _appBar(context, null, canWrite: false),
        body: Center(
          child: catalog.loading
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
                        Icons.psychology_outlined,
                        size: 40,
                        color: colors.subtle,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '找不到该人格',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        catalog.error ?? '列表可能已更新，返回后重新选择。',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: colors.muted),
                      ),
                      const SizedBox(height: 18),
                      OutlinedButton(
                        onPressed: () => context.pop(),
                        child: const Text('返回列表'),
                      ),
                    ],
                  ),
                ),
        ),
      );
    }

    final prompt = persona.systemPrompt?.trim() ?? '';
    final customError = persona.customErrorMessage?.trim() ?? '';
    final toolLabels = _capabilityLabels(persona.tools);
    final skillLabels = _capabilityLabels(persona.skills);

    return Scaffold(
      backgroundColor: colors.bg,
      appBar: _appBar(context, persona, canWrite: catalog.canWrite),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          if (catalog.isReadOnly) ...[
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: colors.warningSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 16,
                    color: colors.warning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '当前实例只读：未开放创建、编辑或删除人格的接口。',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.warning,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          Text(
            persona.name,
            style: AppTheme.serif(
              size: 26,
              color: colors.ink,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            persona.id,
            style: AppTheme.mono(
              size: 11,
              color: colors.subtle,
            ),
          ),
          if (persona.description?.trim().isNotEmpty == true) ...[
            const SizedBox(height: 12),
            Text(
              persona.description!.trim(),
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: colors.muted,
              ),
            ),
          ],
          const SizedBox(height: 22),
          const SectionLabel(label: '系统提示词'),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.line),
            ),
            child: SelectableText(
              prompt.isEmpty ? '（空）' : prompt,
              style: TextStyle(
                fontSize: 13,
                height: 1.55,
                color: prompt.isEmpty ? colors.subtle : colors.ink,
              ),
            ),
          ),
          if (customError.isNotEmpty) ...[
            const SizedBox(height: 18),
            const SectionLabel(label: '自定义报错消息'),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.line),
              ),
              child: SelectableText(
                customError,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.55,
                  color: colors.ink,
                ),
              ),
            ),
          ],
          if (persona.beginDialogs.isNotEmpty) ...[
            const SizedBox(height: 18),
            SectionLabel(
              label: '开场对话',
              trailing: Text(
                '${persona.beginDialogs.length} 条',
                style: TextStyle(fontSize: 10.5, color: colors.accent),
              ),
            ),
            for (var i = 0; i < persona.beginDialogs.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${i.isEven ? '用户' : '助手'}：${persona.beginDialogs[i]}',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: colors.muted,
                  ),
                ),
              ),
          ],
          const SizedBox(height: 18),
          SectionLabel(
            label: '工具与连接器',
            trailing: Text(
              _capabilityTrailing(persona.tools, toolLabels),
              style: TextStyle(fontSize: 10.5, color: colors.accent),
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tool in toolLabels)
                AppPill(
                  label: tool,
                  color: colors.muted,
                  background: colors.surfaceSoft,
                ),
            ],
          ),
          const SizedBox(height: 14),
          SectionLabel(
            label: 'Skills',
            trailing: Text(
              _capabilityTrailing(persona.skills, skillLabels),
              style: TextStyle(fontSize: 10.5, color: colors.accent),
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final skill in skillLabels)
                AppPill(
                  label: skill,
                  color: colors.muted,
                  background: colors.surfaceSoft,
                ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: FilledButton(
            onPressed: _applying ? null : () => _apply(persona),
            child: Text(_applying ? '应用中…' : '应用到当前对话'),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _appBar(
    BuildContext context,
    PersonaInfo? persona, {
    required bool canWrite,
  }) {
    final colors = AppColors.of(context);
    return AppBar(
      leading: IconButton(
        onPressed: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/personas');
          }
        },
        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
      ),
      title: Text(persona?.name ?? '人格详情'),
      actions: [
        if (persona != null && canWrite) ...[
          IconButton(
            key: const ValueKey('persona-edit-action'),
            tooltip: '编辑人格',
            onPressed: _deleting ? null : () => _openEditor(persona),
            icon: const Icon(Icons.edit_outlined, size: 20),
          ),
          if (!persona.isDefault)
            IconButton(
              key: const ValueKey('persona-delete-action'),
              tooltip: '删除人格',
              onPressed: _deleting ? null : () => _delete(persona),
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
            ),
        ],
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: colors.line),
      ),
    );
  }
}
