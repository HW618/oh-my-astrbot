import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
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

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final catalog = ref.watch(personaCatalogProvider);
    final persona = _find(catalog);

    if (persona == null) {
      return Scaffold(
        backgroundColor: colors.bg,
        appBar: _appBar(context, null),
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

    return Scaffold(
      backgroundColor: colors.bg,
      appBar: _appBar(context, persona),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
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
          if (persona.tools?.isNotEmpty == true) ...[
            const SizedBox(height: 14),
            const SectionLabel(label: '工具'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tool in persona.tools!)
                  AppPill(
                    label: tool,
                    color: colors.muted,
                    background: colors.surfaceSoft,
                  ),
              ],
            ),
          ],
          if (persona.skills?.isNotEmpty == true) ...[
            const SizedBox(height: 14),
            const SectionLabel(label: 'Skills'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final skill in persona.skills!)
                  AppPill(
                    label: skill,
                    color: colors.muted,
                    background: colors.surfaceSoft,
                  ),
              ],
            ),
          ],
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

  PreferredSizeWidget _appBar(BuildContext context, PersonaInfo? persona) {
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
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: colors.line),
      ),
    );
  }
}
