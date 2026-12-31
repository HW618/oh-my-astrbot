import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/core/models/capability_status.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:oh_my_astrbot/features/config_manager/domain/config_json.dart';
import 'package:oh_my_astrbot/features/config_manager/domain/plugin_config_draft.dart';
import 'package:oh_my_astrbot/features/config_manager/presentation/config_nav.dart';
import 'package:oh_my_astrbot/features/config_manager/presentation/schema_form.dart';
import 'package:oh_my_astrbot/features/ops_panel/application/ops_controller.dart';

class PluginConfigFormScreen extends ConsumerStatefulWidget {
  const PluginConfigFormScreen({
    super.key,
    required this.pluginId,
    this.from,
  });

  final String pluginId;
  final String? from;

  @override
  ConsumerState<PluginConfigFormScreen> createState() =>
      _PluginConfigFormScreenState();
}

class _PluginConfigFormScreenState
    extends ConsumerState<PluginConfigFormScreen> {
  CapabilityStatus _capability = CapabilityStatus.unknown;
  String? _error;
  String? _message;
  bool _loading = true;
  bool _empty = false;
  PluginConfigDraft? _draft;
  final Set<String> _revealed = {};
  bool _savingLogLevel = false;
  List<SchemaField> _cachedFields = const [];
  PluginConfigDraft? _cachedFieldsDraft;
  Map<String, dynamic>? _cachedFieldsSchema;
  Map<String, dynamic>? _cachedFieldsI18n;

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
        content: const Text('当前插件配置尚未保存。'),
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
      context.go(
        '/config-plugins?from=${configFromQuery(widget.from)}',
      );
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = await ref.read(apiClientProvider.future);
      if (!mounted) {
        return;
      }
      if (client == null) {
        setState(() {
          _loading = false;
          _error = '尚未配置可用的实例。';
        });
        return;
      }
      final results = await Future.wait<PluginConfigPayload>([
        client.fetchPluginConfig(widget.pluginId),
        client.fetchPluginConfigSchema(widget.pluginId),
      ]);
      final payload = results[0];
      final schema = results[1];
      if (!mounted) {
        return;
      }
      if (!payload.hasConfigurableItems) {
        setState(() {
          _loading = false;
          _empty = true;
          _capability = CapabilityStatus.empty;
          _draft = PluginConfigDraft(
            pluginName: widget.pluginId,
            originalConfig: const {},
            draftConfig: {},
            schema: schema.metadata ?? const {},
            i18n: schema.i18n ?? payload.i18n,
            logLevel: payload.logLevel,
          );
        });
        return;
      }
      final original = deepCopyConfig(payload.config!);
      setState(() {
        _draft = PluginConfigDraft(
          pluginName: widget.pluginId,
          originalConfig: original,
          draftConfig: deepCopyConfig(original),
          schema: schema.metadata ?? payload.metadata ?? const {},
          i18n: schema.i18n ?? payload.i18n,
          logLevel: payload.logLevel,
        );
        _capability = CapabilityStatus.available;
        _loading = false;
        _empty = false;
      });
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _capability = capabilityFromStatusCode(error.statusCode);
        _error = capabilityMessage(_capability, detail: error.message);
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

  Future<void> _save() async {
    final draft = _draft;
    if (draft == null || draft.saving || _empty) {
      return;
    }
    setState(() {
      draft.saving = true;
      _error = null;
      _message = null;
    });
    final savedPayload = draft.payloadForSave();
    try {
      final client = await ref.read(apiClientProvider.future);
      if (!mounted) {
        return;
      }
      if (client == null) {
        throw ApiException(message: '尚未配置可用的实例。');
      }
      final message = await client.savePluginConfig(
        pluginId: draft.pluginName,
        config: savedPayload,
      );
      await ref.read(opsControllerProvider.notifier).load(silent: true);
      if (!mounted) {
        return;
      }
      setState(() {
        draft.saving = false;
        _message = message;
        _draft = PluginConfigDraft(
          pluginName: draft.pluginName,
          originalConfig: deepCopyConfig(savedPayload),
          draftConfig: deepCopyConfig(savedPayload),
          schema: draft.schema,
          i18n: draft.i18n,
          logLevel: draft.logLevel,
        );
      });
    } on PluginReloadFailedException catch (error) {
      await ref.read(opsControllerProvider.notifier).load(silent: true);
      if (!mounted) {
        return;
      }
      setState(() {
        draft.saving = false;
        _message = '已保存但重载失败';
        _error = error.message;
        _draft = PluginConfigDraft(
          pluginName: draft.pluginName,
          originalConfig: deepCopyConfig(savedPayload),
          draftConfig: deepCopyConfig(savedPayload),
          schema: draft.schema,
          i18n: draft.i18n,
          logLevel: draft.logLevel,
          reviewState: PluginReviewState.savedReloadFailed,
        );
      });
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        draft.saving = false;
        _error = error.message;
        if (error.isForbidden) {
          _capability = CapabilityStatus.forbidden;
        } else if (error.statusCode == 404 || error.statusCode == 405) {
          _capability = CapabilityStatus.unsupported;
        }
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

  Future<void> _setLogLevel(String? level) async {
    final draft = _draft;
    if (draft == null || _savingLogLevel) {
      return;
    }
    final previous = draft.logLevel;
    setState(() {
      _savingLogLevel = true;
      draft.logLevel = level;
    });
    try {
      final client = await ref.read(apiClientProvider.future);
      if (!mounted) {
        return;
      }
      if (client == null) {
        throw ApiException(message: '尚未配置可用的实例。');
      }
      final saved = await client.updatePluginLogLevel(draft.pluginName, level);
      if (!mounted) {
        return;
      }
      setState(() {
        draft.logLevel = saved ?? level;
        _savingLogLevel = false;
      });
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        draft.logLevel = previous;
        _savingLogLevel = false;
        _error = error.message;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        draft.logLevel = previous;
        _savingLogLevel = false;
        _error = error.toString();
      });
    }
  }

  List<SchemaField> _fieldsForDraft(PluginConfigDraft? draft) {
    if (draft == null) {
      return const <SchemaField>[];
    }
    if (identical(draft, _cachedFieldsDraft) &&
        identical(draft.schema, _cachedFieldsSchema) &&
        identical(draft.i18n, _cachedFieldsI18n)) {
      return _cachedFields;
    }
    _cachedFieldsDraft = draft;
    _cachedFieldsSchema = draft.schema;
    _cachedFieldsI18n = draft.i18n;
    return _cachedFields = fieldsFromPluginMetadata(
      draft.schema,
      i18n: draft.i18n,
      config: draft.draftConfig,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final draft = _draft;
    final fields = _fieldsForDraft(draft);
    final canSave = !_empty &&
        _capability == CapabilityStatus.available &&
        draft != null &&
        !draft.saving;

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
          title: Text(
            widget.pluginId.isEmpty ? '插件配置' : widget.pluginId,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (!_empty)
              TextButton(
                onPressed: canSave ? _save : null,
                child: Text(draft?.saving == true ? '保存中' : '保存'),
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
                children: [
                  if (_error != null)
                    Text(_error!, style: TextStyle(color: colors.danger)),
                  if (_capability == CapabilityStatus.unknown)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: _load,
                        child: const Text('重试'),
                      ),
                    ),
                  if (_message != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _message!,
                        style: TextStyle(
                          color: draft?.reviewState ==
                                  PluginReviewState.savedReloadFailed
                              ? colors.warning
                              : colors.success,
                        ),
                      ),
                    ),
                  if (_empty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '此插件没有可配置项',
                        style: TextStyle(color: colors.muted),
                      ),
                    )
                  else if (draft != null) ...[
                    Text(
                      '日志级别（立即生效）',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.muted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    DropdownButton<String>(
                      isExpanded: true,
                      value: () {
                        final normalized = draft.logLevel?.toUpperCase();
                        return kPluginLogLevels.contains(normalized)
                            ? (normalized ?? '')
                            : '';
                      }(),
                      items: const [
                        DropdownMenuItem(value: '', child: Text('跟随全局')),
                        DropdownMenuItem(value: 'DEBUG', child: Text('DEBUG')),
                        DropdownMenuItem(value: 'INFO', child: Text('INFO')),
                        DropdownMenuItem(
                            value: 'WARNING', child: Text('WARNING')),
                        DropdownMenuItem(value: 'ERROR', child: Text('ERROR')),
                        DropdownMenuItem(
                            value: 'CRITICAL', child: Text('CRITICAL')),
                      ],
                      onChanged: _savingLogLevel
                          ? null
                          : (value) => _setLogLevel(
                                value == null || value.isEmpty ? null : value,
                              ),
                    ),
                    const SizedBox(height: 12),
                    SchemaForm(
                      key: ValueKey('plugin-form-${widget.pluginId}'),
                      formKey: widget.pluginId,
                      fields: fields,
                      values: {
                        for (final field in fields)
                          field.path: readPluginConfigValue(
                            draft.draftConfig,
                            field.path,
                          ),
                      },
                      revealedSecrets: _revealed,
                      readOnly: _capability != CapabilityStatus.available,
                      onToggleSecret: (path) {
                        setState(() {
                          if (!_revealed.add(path)) {
                            _revealed.remove(path);
                          }
                        });
                      },
                      onChanged: (path, value) {
                        writePluginConfigValue(draft.draftConfig, path, value);
                        draft.recomputeDirty();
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
