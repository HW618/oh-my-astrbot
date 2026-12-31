import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/features/config_manager/domain/config_draft.dart';
import 'package:oh_my_astrbot/features/config_manager/domain/config_json.dart';

typedef SchemaValueChanged = void Function(String path, dynamic value);

class SchemaForm extends StatelessWidget {
  const SchemaForm({
    super.key,
    required this.fields,
    required this.values,
    required this.onChanged,
    this.formKey,
    this.readOnly = false,
    this.revealedSecrets = const {},
    this.onToggleSecret,
    this.onRuntimeChange,
    this.onPickSpecial,
  });

  final List<SchemaField> fields;
  final Map<String, dynamic> values;
  final SchemaValueChanged onChanged;
  final String? formKey;
  final bool readOnly;
  final Set<String> revealedSecrets;
  final ValueChanged<String>? onToggleSecret;
  final Future<bool> Function(String nextRuntime)? onRuntimeChange;
  final Future<void> Function(SchemaField field, dynamic value)? onPickSpecial;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < fields.length; i++) ...[
          if (fields[i].group != null &&
              (i == 0 || fields[i].group != fields[i - 1].group)) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8, top: 4),
              child: Text(
                fields[i].group!,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.of(context).muted,
                ),
              ),
            ),
          ],
          _SchemaFieldTile(
            key: ValueKey('${formKey ?? ''}:${fields[i].path}'),
            field: fields[i],
            value: values[fields[i].path],
            readOnly: readOnly || fields[i].readOnly,
            revealed: revealedSecrets.contains(fields[i].path),
            onChanged: onChanged,
            onToggleSecret: onToggleSecret,
            onRuntimeChange: onRuntimeChange,
            onPickSpecial: onPickSpecial,
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class SchemaField {
  const SchemaField({
    required this.path,
    required this.label,
    this.description,
    this.type = 'string',
    this.options = const [],
    this.secret = false,
    this.readOnly = false,
    this.special,
    this.group,
  });

  final String path;
  final String label;
  final String? description;
  final String type;
  final List<String> options;
  final bool secret;
  final bool readOnly;
  final String? special;
  final String? group;
}

const _runtimeConfigPrefixes = {
  'dify': 'agent.config.dify',
  'coze': 'agent.config.coze',
  'dashscope': 'agent.config.dashscope',
  'deerflow': 'agent.config.deerflow',
};

const _runtimeRunnerSubgroups = {
  'dify_runner': 'dify',
  'coze_runner': 'coze',
  'dashscope_runner': 'dashscope',
  'deerflow_runner': 'deerflow',
};

const _aiLabelFallbacks = {
  'agent.config.compression.max_turns': '最大轮数',
  'agent.config.compression.trim_turns': '裁剪轮数',
  'agent.config.compression.overflow_strategy': '溢出策略',
};

List<SchemaField> fieldsFromAiMetadata(
  Map<String, dynamic> metadata, {
  Map<String, dynamic>? i18n,
  String? runtime,
}) {
  final aiGroup = metadata['ai_group'];
  if (aiGroup is! Map) {
    return const [];
  }
  final subgroups = aiGroup['metadata'];
  if (subgroups is! Map) {
    return const [];
  }
  final fields = <SchemaField>[];
  for (final entry in subgroups.entries) {
    final subgroup = entry.value;
    if (subgroup is! Map) {
      continue;
    }
    if (!_visibleRunnerSubgroup(entry.key.toString(), runtime)) {
      continue;
    }
    final items = subgroup['items'];
    if (items is! Map) {
      continue;
    }
    for (final itemEntry in items.entries) {
      final path = itemEntry.key.toString();
      if (path == 'agent.config.misc.follow_up_mode') {
        continue;
      }
      if (!_visibleForRuntime(path, runtime)) {
        continue;
      }
      final raw = itemEntry.value;
      if (raw is! Map) {
        continue;
      }
      fields.add(_fieldFromItem(
        path,
        Map<String, dynamic>.from(raw),
        i18n: i18n,
        group: _displayLabel(
          (subgroup['description'] ?? entry.key).toString(),
          path: 'ai_group.${entry.key}.description',
          i18n: i18n,
        ),
      ));
    }
  }
  return fields;
}

bool _visibleRunnerSubgroup(String subgroup, String? runtime) {
  final owner = _runtimeRunnerSubgroups[subgroup];
  if (owner == null) {
    return true;
  }
  final current = runtime?.trim() ?? '';
  if (current.isEmpty) {
    return true;
  }
  return current == owner;
}

bool _visibleForRuntime(String path, String? runtime) {
  final current = runtime?.trim() ?? '';
  if (current.isEmpty) {
    return true;
  }
  for (final entry in _runtimeConfigPrefixes.entries) {
    if (path.startsWith(entry.value) && current != entry.key) {
      return false;
    }
  }
  return true;
}

List<SchemaField> fieldsFromPluginMetadata(
  Map<String, dynamic>? metadata, {
  Map<String, dynamic>? i18n,
  Map<String, dynamic>? config,
}) {
  if (metadata == null) {
    return const [];
  }
  final items = <String, ({Map<String, dynamic> item, String? group})>{};
  void collect(Map map, String prefix, String? group) {
    for (final entry in map.entries) {
      final value = entry.value;
      if (value is! Map) {
        continue;
      }
      final key = entry.key.toString();
      final nested = value['items'] is Map
          ? value['items'] as Map
          : (value['config'] is Map ? value['config'] as Map : null);
      if (nested != null) {
        final nextPrefix = prefix.isEmpty ? key : '$prefix.$key';
        final nextGroup = _displayLabel(
          (value['description'] ?? key).toString(),
          path: nextPrefix,
          i18n: i18n,
        );
        collect(nested, nextPrefix, nextGroup);
        continue;
      }
      if (value.containsKey('type') ||
          value.containsKey('description') ||
          value.containsKey('_special')) {
        final path = prefix.isEmpty ? key : '$prefix.$key';
        items[path] = (
          item: Map<String, dynamic>.from(value),
          group: group,
        );
      }
    }
  }

  var root = metadata;
  const prefix = '';
  if (metadata['items'] is Map) {
    collect(metadata['items'] as Map, prefix, null);
  } else {
    if (metadata.length == 1) {
      final onlyKey = metadata.keys.first.toString();
      final only = metadata[onlyKey];
      if (only is Map &&
          (only['items'] is Map || only['config'] is Map) &&
          (config == null || !config.containsKey(onlyKey))) {
        root = Map<String, dynamic>.from(
          (only['items'] ?? only['config']) as Map,
        );
      }
    }
    collect(root, prefix, null);
  }
  return [
    for (final entry in items.entries)
      _fieldFromItem(
        entry.key,
        entry.value.item,
        i18n: i18n,
        group: entry.value.group,
      ),
  ];
}

String _displayLabel(
  String raw, {
  required String path,
  Map<String, dynamic>? i18n,
}) {
  final translated = _lookupAiFieldLabel(i18n, path) ??
      _lookupI18n(raw, i18n) ??
      _aiLabelFallbacks[path] ??
      raw;
  if (!_looksLikeI18nKey(translated)) {
    return translated;
  }
  return _aiLabelFallbacks[path] ?? _humanizePath(path);
}

String? _lookupAiFieldLabel(Map<String, dynamic>? i18n, String path) {
  if (i18n == null || path.isEmpty) {
    return null;
  }
  final group = i18n['ai_group'];
  if (group is! Map) {
    return null;
  }
  for (final subgroup in group.values) {
    if (subgroup is! Map) {
      continue;
    }
    dynamic node = subgroup;
    var matched = true;
    for (final part in path.split('.')) {
      if (node is! Map || !node.containsKey(part)) {
        matched = false;
        break;
      }
      node = node[part];
    }
    if (!matched) {
      continue;
    }
    if (node is Map) {
      final description = node['description'];
      if (description is String && description.trim().isNotEmpty) {
        return description.trim();
      }
    } else if (node is String && node.trim().isNotEmpty) {
      return node.trim();
    }
  }
  return null;
}

String? _lookupI18n(String key, Map<String, dynamic>? i18n) {
  if (i18n == null || key.isEmpty) {
    return null;
  }
  final direct = i18n[key];
  if (direct is String && direct.trim().isNotEmpty) {
    return direct;
  }
  for (final locale in const ['zh-CN', 'zh_CN', 'zh']) {
    final table = i18n[locale];
    if (table is Map && table[key] is String) {
      final value = (table[key] as String).trim();
      if (value.isNotEmpty) {
        return value;
      }
    }
  }
  return _lookupNestedI18n(i18n, key);
}

String? _lookupNestedI18n(Map<String, dynamic> i18n, String key) {
  dynamic node = i18n;
  for (final part in key.split('.')) {
    if (node is! Map || !node.containsKey(part)) {
      return null;
    }
    node = node[part];
  }
  if (node is String && node.trim().isNotEmpty) {
    return node.trim();
  }
  return null;
}

final RegExp _i18nKeyPattern = RegExp(r'^[A-Za-z0-9_.-]+$');

bool _looksLikeI18nKey(String value) {
  if (value.contains(' ') || value.contains('/')) {
    return false;
  }
  return value.contains('.') && _i18nKeyPattern.hasMatch(value);
}

String _humanizePath(String path) {
  final leaf = path.split('.').where((part) => part.isNotEmpty).last;
  return leaf.replaceAll('_', ' ');
}

SchemaField _fieldFromItem(
  String path,
  Map<String, dynamic> item, {
  String? group,
  Map<String, dynamic>? i18n,
}) {
  final type = (item['type'] ?? 'string').toString();
  final special = item['_special']?.toString();
  final options = <String>[
    for (final option in (item['options'] as List? ?? const []))
      option.toString(),
  ];
  final complex = type == 'file' ||
      type == 'dict' ||
      type == 'object' ||
      type == 'template_list' ||
      (special != null &&
          special != 'select_provider' &&
          special != 'select_providers' &&
          special != 'select_persona' &&
          special != 'agent_runtime');
  final rawLabel = (item['description'] ?? item['name'] ?? path).toString();
  final rawHint = item['hint']?.toString();
  return SchemaField(
    path: path,
    label: _displayLabel(rawLabel, path: path, i18n: i18n),
    description:
        rawHint == null ? null : _displayLabel(rawHint, path: path, i18n: i18n),
    type: type,
    options: options,
    secret: item['secret'] == true,
    readOnly: item['readonly'] == true ||
        item['invisible'] == true ||
        type == 'file' ||
        complex,
    special: special,
    group: group,
  );
}

class _SchemaFieldTile extends StatelessWidget {
  const _SchemaFieldTile({
    super.key,
    required this.field,
    required this.value,
    required this.readOnly,
    required this.revealed,
    required this.onChanged,
    this.onToggleSecret,
    this.onRuntimeChange,
    this.onPickSpecial,
  });

  final SchemaField field;
  final dynamic value;
  final bool readOnly;
  final bool revealed;
  final SchemaValueChanged onChanged;
  final ValueChanged<String>? onToggleSecret;
  final Future<bool> Function(String nextRuntime)? onRuntimeChange;
  final Future<void> Function(SchemaField field, dynamic value)? onPickSpecial;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final complexValue =
        value is Map || (value is List && value.any((item) => item is Map));
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            field.label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.ink,
            ),
          ),
          if (field.label == field.path || field.label.contains('.')) ...[
            const SizedBox(height: 2),
            Text(
              field.path,
              style: TextStyle(fontSize: 10.5, color: colors.muted),
            ),
          ],
          if (field.description != null &&
              field.description!.trim().isNotEmpty &&
              field.description!.trim() != field.label.trim()) ...[
            const SizedBox(height: 3),
            Text(
              field.description!,
              style: TextStyle(fontSize: 11, color: colors.muted, height: 1.35),
            ),
          ],
          const SizedBox(height: 8),
          if (readOnly || complexValue)
            Text(
              field.type == 'file'
                  ? '文件字段请在 Web Dashboard 编辑。'
                  : '此字段请在 Web Dashboard 编辑。',
              style: TextStyle(fontSize: 12, color: colors.muted),
            )
          else ...[
            _editor(context, colors),
            if (field.secret && revealed)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => onToggleSecret?.call(field.path),
                  child: const Text('隐藏'),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _editor(BuildContext context, AppColors colors) {
    if (field.secret && !revealed) {
      return Row(
        children: [
          Expanded(
            child: Text(
              value == null || value.toString().isEmpty ? '未设置' : '••••••••',
              style: TextStyle(color: colors.ink2),
            ),
          ),
          TextButton(
            onPressed: () => onToggleSecret?.call(field.path),
            child: const Text('查看/编辑'),
          ),
        ],
      );
    }
    if (field.type == 'bool' || field.type == 'boolean') {
      return Switch(
        value: value == true,
        onChanged: (next) => onChanged(field.path, next),
      );
    }
    if (field.special == 'select_provider' ||
        field.special == 'select_providers' ||
        field.special == 'select_persona') {
      final label = value == null || value.toString().isEmpty
          ? '未选择'
          : (value is List ? value.join(', ') : value.toString());
      return Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton(
          onPressed:
              onPickSpecial == null ? null : () => onPickSpecial!(field, value),
          child: Text(label),
        ),
      );
    }
    if (field.special == 'agent_runtime' || field.options.isNotEmpty) {
      final current = value?.toString();
      final options = field.options.isNotEmpty
          ? field.options
          : const ['astrbot', 'dify', 'coze', 'dashscope', 'deerflow'];
      final selected = options.contains(current) ? current : null;
      return DropdownButton<String>(
        isExpanded: true,
        value: selected,
        hint: const Text('未选择'),
        items: [
          for (final option in options)
            DropdownMenuItem(value: option, child: Text(option)),
        ],
        onChanged: (next) async {
          if (next == null) {
            return;
          }
          if (field.special == 'agent_runtime' && onRuntimeChange != null) {
            final accepted = await onRuntimeChange!(next);
            if (!accepted) {
              return;
            }
          }
          onChanged(field.path, next);
        },
      );
    }
    if (field.type == 'int' ||
        field.type == 'float' ||
        field.type == 'number') {
      return TextFormField(
        initialValue: value?.toString() ?? '',
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (text) {
          final trimmed = text.trim();
          if (trimmed.isEmpty) {
            onChanged(field.path, null);
            return;
          }
          if (field.type == 'int') {
            onChanged(field.path, int.tryParse(trimmed) ?? trimmed);
          } else {
            onChanged(field.path, num.tryParse(trimmed) ?? trimmed);
          }
        },
      );
    }
    if (value is List || field.type == 'list') {
      final text = value is List ? value.join('\n') : (value?.toString() ?? '');
      return TextFormField(
        initialValue: text,
        minLines: 2,
        maxLines: 6,
        onChanged: (next) => onChanged(
          field.path,
          next
              .split('\n')
              .map((line) => line.trim())
              .where((line) => line.isNotEmpty)
              .toList(),
        ),
      );
    }
    return TextFormField(
      initialValue: value?.toString() ?? '',
      minLines: field.type == 'text' ? 3 : 1,
      maxLines: field.type == 'text' ? 8 : 3,
      obscureText: field.secret && !revealed,
      onChanged: (next) => onChanged(field.path, next),
    );
  }
}

Map<String, dynamic> valuesForFields(
  Map<String, dynamic> config,
  List<SchemaField> fields,
) {
  return {
    for (final field in fields) field.path: readDotted(config, field.path),
  };
}

void applyAiField(
  ConfigDraft draft,
  String path,
  dynamic value,
) {
  writeDotted(draft.draftConfig, path, value);
  draft.recomputeDirty();
}
