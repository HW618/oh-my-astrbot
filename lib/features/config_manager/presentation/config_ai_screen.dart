import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/core/models/capability_status.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:oh_my_astrbot/features/config_manager/domain/config_draft.dart';
import 'package:oh_my_astrbot/features/config_manager/domain/config_json.dart';
import 'package:oh_my_astrbot/features/config_manager/presentation/config_nav.dart';
import 'package:oh_my_astrbot/features/config_manager/presentation/schema_form.dart';
import 'package:oh_my_astrbot/features/persona_manager/application/persona_catalog.dart';
import 'package:oh_my_astrbot/features/persona_model/application/model_catalog.dart';

class ConfigAiScreen extends ConsumerStatefulWidget {
  const ConfigAiScreen({super.key, this.from});

  final String? from;

  @override
  ConsumerState<ConfigAiScreen> createState() => _ConfigAiScreenState();
}

class _ConfigAiScreenState extends ConsumerState<ConfigAiScreen> {
  CapabilityStatus _capability = CapabilityStatus.unknown;
  String? _error;
  bool _loading = true;
  List<ChatConfigProfile> _profiles = const [];
  String? _selectedId;
  ConfigDraft? _draft;
  final Set<String> _revealed = {};
  String? _saveMessage;
  Map<String, dynamic>? _aiI18n;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<bool> _confirmDiscard() async {
    if (_draft?.isDirty != true) {
      return true;
    }
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('放弃未保存修改？'),
        content: Text('有 ${_draft!.dirtyPaths.length} 项未保存。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('留在当前页'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('放弃并继续'),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _back() async {
    if (!await _confirmDiscard()) {
      return;
    }
    if (!mounted) {
      return;
    }
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(configReturnPath(widget.from));
    }
  }

  Future<Map<String, dynamic>?> _loadAiI18n() async {
    try {
      final raw = await rootBundle
          .loadString('assets/i18n/config-metadata.zh-CN.json');
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _load({String? profileId}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = await ref.read(apiClientProvider.future);
      if (client == null) {
        setState(() {
          _loading = false;
          _capability = CapabilityStatus.unknown;
          _error = '尚未配置可用的实例。';
        });
        return;
      }
      _aiI18n ??= await _loadAiI18n();
      final profiles = await client.fetchManagedConfigProfiles();
      final schemaDetail = await client.fetchConfigProfileSchema();
      final schema = ConfigSchemaSnapshot(
        config: schemaDetail.config,
        metadata: schemaDetail.metadata,
      );
      if (profiles.isEmpty) {
        setState(() {
          _profiles = profiles;
          _capability = CapabilityStatus.empty;
          _loading = false;
        });
        return;
      }
      final selected = profileId ??
          _selectedId ??
          profiles
              .firstWhere((item) => item.isDefault,
                  orElse: () => profiles.first)
              .id;
      final detail = await client.fetchConfigProfile(selected);
      final draft = ConfigDraft.fromLoaded(
        configId: selected,
        currentConfig: detail.config,
        schema: schema,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _profiles = profiles;
        _selectedId = selected;
        _draft = draft;
        _capability = CapabilityStatus.available;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _capability = error.statusCode == 400
            ? CapabilityStatus.available
            : capabilityFromStatusCode(error.statusCode);
        _error = error.statusCode == 400
            ? error.message
            : (_capability == CapabilityStatus.unknown
                ? error.message
                : capabilityMessage(_capability, detail: error.message));
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _capability = CapabilityStatus.unknown;
        _error = error.toString();
      });
    }
  }

  Future<void> _selectProfile(String id) async {
    if (id == _selectedId) {
      return;
    }
    if (!await _confirmDiscard()) {
      return;
    }
    await _load(profileId: id);
  }

  Future<bool> _confirmRuntime(String nextRuntime) async {
    final current =
        readDotted(_draft!.draftConfig, 'agent.runtime')?.toString();
    if (current == nextRuntime) {
      return true;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('切换执行方式？'),
        content: const Text(
          '切换 agent.runtime 会按新执行器的 runtime_defaults 重置 agent.config，不会保留上一类型的参数。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('确认切换'),
          ),
        ],
      ),
    );
    if (accepted != true) {
      return false;
    }
    final defaults = runtimeDefaultsFor(_draft!.schema, nextRuntime);
    writeDotted(_draft!.draftConfig, 'agent.runtime', nextRuntime);
    if (defaults is Map) {
      writeDotted(
        _draft!.draftConfig,
        'agent.config',
        deepCopyConfig(Map<String, dynamic>.from(defaults)),
      );
    }
    _draft!.recomputeDirty();
    setState(() {});
    return false;
  }

  Future<void> _pickSpecial(SchemaField field, dynamic current) async {
    final draft = _draft;
    if (draft == null) {
      return;
    }
    if (field.special == 'select_persona') {
      await ref.read(personaCatalogProvider.notifier).load();
      if (!mounted) {
        return;
      }
      final personas = ref.read(personaCatalogProvider).personas;
      final selected = await showDialog<String>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: const Text('选择人格'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, ''),
              child: const Text('清空 / 默认'),
            ),
            if (personas.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 8, 24, 8),
                child: Text('暂无可选人格。'),
              ),
            for (final persona in personas)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, persona.id),
                child: Text(persona.name),
              ),
          ],
        ),
      );
      if (selected != null) {
        applyAiField(draft, field.path, selected);
        setState(() {});
      }
      return;
    }

    final client = await ref.read(apiClientProvider.future);
    if (client == null) {
      return;
    }
    await ref.read(modelCatalogProvider.notifier).ensureLoaded();
    List<ProviderInfo> providers = const [];
    try {
      providers = await client.fetchProviders();
    } catch (_) {
      providers = const [];
    }
    if (!mounted) {
      return;
    }
    final ids = <String>{
      for (final provider in providers)
        if (provider.id.isNotEmpty) provider.id,
      for (final model in ref.read(modelCatalogProvider).models)
        if ((model.providerId ?? '').isNotEmpty) model.providerId!,
    }.toList()
      ..sort();
    if (field.special == 'select_providers') {
      final selected = {
        if (current is List)
          for (final item in current) item.toString(),
      };
      final confirmed = await showDialog<Set<String>>(
        context: context,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: const Text('选择提供商'),
              content: SizedBox(
                width: 320,
                child: ids.isEmpty
                    ? const Text('暂无可选提供商。')
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final id in ids)
                            CheckboxListTile(
                              value: selected.contains(id),
                              title: Text(id),
                              onChanged: (checked) {
                                setDialogState(() {
                                  if (checked == true) {
                                    selected.add(id);
                                  } else {
                                    selected.remove(id);
                                  }
                                });
                              },
                            ),
                        ],
                      ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, selected),
                  child: const Text('确定'),
                ),
              ],
            ),
          );
        },
      );
      if (confirmed != null) {
        applyAiField(draft, field.path, confirmed.toList());
        setState(() {});
      }
      return;
    }

    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('选择提供商'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, ''),
            child: const Text('清空 / 默认'),
          ),
          if (ids.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 8, 24, 8),
              child: Text('暂无可选提供商。'),
            ),
          for (final id in ids)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, id),
              child: Text(id),
            ),
        ],
      ),
    );
    if (selected != null) {
      applyAiField(draft, field.path, selected);
      setState(() {});
    }
  }

  Future<void> _save({String? totpCode}) async {
    final draft = _draft;
    if (draft == null || draft.saving) {
      return;
    }
    setState(() {
      draft.saving = true;
      _saveMessage = null;
      _error = null;
    });
    final savedPayload = draft.payloadForSave();
    try {
      final client = await ref.read(apiClientProvider.future);
      if (client == null) {
        throw ApiException(message: '尚未配置可用的实例。');
      }
      final message = await client.updateConfigProfile(
        draft.configId,
        savedPayload,
        totpCode: totpCode,
      );
      Map<String, dynamic> nextConfig = savedPayload;
      try {
        final refreshed = await client.fetchConfigProfile(draft.configId);
        nextConfig = refreshed.config;
      } catch (_) {
        // Save already succeeded on the server; keep the submitted snapshot
        // as the new baseline if the follow-up reload fails transiently.
      }
      final next = ConfigDraft.fromLoaded(
        configId: draft.configId,
        currentConfig: nextConfig,
        schema: draft.schema,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _draft = next;
        _saveMessage = message;
      });
    } on ApiException catch (error) {
      if (error.totpRequired) {
        final code = await _askTotp();
        if (!mounted) {
          return;
        }
        if (code == null) {
          setState(() => draft.saving = false);
          return;
        }
        await _save(totpCode: code);
        return;
      }
      if (!mounted) {
        return;
      }
      setState(() {
        draft.saving = false;
        if (error.isForbidden) {
          _capability = CapabilityStatus.forbidden;
        } else if (error.statusCode == 404 || error.statusCode == 405) {
          _capability = CapabilityStatus.unsupported;
        }
        _error = error.message;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        draft.saving = false;
        _error = error.toString();
      });
    }
  }

  Future<String?> _askTotp() async {
    final controller = TextEditingController();
    String? validationError;
    final code = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('二次验证'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  hintText: '6 位 TOTP 验证码',
                  errorText: validationError,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final trimmed = controller.text.trim();
                if (!isTotpCode(trimmed)) {
                  setDialogState(() {
                    validationError = '只接受 6 位 TOTP 验证码，不接受恢复码。';
                  });
                  return;
                }
                Navigator.pop(dialogContext, trimmed);
              },
              child: const Text('验证'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    return code;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final draft = _draft;
    final fields = draft == null
        ? const <SchemaField>[]
        : fieldsFromAiMetadata(
            draft.schema.metadata,
            i18n: _aiI18n,
            runtime:
                readDotted(draft.draftConfig, 'agent.runtime')?.toString(),
          );
    final canSave = _capability == CapabilityStatus.available &&
        draft != null &&
        draft.isDirty &&
        !draft.saving;
    final showForm = draft != null &&
        (_capability == CapabilityStatus.available ||
            _capability == CapabilityStatus.forbidden ||
            _capability == CapabilityStatus.unsupported);

    return PopScope(
      canPop: draft?.isDirty != true,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) {
          return;
        }
        await _back();
      },
      child: Scaffold(
        backgroundColor: colors.bg,
        appBar: AppBar(
          leading: IconButton(
            onPressed: _back,
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
          ),
          title: const Text('AI 配置'),
          actions: [
            TextButton(
              onPressed: canSave ? () => _save() : null,
              child: Text(draft?.saving == true ? '保存中' : '保存'),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
                children: [
                  Text(
                    '接口无 ETag。若已在 Web Dashboard 修改，请先重新加载，避免后写覆盖。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: colors.warning,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child:
                          Text(_error!, style: TextStyle(color: colors.danger)),
                    ),
                  if (_saveMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(_saveMessage!,
                          style: TextStyle(color: colors.success)),
                    ),
                  if (_capability != CapabilityStatus.available &&
                      _capability != CapabilityStatus.empty)
                    Text(capabilityMessage(_capability, detail: _error)),
                  if (_capability == CapabilityStatus.unknown)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: _load,
                        child: const Text('重试'),
                      ),
                    ),
                  if (_capability == CapabilityStatus.empty)
                    const Text('当前实例没有 Config Profile。'),
                  if (_profiles.isNotEmpty)
                    DropdownButton<String>(
                      isExpanded: true,
                      value: _selectedId,
                      items: [
                        for (final profile in _profiles)
                          DropdownMenuItem(
                            value: profile.id,
                            child: Text(
                              '${profile.name}${profile.path == null ? '' : ' · ${profile.path}'}',
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          _selectProfile(value);
                        }
                      },
                    ),
                  if (showForm) ...[
                    const SizedBox(height: 12),
                    SchemaForm(
                      key: ValueKey('ai-form-${draft.configId}'),
                      formKey: draft.configId,
                      fields: fields,
                      values: valuesForFields(draft.draftConfig, fields),
                      readOnly: _capability != CapabilityStatus.available,
                      revealedSecrets: _revealed,
                      onToggleSecret: (path) {
                        setState(() {
                          if (!_revealed.add(path)) {
                            _revealed.remove(path);
                          }
                        });
                      },
                      onRuntimeChange: _confirmRuntime,
                      onPickSpecial: _pickSpecial,
                      onChanged: (path, value) {
                        if (path == 'agent.runtime') {
                          return;
                        }
                        applyAiField(draft, path, value);
                        setState(() {});
                      },
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
