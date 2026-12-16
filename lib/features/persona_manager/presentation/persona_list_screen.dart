import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/features/persona_manager/application/persona_catalog.dart';

class PersonaListScreen extends ConsumerStatefulWidget {
  const PersonaListScreen({super.key});

  @override
  ConsumerState<PersonaListScreen> createState() => _PersonaListScreenState();
}

class _PersonaListScreenState extends ConsumerState<PersonaListScreen> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(personaCatalogProvider.notifier).load();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/chat');
    }
  }

  List<PersonaInfo> _filtered(List<PersonaInfo> personas) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) {
      return personas;
    }
    return [
      for (final persona in personas)
        if (persona.name.toLowerCase().contains(q) ||
            persona.id.toLowerCase().contains(q) ||
            (persona.systemPrompt?.toLowerCase().contains(q) ?? false) ||
            (persona.description?.toLowerCase().contains(q) ?? false))
          persona,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final catalog = ref.watch(personaCatalogProvider);
    final personas = _filtered(catalog.personas);

    return Scaffold(
      backgroundColor: colors.bg,
      appBar: AppBar(
        leading: IconButton(
          onPressed: _back,
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
        ),
        title: Column(
          children: [
            const Text('人格管理'),
            Text(
              catalog.loading && !catalog.hasPersonas
                  ? '加载中'
                  : '${catalog.personas.length} 个人格',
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
      floatingActionButton: catalog.canWrite
          ? FloatingActionButton.extended(
              key: const ValueKey('persona-create-fab'),
              onPressed: () => context.push('/personas/editor'),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('创建人格'),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _query = value),
              style: TextStyle(fontSize: 13.5, color: colors.ink),
              decoration: InputDecoration(
                hintText: '搜索人格',
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: colors.subtle,
                ),
                prefixIconConstraints:
                    const BoxConstraints(minWidth: 42, minHeight: 20),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: colors.subtle,
                        ),
                      ),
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
          if (catalog.isReadOnly)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Container(
                width: double.infinity,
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
                        '只读模式：当前实例未开放创建、编辑或删除人格的接口。',
                        style: TextStyle(
                          color: colors.warning,
                          fontSize: 11.5,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (catalog.error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: colors.dangerSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 16,
                      color: colors.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        catalog.error!,
                        style: TextStyle(
                          color: colors.danger,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          ref.read(personaCatalogProvider.notifier).load(
                                force: true,
                              ),
                      child: Text(
                        '重试',
                        style: TextStyle(color: colors.danger, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: catalog.loading && !catalog.hasPersonas
                ? const Center(child: CircularProgressIndicator())
                : personas.isEmpty
                    ? _EmptyPersonas(
                        searching: _query.trim().isNotEmpty,
                        hasError: catalog.error != null,
                        onRetry: () => ref
                            .read(personaCatalogProvider.notifier)
                            .load(force: true),
                      )
                    : RefreshIndicator(
                        color: colors.accent,
                        backgroundColor: colors.surface,
                        onRefresh: () => ref
                            .read(personaCatalogProvider.notifier)
                            .load(force: true),
                        child: ListView.builder(
                          padding: EdgeInsets.fromLTRB(
                              16, 4, 16, catalog.canWrite ? 96 : 28),
                          itemCount: personas.length,
                          itemBuilder: (context, index) {
                            final persona = personas[index];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _PersonaTile(
                                persona: persona,
                                onTap: () => context.push(
                                  '/personas/detail?id=${Uri.encodeComponent(persona.id)}',
                                ),
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

class _PersonaTile extends StatelessWidget {
  const _PersonaTile({
    required this.persona,
    required this.onTap,
  });

  final PersonaInfo persona;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final preview = persona.promptPreview;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.line),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: colors.accentSoft,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Center(
                  child: Text(
                    (persona.emoji?.trim().isNotEmpty == true)
                        ? persona.emoji!.trim()
                        : persona.name.trim().isEmpty
                            ? '人'
                            : persona.name.trim().substring(0, 1),
                    style: AppTheme.serif(
                      size: persona.emoji?.trim().isNotEmpty == true ? 16 : 15,
                      color: colors.accentDeep,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      persona.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preview.isEmpty
                          ? (persona.description?.trim().isNotEmpty == true
                              ? persona.description!.trim()
                              : persona.id)
                          : preview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.35,
                        color: colors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: colors.subtle,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyPersonas extends StatelessWidget {
  const _EmptyPersonas({
    required this.searching,
    required this.hasError,
    required this.onRetry,
  });

  final bool searching;
  final bool hasError;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final title = searching
        ? '没有匹配的人格'
        : hasError
            ? '无法加载人格'
            : '还没有人格';
    final subtitle = searching
        ? '试试其他关键词。'
        : hasError
            ? '检查实例连接或权限后重试。'
            : '当前实例没有返回可用人格。';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.psychology_outlined,
              size: 40,
              color: colors.subtle,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: AppTheme.serif(size: 20, color: colors.ink),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: colors.muted),
            ),
            if (hasError && !searching) ...[
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: onRetry,
                child: const Text('重试'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
