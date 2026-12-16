import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:oh_my_astrbot/features/persona_manager/application/persona_catalog.dart';
import 'package:oh_my_astrbot/features/persona_manager/presentation/persona_capabilities_editor.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';

class PersonaEditorScreen extends ConsumerStatefulWidget {
  const PersonaEditorScreen({super.key, this.personaId});

  final String? personaId;

  @override
  ConsumerState<PersonaEditorScreen> createState() =>
      _PersonaEditorScreenState();
}

class _PersonaEditorScreenState extends ConsumerState<PersonaEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _idController = TextEditingController();
  final _promptController = TextEditingController();
  final _errorController = TextEditingController();
  final List<TextEditingController> _dialogControllers = [];
  List<PersonaSelectionEntry>? _tools;
  List<PersonaSelectionEntry>? _skills;
  String? _folderId;
  bool _initialized = false;
  bool _saving = false;

  bool _loadingTools = false;
  bool _loadingSkills = false;
  List<PersonaCapabilityOption>? _toolOptions;
  List<PersonaCapabilityOption>? _skillOptions;
  String? _toolsError;
  String? _skillsError;

  bool get _isEdit => widget.personaId?.isNotEmpty == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final catalog = ref.read(personaCatalogProvider);
      if (!catalog.hasPersonas && !catalog.loading) {
        ref.read(personaCatalogProvider.notifier).load();
      }
      if (!_isEdit) {
        _initializeFrom(null);
      } else {
        final persona = _findPersona(ref.read(personaCatalogProvider));
        if (persona != null) {
          _initializeFrom(persona);
        }
      }
      _loadCapabilityCatalogs();
    });
  }

  @override
  void dispose() {
    _idController.dispose();
    _promptController.dispose();
    _errorController.dispose();
    for (final controller in _dialogControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  PersonaInfo? _findPersona(PersonaCatalogState catalog) {
    final id = widget.personaId;
    if (id == null || id.isEmpty) {
      return null;
    }
    for (final persona in catalog.personas) {
      if (persona.id == id) {
        return persona;
      }
    }
    return null;
  }

  void _initializeFrom(PersonaInfo? persona) {
    if (_initialized || !mounted) {
      return;
    }
    _idController.text = persona?.id ?? '';
    _promptController.text = persona?.systemPrompt ?? '';
    _errorController.text = persona?.customErrorMessage ?? '';
    for (final controller in _dialogControllers) {
      controller.dispose();
    }
    _dialogControllers.clear();
    for (final dialog in persona?.beginDialogs ?? const <String>[]) {
      _dialogControllers.add(TextEditingController(text: dialog));
    }
    _tools = persona?.tools == null ? null : [...persona!.tools!];
    _skills = persona?.skills == null ? null : [...persona!.skills!];
    _folderId = persona?.folderId;
    _initialized = true;
    setState(() {});
  }

  Future<void> _loadCapabilityCatalogs({
    bool tools = true,
    bool skills = true,
  }) async {
    final client = await ref.read(apiClientProvider.future);
    if (!mounted) {
      return;
    }
    setState(() {
      if (tools) {
        _loadingTools = true;
        _toolsError = null;
      }
      if (skills) {
        _loadingSkills = true;
        _skillsError = null;
      }
    });
    if (client == null) {
      if (!mounted) {
        return;
      }
      setState(() {
        if (tools) {
          _loadingTools = false;
          _toolsError = '尚未配置可用的实例。';
        }
        if (skills) {
          _loadingSkills = false;
          _skillsError = '尚未配置可用的实例。';
        }
      });
      return;
    }
    final futures = <Future<void>>[];
    if (tools) {
      futures.add(
        client.fetchPersonaToolOptions().then((value) {
          if (!mounted) {
            return;
          }
          setState(() {
            _toolOptions = value;
            _loadingTools = false;
            _toolsError = null;
          });
        }).catchError((Object error) {
          if (!mounted) {
            return;
          }
          setState(() {
            _loadingTools = false;
            _toolsError = _errorText(error);
          });
        }),
      );
    }
    if (skills) {
      futures.add(
        client.fetchPersonaSkillOptions().then((value) {
          if (!mounted) {
            return;
          }
          setState(() {
            _skillOptions = value;
            _loadingSkills = false;
            _skillsError = null;
          });
        }).catchError((Object error) {
          if (!mounted) {
            return;
          }
          setState(() {
            _loadingSkills = false;
            _skillsError = _errorText(error);
          });
        }),
      );
    }
    await Future.wait(futures);
  }

  String _errorText(Object error) =>
      error is ApiException ? error.message : error.toString();

  bool get _hasOrphanDialog => _dialogControllers.length.isOdd;

  void _addDialogPair() {
    if (_hasOrphanDialog) {
      return;
    }
    setState(() {
      _dialogControllers.add(TextEditingController());
      _dialogControllers.add(TextEditingController());
    });
  }

  void _completeOrphanDialog() {
    if (!_hasOrphanDialog) {
      return;
    }
    setState(() {
      _dialogControllers.add(TextEditingController());
    });
  }

  void _removeDialogPair(int pairIndex) {
    final index = pairIndex * 2;
    if (index < 0 || index >= _dialogControllers.length) {
      return;
    }
    setState(() {
      final first = _dialogControllers.removeAt(index);
      first.dispose();
      if (index < _dialogControllers.length) {
        final second = _dialogControllers.removeAt(index);
        second.dispose();
      }
    });
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/personas');
    }
  }

  Future<void> _save() async {
    if (_saving) {
      return;
    }
    if (!ref.read(personaCatalogProvider).canWrite) {
      showAppSnack(context, '当前实例未开放人格写入能力。', error: true);
      return;
    }
    FocusScope.of(context).unfocus();
    if (_hasOrphanDialog) {
      showAppSnack(context, '预设对话数量为奇数，请补全或移除缺少助手回复的消息。', error: true);
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final dialogs = [
      for (final controller in _dialogControllers) controller.text
    ];
    final errorText = _errorController.text.trim();
    final draft = PersonaDraft(
      personaId: _idController.text.trim(),
      systemPrompt: _promptController.text.trim(),
      beginDialogs: dialogs,
      tools: _tools == null
          ? null
          : List<PersonaSelectionEntry>.unmodifiable(_tools!),
      skills: _skills == null
          ? null
          : List<PersonaSelectionEntry>.unmodifiable(_skills!),
      customErrorMessage: errorText.isEmpty ? null : errorText,
      folderId: _folderId,
    );
    setState(() => _saving = true);
    try {
      final catalog = ref.read(personaCatalogProvider.notifier);
      if (_isEdit) {
        await catalog.updatePersona(draft);
        if (!mounted) {
          return;
        }
        showAppSnack(context, '人格已更新');
      } else {
        await catalog.createPersona(draft);
        if (!mounted) {
          return;
        }
        showAppSnack(context, '人格已创建');
      }
      if (!mounted) {
        return;
      }
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/personas');
      }
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _saving = false);
      showAppSnack(context, error.message, error: true);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _saving = false);
      showAppSnack(context, error.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final catalog = ref.watch(personaCatalogProvider);
    final editPersona = _isEdit ? _findPersona(catalog) : null;

    if (!catalog.canWrite) {
      final blockedMessage = catalog.isReadOnly
          ? '当前实例未开放创建、编辑或删除人格的接口。'
          : '尚未确认当前实例是否开放人格写入能力，暂时不能创建或编辑人格。';
      return Scaffold(
        backgroundColor: colors.bg,
        appBar: _buildAppBar(context, colors),
        body: Center(
          child: catalog.loading
              ? CircularProgressIndicator(strokeWidth: 2, color: colors.accent)
              : Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 40,
                        color: colors.subtle,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        blockedMessage,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: colors.muted),
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton(
                        key: const ValueKey('persona-editor-blocked-back'),
                        onPressed: _back,
                        child: const Text('返回列表'),
                      ),
                    ],
                  ),
                ),
        ),
      );
    }

    if (_isEdit && !_initialized) {
      if (editPersona != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_initialized) {
            _initializeFrom(editPersona);
          }
        });
      }
      if (editPersona == null) {
        return Scaffold(
          backgroundColor: colors.bg,
          appBar: _buildAppBar(context, colors),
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
                        const SizedBox(height: 12),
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
                        const SizedBox(height: 16),
                        OutlinedButton(
                          onPressed: _back,
                          child: const Text('返回列表'),
                        ),
                      ],
                    ),
                  ),
          ),
        );
      }
      return Scaffold(
        backgroundColor: colors.bg,
        appBar: _buildAppBar(context, colors),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final pairCount = (_dialogControllers.length + 1) ~/ 2;
    return Scaffold(
      backgroundColor: colors.bg,
      appBar: _buildAppBar(context, colors),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionLabel(label: '基础信息'),
              TextFormField(
                key: const ValueKey('persona-id-field'),
                controller: _idController,
                enabled: !_isEdit && !_saving,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: '人格 ID',
                  hintText: '例如 reviewer',
                  helperText: '创建后不可修改，将作为人格的唯一标识。',
                ),
                validator: (value) {
                  final text = (value ?? '').trim();
                  if (text.isEmpty) {
                    return '请输入人格 ID';
                  }
                  if (!_isEdit) {
                    final exists = ref
                        .read(personaCatalogProvider)
                        .personas
                        .any((persona) => persona.id == text);
                    if (exists) {
                      return '人格 ID 已存在';
                    }
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                key: const ValueKey('persona-prompt-field'),
                controller: _promptController,
                enabled: !_saving,
                minLines: 6,
                maxLines: null,
                decoration: const InputDecoration(
                  labelText: '系统提示词',
                  hintText: '描述人格的设定与行为方式',
                  alignLabelWithHint: true,
                ),
                validator: (value) {
                  final text = (value ?? '').trim();
                  if (text.isEmpty) {
                    return '请输入系统提示词';
                  }
                  if (text.length < 10) {
                    return '系统提示词至少需要 10 个字符';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                key: const ValueKey('persona-error-field'),
                controller: _errorController,
                enabled: !_saving,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: '自定义报错消息（可选）',
                  hintText: '模型调用失败时返回给用户的消息',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 22),
              SectionLabel(
                label: '预设对话',
                trailing: Text(
                  '$pairCount 组',
                  style: TextStyle(fontSize: 10.5, color: colors.accent),
                ),
              ),
              if (pairCount == 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    '可添加用户与助手的开场对话，按顺序成对出现。',
                    style: TextStyle(fontSize: 12, color: colors.muted),
                  ),
                ),
              for (var pair = 0; pair < pairCount; pair++)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '第 ${pair + 1} 组对话',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.muted,
                              ),
                            ),
                          ),
                          IconButton(
                            key: ValueKey('remove-dialog-$pair'),
                            tooltip: '移除这组对话',
                            visualDensity: VisualDensity.compact,
                            onPressed:
                                _saving ? null : () => _removeDialogPair(pair),
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 19,
                              color: colors.muted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        key: ValueKey('dialog-user-$pair'),
                        controller: _dialogControllers[pair * 2],
                        enabled: !_saving,
                        minLines: 2,
                        maxLines: 4,
                        decoration: const InputDecoration(labelText: '用户消息'),
                        validator: (value) =>
                            (value ?? '').trim().isEmpty ? '请输入用户消息' : null,
                      ),
                      const SizedBox(height: 10),
                      if (pair * 2 + 1 < _dialogControllers.length)
                        TextFormField(
                          key: ValueKey('dialog-assistant-$pair'),
                          controller: _dialogControllers[pair * 2 + 1],
                          enabled: !_saving,
                          minLines: 2,
                          maxLines: 4,
                          decoration: const InputDecoration(labelText: '助手消息'),
                          validator: (value) =>
                              (value ?? '').trim().isEmpty ? '请输入助手消息' : null,
                        )
                      else
                        Container(
                          key: ValueKey('dialog-orphan-$pair'),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: colors.warning.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: colors.warning.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '这条用户消息缺少对应的助手回复。',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.warning,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '请补全或移除后再保存。',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: colors.muted,
                                ),
                              ),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton(
                                  key: ValueKey('complete-orphan-$pair'),
                                  onPressed:
                                      _saving ? null : _completeOrphanDialog,
                                  child: const Text('补全助手回复'),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const ValueKey('add-dialog-pair'),
                  onPressed:
                      _saving || _hasOrphanDialog ? null : _addDialogPair,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('添加一组预设对话'),
                ),
              ),
              const SizedBox(height: 22),
              const SectionLabel(label: '人格能力'),
              PersonaCapabilitiesEditor(
                tools: _tools,
                skills: _skills,
                toolOptions: _toolOptions,
                skillOptions: _skillOptions,
                loadingTools: _loadingTools,
                loadingSkills: _loadingSkills,
                toolsError: _toolsError,
                skillsError: _skillsError,
                onRetryTools: () => _loadCapabilityCatalogs(
                  tools: true,
                  skills: false,
                ),
                onRetrySkills: () => _loadCapabilityCatalogs(
                  tools: false,
                  skills: true,
                ),
                onToolsChanged: (value) => setState(() => _tools = value),
                onSkillsChanged: (value) => setState(() => _skills = value),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: FilledButton(
            key: const ValueKey('persona-save-button'),
            onPressed: _saving ? null : _save,
            child: Text(
              _saving ? '保存中…' : (_isEdit ? '保存修改' : '创建人格'),
            ),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context, AppColors colors) {
    return AppBar(
      leading: IconButton(
        onPressed: _saving ? null : _back,
        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
      ),
      title: Text(_isEdit ? '编辑人格' : '创建人格'),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: colors.line),
      ),
    );
  }
}
