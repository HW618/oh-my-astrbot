import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/capability_status.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/persona_manager/application/persona_catalog.dart';
import 'package:oh_my_astrbot/features/persona_model/application/model_catalog.dart';
import 'package:oh_my_astrbot/features/persona_model/application/model_search.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';

class RegenerateChoice {
  const RegenerateChoice({this.providerId, this.modelId, this.modelName});

  final String? providerId;
  final String? modelId;
  final String? modelName;
}

Future<void> showChatConfigSheet(BuildContext context) {
  return showInstantModalSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final colors = AppColors.of(sheetContext);
      return Container(
        height: MediaQuery.sizeOf(sheetContext).height * 0.86,
        decoration: BoxDecoration(
          color: colors.bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: const ChatConfigSheet(),
      );
    },
  );
}

Future<RegenerateChoice?> showRegenerateSheet(
  BuildContext context,
  ChatMessage message,
) {
  return showInstantModalSheet<RegenerateChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final colors = AppColors.of(sheetContext);
      return Container(
        height: MediaQuery.sizeOf(sheetContext).height * 0.86,
        decoration: BoxDecoration(
          color: colors.bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: RegenerateSheet(message: message),
      );
    },
  );
}

class ChatConfigSheet extends ConsumerStatefulWidget {
  const ChatConfigSheet({super.key});

  @override
  ConsumerState<ChatConfigSheet> createState() => _ChatConfigSheetState();
}

class _ChatConfigSheetState extends ConsumerState<ChatConfigSheet> {
  bool _loading = true;
  bool _dataLoaded = false;
  String? _error;
  List<ChatConfigProfile> _configs = const [];
  List<ModelInfo> _models = const [];
  List<String> _warnings = const [];

  String? _configId;
  String? _configName;
  String? _personaId;
  String? _personaName;
  ModelInfo? _model;
  bool _modelCleared = false;

  @override
  void initState() {
    super.initState();
    final selection = ref.read(chatControllerProvider).selection;
    _configId = selection.configId;
    _configName = selection.configName;
    _personaId = selection.personaId;
    _personaName = selection.personaName;

    // Profile-scoped catalog cache paints immediately; personas come from
    // personaCatalogProvider (watched in build).
    final activeProfileId = ref.read(activeProfileProvider)?.id;
    final cached = activeProfileId == null
        ? null
        : ChatConfigCatalogCache.read(activeProfileId);
    final catalog = ref.read(personaCatalogProvider);
    final catalogFresh = catalog.isFreshFor(activeProfileId);
    if (cached != null) {
      _loading = false;
      _dataLoaded = true;
      _applyLoadedData(
        configs: cached.configs,
        models: cached.models,
        warnings: const [],
        selection: selection,
      );
    } else if (catalogFresh) {
      // Skip full-sheet spinner so cached chips paint on first frame.
      _loading = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(personaCatalogProvider.notifier).load();
      _load();
    });
  }

  void _applyLoadedData({
    required List<ChatConfigProfile> configs,
    required List<ModelInfo> models,
    required List<String> warnings,
    required ChatSelection selection,
  }) {
    ChatConfigProfile? selected;
    for (final config in configs) {
      if (config.id == selection.configId ||
          config.name == selection.configName) {
        selected = config;
        break;
      }
    }
    selected ??= configs.isNotEmpty
        ? configs.firstWhere(
            (config) => config.isDefault,
            orElse: () => configs.first,
          )
        : null;
    ModelInfo? model;
    model = findModel(
      models,
      providerId: selection.providerId,
      modelId: selection.modelId,
      modelName: selection.modelName,
    );
    _configs = configs;
    _models = models;
    _warnings = warnings;
    _configId = selected?.id ?? selection.configId;
    _configName = selected?.name ?? selection.configName;
    _personaId = selection.personaId;
    _personaName = selection.personaName;
    _model = model;
    _error = null;
  }

  Future<void> _load() async {
    final profileId = ref.read(activeProfileProvider)?.id;
    final client = await ref.read(apiClientProvider.future);
    if (client == null || profileId == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _dataLoaded = true;
          _error = '尚未配置可用的实例。';
        });
      }
      return;
    }

    // Fresh in-memory / disk cache: skip the network round-trip for configs
    // only; still ensure the reactive model catalog is fresh independently.
    final configsFresh = ChatConfigCatalogCache.areConfigsFresh(profileId);
    if (configsFresh && _dataLoaded) {
      await ref.read(modelCatalogProvider.notifier).ensureLoaded();
      if (!mounted) {
        return;
      }
      final catalog = ref.read(modelCatalogProvider);
      setState(() {
        _loading = false;
        if (catalog.models.isNotEmpty) {
          _models = catalog.models;
        }
      });
      return;
    }

    // Stale disk cache or fresh persona catalog already painted the sheet —
    // refresh quietly without a full-sheet spinner so cached UI stays visible
    // while apply remains disabled until configs and models finish loading.
    final catalogFresh = ref.read(personaCatalogProvider).isFreshFor(profileId);
    final quietRefresh = _dataLoaded || catalogFresh;
    if (!quietRefresh && mounted) {
      setState(() => _loading = true);
    }

    final warnings = <String>[];
    final configsFuture = client.fetchConfigProfiles().then<List<ChatConfigProfile>>(
      (value) {
        if (value.isNotEmpty) {
          ChatConfigCatalogCache.writeConfigs(profileId, value);
        }
        return value;
      },
      onError: (Object error) {
        if (error is ApiException) {
          warnings.add('配置方案：${error.message}');
        } else {
          warnings.add('配置方案不可用');
        }
        return const <ChatConfigProfile>[];
      },
    );
    final results = await Future.wait<Object?>([
      configsFuture,
      ref.read(modelCatalogProvider.notifier).ensureLoaded(),
    ]);
    if (!mounted) {
      return;
    }
    final configs = results[0] as List<ChatConfigProfile>;
    final catalog = ref.read(modelCatalogProvider);
    var models = catalog.models;
    if (models.isEmpty) {
      models = ChatConfigCatalogCache.readModels(profileId) ?? _models;
    }
    if (catalog.capability == CapabilityStatus.unsupported) {
      warnings.add(capabilityMessage(CapabilityStatus.unsupported));
    } else if (catalog.error != null) {
      warnings.add(catalog.error!);
    } else if (catalog.capability == CapabilityStatus.unknown &&
        models.isEmpty) {
      warnings.add(capabilityMessage(CapabilityStatus.unknown));
    }

    final selection = ref.read(chatControllerProvider).selection;
    setState(() {
      _loading = false;
      _dataLoaded = true;
      _applyLoadedData(
        configs: configs,
        models: models,
        warnings: warnings,
        selection: selection,
      );
    });
  }

  Future<void> _pickModel() async {
    final selected = await showInstantModalSheet<ModelInfo>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final colors = AppColors.of(sheetContext);
        return Container(
          height: MediaQuery.sizeOf(sheetContext).height * 0.86,
          decoration: BoxDecoration(
            color: colors.bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: ModelPickerSheet(
            models: ref.read(modelCatalogProvider).models.isNotEmpty
                ? ref.read(modelCatalogProvider).models
                : _models,
            selected: _model,
          ),
        );
      },
    );
    if (!mounted) {
      return;
    }
    if (selected != null) {
      setState(() {
        if (selected.id.isEmpty) {
          _model = null;
          _modelCleared = true;
        } else {
          _model = selected;
          _modelCleared = false;
        }
      });
    }
  }

  Future<void> _apply() async {
    if (_loading || !_dataLoaded) {
      return;
    }
    ChatConfigProfile? config;
    for (final item in _configs) {
      if (item.id == _configId) {
        config = item;
        break;
      }
    }
    final activeModels = ref.watch(modelCatalogProvider).models.isNotEmpty
        ? ref.watch(modelCatalogProvider).models
        : _models;
    final model = _model;
    final previous = ref.read(chatControllerProvider).selection;
    // Keep a persisted override when the catalog is empty so apply cannot
    // silently clear it. An explicit picker clear still drops the override
    // because that path only happens when `activeModels` is non-empty.
    final keepMissingOverride =
        model == null && !_modelCleared && activeModels.isEmpty;
    final selection = ChatSelection(
      configId: _configId,
      configName: _configName ?? config?.name,
      personaId: _personaId,
      personaName: _personaName,
      providerId: model?.providerId ??
          (keepMissingOverride ? previous.providerId : null),
      providerName: model?.providerName ??
          (keepMissingOverride ? previous.providerName : null),
      modelId: model?.id ?? (keepMissingOverride ? previous.modelId : null),
      modelName:
          model?.name ?? (keepMissingOverride ? previous.modelName : null),
    );
    final result =
        await ref.read(chatControllerProvider.notifier).applySelection(
              selection,
            );
    if (!mounted) {
      return;
    }
    if (result.isFailure) {
      showAppSnack(context, result.message ?? '配置应用失败', error: true);
      return;
    }
    if (result.isPending) {
      showAppSnack(context, result.message ?? '人格已本地选中');
      Navigator.pop(context);
      return;
    }
    showAppSnack(context, '配置已应用');
    Navigator.pop(context);
  }

  void _openPersonaManager() {
    Navigator.pop(context);
    context.push('/personas');
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final profile = ref.watch(activeProfileProvider);
    final selection = ref.watch(chatControllerProvider).selection;
    final catalog = ref.watch(personaCatalogProvider);
    final modelCatalog = ref.watch(modelCatalogProvider);
    final effectiveModels =
        modelCatalog.models.isNotEmpty ? modelCatalog.models : _models;
    final catalogMatchesProfile = catalog.belongsToProfile(profile?.id);
    final personas =
        catalogMatchesProfile ? catalog.personas : const <PersonaInfo>[];
    final warnings = [
      ..._warnings,
      if (catalogMatchesProfile && catalog.error != null) '人格：${catalog.error}',
    ];
    final stagedModel = _model ??
        (_modelCleared
            ? null
            : findModel(
                effectiveModels,
                providerId: selection.providerId,
                modelId: selection.modelId,
                modelName: selection.modelName,
              ));
    final displayModel = stagedModel?.name ??
        (_modelCleared
            ? null
            : (selection.modelName?.isNotEmpty == true
                ? selection.modelName
                : null)) ??
        '跟随 Config Profile';
    final isStale = stagedModel == null &&
        !_modelCleared &&
        ref.read(modelCatalogProvider.notifier).isCurrentModelStale(
              providerId: selection.providerId,
              modelId: selection.modelId,
              modelName: selection.modelName,
            );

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
          padding: const EdgeInsets.fromLTRB(22, 14, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '对话配置',
                  style: AppTheme.serif(
                    size: 25,
                    color: colors.ink,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: Icon(Icons.close_rounded, size: 20, color: colors.muted),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
          child: Row(
            children: [
              const StatusDot(size: 6, glow: true),
              const SizedBox(width: 6),
              Text(
                '${profile?.name ?? 'AstrBot'} · 已连接',
                style: TextStyle(fontSize: 11, color: colors.muted),
              ),
              const Spacer(),
              AppPill(
                label: 'chat + config',
                color: colors.muted,
                background: colors.surfaceSoft,
                compact: true,
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
                  children: [
                    if (_error != null) ...[
                      _Notice(
                        icon: Icons.error_outline_rounded,
                        text: _error!,
                        color: colors.danger,
                        background: colors.dangerSoft,
                      ),
                      const SizedBox(height: 12),
                    ],
                    SectionLabel(
                      label: '配置方案',
                      trailing: Text(
                        'CONFIG PROFILE',
                        style: AppTheme.mono(
                          size: 9,
                          letterSpacing: 0.8,
                          color: colors.accent,
                        ),
                      ),
                    ),
                    if (_configs.isEmpty)
                      _ConfigTile(
                        name: _configName ?? '默认配置',
                        subtitle:
                            '${_model?.name ?? selection.modelName ?? '跟随服务端默认'} · 通用对话',
                        selected: true,
                        current: true,
                        onTap: () {},
                      )
                    else
                      for (final config in _configs)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _ConfigTile(
                            name: config.name,
                            subtitle: config.subtitle,
                            selected: config.id == _configId,
                            current: config.id == _configId ||
                                config.name == selection.configName,
                            onTap: () => setState(() {
                              _configId = config.id;
                              _configName = config.name;
                            }),
                          ),
                        ),
                    const SizedBox(height: 12),
                    SectionLabel(
                      label: '人格',
                      trailing: TextButton(
                        onPressed: _openPersonaManager,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          '管理',
                          style: TextStyle(
                            color: colors.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    if (personas.isEmpty)
                      Text(
                        catalog.loading ? '正在加载人格列表…' : '当前 Scope 无法读取人格列表。',
                        style: TextStyle(fontSize: 11.5, color: colors.subtle),
                      )
                    else
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final persona in personas)
                            _PersonaChip(
                              label: persona.name,
                              selected: persona.id == _personaId ||
                                  persona.name == _personaName,
                              onTap: () => setState(() {
                                if (_personaId == persona.id) {
                                  _personaId = null;
                                  _personaName = null;
                                } else {
                                  _personaId = persona.id;
                                  _personaName = persona.name;
                                }
                              }),
                            ),
                        ],
                      ),
                    const SizedBox(height: 16),
                    SectionLabel(
                      label: '模型',
                      trailing: TextButton(
                        onPressed: ref.watch(modelCatalogProvider).refreshing
                            ? null
                            : () async {
                                final result = await ref
                                    .read(modelCatalogProvider.notifier)
                                    .refresh(bypassTtl: true);
                                if (!mounted) {
                                  return;
                                }
                                setState(() {
                                  if (result.models.isNotEmpty) {
                                    _models = result.models;
                                  } else {
                                    _models =
                                        ref.read(modelCatalogProvider).models;
                                  }
                                });
                              },
                        child: Text(
                          ref.watch(modelCatalogProvider).refreshing
                              ? '刷新中'
                              : '刷新模型',
                        ),
                      ),
                    ),
                    if (modelCatalog.capability == CapabilityStatus.unsupported)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          capabilityMessage(CapabilityStatus.unsupported),
                          style: TextStyle(fontSize: 11, color: colors.warning),
                        ),
                      )
                    else if (modelCatalog.error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          modelCatalog.error!,
                          style: TextStyle(fontSize: 11, color: colors.warning),
                        ),
                      ),
                    if (isStale)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          '当前模型不可用，请重新选择。',
                          style: TextStyle(fontSize: 12, color: colors.danger),
                        ),
                      ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(13, 11, 10, 11),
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
                              color: colors.ink,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Center(
                              child: Text(
                                _providerInitial(displayModel),
                                style: AppTheme.serif(
                                  size: 16,
                                  color: colors.bg,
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
                                  displayModel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: colors.ink,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  _model?.subtitle.isNotEmpty == true
                                      ? _model!.subtitle
                                      : '应用到对话后，发送消息将使用所选模型',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: colors.subtle,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed:
                                effectiveModels.isEmpty ? null : _pickModel,
                            child: Text(
                              '更换',
                              style: TextStyle(
                                color: effectiveModels.isEmpty
                                    ? colors.subtle
                                    : colors.accent,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _Notice(
                      icon: Icons.auto_awesome_rounded,
                      text:
                          '更换模型并应用后，常规对话会像网页端一样携带 selected_provider / selected_model；也可通过 Config Profile 切换整套配置。',
                      color: colors.muted,
                      background: colors.accentFaint,
                      accent: colors.accent,
                    ),
                    if (warnings.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      for (final warning in warnings)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '· $warning',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: colors.warning,
                              height: 1.4,
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(
            22,
            10,
            22,
            12 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          decoration: BoxDecoration(
            color: colors.bg,
            border: Border(top: BorderSide(color: colors.line)),
          ),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _loading || !_dataLoaded ? null : _apply,
              child: const Text('应用配置'),
            ),
          ),
        ),
      ],
    );
  }

  String _providerInitial(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      return 'A';
    }
    return trimmed.substring(0, 1).toUpperCase();
  }
}

class _ConfigTile extends StatelessWidget {
  const _ConfigTile({
    required this.name,
    required this.subtitle,
    required this.selected,
    required this.current,
    required this.onTap,
  });

  final String name;
  final String subtitle;
  final bool selected;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Material(
      color: selected ? colors.accentFaint : colors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? colors.accent : colors.line,
              width: selected ? 1.3 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 17,
                height: 17,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? colors.accent : colors.lineStrong,
                    width: 1.5,
                  ),
                ),
                child: selected
                    ? Center(
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: colors.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      )
                    : null,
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
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colors.ink,
                            ),
                          ),
                        ),
                        if (current) ...[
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
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.muted,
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

class _PersonaChip extends StatelessWidget {
  const _PersonaChip({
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
    return Material(
      color: selected ? colors.ink : colors.surface,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? colors.ink : colors.line,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: selected ? colors.bg : colors.ink2,
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.text,
    required this.color,
    required this.background,
    this.accent,
  });

  final IconData icon;
  final String text;
  final Color color;
  final Color background;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: (accent ?? color).withValues(alpha: 0.14)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: accent ?? color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.3,
                height: 1.5,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ModelPickerSheet extends StatefulWidget {
  const ModelPickerSheet({
    super.key,
    required this.models,
    this.selected,
  });

  final List<ModelInfo> models;
  final ModelInfo? selected;

  @override
  State<ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends State<ModelPickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final models = filterModels(widget.models, _query);
    return Padding(
      // Keep the search field and the list above the on-screen keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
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
                    '选择模型',
                    style: AppTheme.serif(size: 22, color: colors.ink),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon:
                      Icon(Icons.close_rounded, size: 20, color: colors.muted),
                ),
              ],
            ),
          ),
          if (widget.models.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: _ModelSearchField(
                controller: _searchController,
                hasQuery: _query.isNotEmpty,
                onChanged: (value) => setState(() => _query = value),
                onClear: () {
                  _searchController.clear();
                  setState(() => _query = '');
                },
              ),
            ),
          Expanded(
            child: widget.models.isEmpty
                ? Center(
                    child: Text(
                      '暂时无法读取模型列表，请重试。',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.muted, fontSize: 12),
                    ),
                  )
                : models.isEmpty
                    ? Center(
                        child: Text(
                          '没有匹配的模型',
                          style: TextStyle(color: colors.muted, fontSize: 12.5),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: models.length + 1,
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            final cleared = widget.selected == null;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 7),
                              child: ListTile(
                                title: const Text('默认模型 / 跟随 Config Profile'),
                                selected: cleared,
                                onTap: () => Navigator.pop(
                                  context,
                                  const ModelInfo(id: '', name: ''),
                                ),
                              ),
                            );
                          }
                          final model = models[index - 1];
                          final isSelected =
                              widget.selected?.providerId == model.providerId &&
                                  widget.selected?.id == model.id;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 7),
                            child: Material(
                              color: isSelected
                                  ? colors.accentFaint
                                  : colors.surface,
                              borderRadius: BorderRadius.circular(13),
                              child: InkWell(
                                onTap: () => Navigator.pop(context, model),
                                borderRadius: BorderRadius.circular(13),
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(13),
                                    border: Border.all(
                                      color: isSelected
                                          ? colors.accent
                                          : colors.line,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 16,
                                        height: 16,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: isSelected
                                                ? colors.accent
                                                : colors.lineStrong,
                                            width: 1.4,
                                          ),
                                        ),
                                        child: isSelected
                                            ? Center(
                                                child: Container(
                                                  width: 7,
                                                  height: 7,
                                                  decoration: BoxDecoration(
                                                    color: colors.accent,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                              )
                                            : null,
                                      ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              model.name,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                                color: colors.ink,
                                              ),
                                            ),
                                            if (model.subtitle.isNotEmpty)
                                              Text(
                                                model.subtitle,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  color: colors.muted,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class _ModelSearchField extends StatelessWidget {
  const _ModelSearchField({
    required this.controller,
    required this.hasQuery,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool hasQuery;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return TextField(
      controller: controller,
      onChanged: onChanged,
      style: TextStyle(fontSize: 13.5, color: colors.ink),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: '搜索模型或 Provider',
        prefixIcon: Icon(
          Icons.search_rounded,
          size: 18,
          color: colors.subtle,
        ),
        prefixIconConstraints:
            const BoxConstraints(minWidth: 42, minHeight: 20),
        suffixIcon: hasQuery
            ? IconButton(
                onPressed: onClear,
                icon: Icon(
                  Icons.close_rounded,
                  size: 17,
                  color: colors.subtle,
                ),
                splashRadius: 18,
                tooltip: '清除搜索',
              )
            : null,
        suffixIconConstraints:
            const BoxConstraints(minWidth: 38, minHeight: 20),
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
    );
  }
}

class RegenerateSheet extends ConsumerStatefulWidget {
  const RegenerateSheet({super.key, required this.message});

  final ChatMessage message;

  @override
  ConsumerState<RegenerateSheet> createState() => _RegenerateSheetState();
}

class _RegenerateSheetState extends ConsumerState<RegenerateSheet> {
  bool _loading = true;
  List<ModelInfo> _models = const [];
  ModelInfo? _selected;
  String? _error;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    final profileId = ref.read(activeProfileProvider)?.id;
    final cachedModels =
        profileId == null ? null : ChatConfigCatalogCache.readModels(profileId);
    if (cachedModels != null) {
      _models = cachedModels;
      _loading = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final profileId = ref.read(activeProfileProvider)?.id;
    final client = await ref.read(apiClientProvider.future);
    if (client == null || profileId == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '尚未配置可用的实例。';
        });
      }
      return;
    }
    if (ChatConfigCatalogCache.areModelsFresh(profileId) &&
        _models.isNotEmpty) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = null;
        });
      }
      return;
    }
    try {
      await ref.read(modelCatalogProvider.notifier).ensureLoaded();
      final catalog = ref.read(modelCatalogProvider);
      final models = catalog.models.isNotEmpty
          ? catalog.models
          : (ChatConfigCatalogCache.readModels(profileId) ?? _models);
      if (!mounted) {
        return;
      }
      setState(() {
        _models = models;
        _loading = false;
        if (catalog.capability == CapabilityStatus.unsupported) {
          _error = capabilityMessage(CapabilityStatus.unsupported);
        } else {
          _error = catalog.error;
        }
      });
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final selection = ref.watch(chatControllerProvider).selection;
    final modelCatalog = ref.watch(modelCatalogProvider);
    final effectiveModels =
        modelCatalog.models.isNotEmpty ? modelCatalog.models : _models;
    final models = filterModels(effectiveModels, _query);
    final currentIsStale = _selected == null &&
        ref.read(modelCatalogProvider.notifier).isCurrentModelStale(
              providerId: selection.providerId,
              modelId: selection.modelId,
              modelName: selection.modelName,
            );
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
          padding: const EdgeInsets.fromLTRB(22, 14, 14, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '重新生成',
                  style: AppTheme.serif(size: 24, color: colors.ink),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: Icon(Icons.close_rounded, size: 20, color: colors.muted),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
          child: Text(
            '使用当前配置，或临时覆盖本次生成使用的模型。',
            style: TextStyle(fontSize: 11.5, color: colors.muted),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: ref.watch(modelCatalogProvider).refreshing
                ? null
                : () async {
                    await ref
                        .read(modelCatalogProvider.notifier)
                        .refresh(bypassTtl: true);
                    if (mounted) {
                      setState(() {
                        _models = ref.read(modelCatalogProvider).models;
                      });
                    }
                  },
            child: Text(
              ref.watch(modelCatalogProvider).refreshing ? '刷新中' : '刷新模型',
            ),
          ),
        ),
        if (ref.watch(modelCatalogProvider).capability ==
            CapabilityStatus.unsupported)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
            child: Text(
              capabilityMessage(CapabilityStatus.unsupported),
              style: TextStyle(fontSize: 11, color: colors.warning),
            ),
          )
        else if (ref.watch(modelCatalogProvider).error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
            child: Text(
              ref.watch(modelCatalogProvider).error!,
              style: TextStyle(fontSize: 11, color: colors.warning),
            ),
          ),
        if (currentIsStale)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
            child: Text(
              '当前模型不可用，请临时选择有效模型或先重选默认模型。',
              style: TextStyle(fontSize: 11.5, color: colors.danger),
            ),
          ),
        if (effectiveModels.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
            child: _ModelSearchField(
              controller: _searchController,
              hasQuery: _query.isNotEmpty,
              onChanged: (value) => setState(() => _query = value),
              onClear: () {
                _searchController.clear();
                setState(() => _query = '');
              },
            ),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: 1 +
                      (_error != null ? 1 : 0) +
                      (models.isEmpty ? 1 : models.length),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return _ModelChoice(
                        title: selection.modelLabel,
                        subtitle: '当前配置 · ${selection.configLabel}',
                        selected: _selected == null,
                        onTap: () => setState(() => _selected = null),
                      );
                    }
                    var offset = 1;
                    if (_error != null) {
                      if (index == offset) {
                        return Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.warning,
                            ),
                          ),
                        );
                      }
                      offset++;
                    }
                    if (models.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          effectiveModels.isEmpty
                              ? '当前登录态无法读取 Provider，仍可使用当前配置重新生成。'
                              : '没有匹配的模型',
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.subtle,
                          ),
                        ),
                      );
                    }
                    final model = models[index - offset];
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: _ModelChoice(
                        title: model.name,
                        subtitle: model.subtitle,
                        selected: _selected?.id == model.id &&
                            _selected?.providerId == model.providerId,
                        onTap: () => setState(() => _selected = model),
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(
            22,
            10,
            22,
            12 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.line)),
          ),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _loading
                  ? null
                  : () {
                      final stale = _selected == null &&
                          ref
                              .read(modelCatalogProvider.notifier)
                              .isCurrentModelStale(
                                providerId: selection.providerId,
                                modelId: selection.modelId,
                                modelName: selection.modelName,
                              );
                      if (stale) {
                        setState(() {
                          _error = '当前模型不可用，请临时选择有效模型或先重选默认模型。';
                        });
                        return;
                      }
                      Navigator.pop(
                        context,
                        RegenerateChoice(
                          providerId: _selected?.providerId,
                          modelId: _selected?.id,
                          modelName: _selected?.name,
                        ),
                      );
                    },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('重新生成'),
            ),
          ),
        ),
      ],
    );
  }
}

class _ModelChoice extends StatelessWidget {
  const _ModelChoice({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Material(
      color: selected ? colors.accentFaint : colors.surface,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected ? colors.accent : colors.line,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? colors.accent : colors.lineStrong,
                    width: 1.4,
                  ),
                ),
                child: selected
                    ? Center(
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: colors.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: colors.ink,
                      ),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: colors.muted,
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
