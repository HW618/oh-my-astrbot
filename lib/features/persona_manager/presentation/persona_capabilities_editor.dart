import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';

enum PersonaCapabilityField { tools, skills }

/// Draft editor for a persona's tools and skills selections.
///
/// The wire contract distinguishes `null` (all available), `[]` (none), legacy
/// name strings, and source-qualified selection groups. This widget preserves
/// all four shapes and mirrors the dashboard's selection semantics.
class PersonaCapabilitiesEditor extends StatelessWidget {
  const PersonaCapabilitiesEditor({
    super.key,
    required this.tools,
    required this.skills,
    required this.toolOptions,
    required this.skillOptions,
    required this.loadingTools,
    required this.loadingSkills,
    required this.toolsError,
    required this.skillsError,
    required this.onRetryTools,
    required this.onRetrySkills,
    required this.onToolsChanged,
    required this.onSkillsChanged,
  });

  final List<PersonaSelectionEntry>? tools;
  final List<PersonaSelectionEntry>? skills;
  final List<PersonaCapabilityOption>? toolOptions;
  final List<PersonaCapabilityOption>? skillOptions;
  final bool loadingTools;
  final bool loadingSkills;
  final String? toolsError;
  final String? skillsError;
  final VoidCallback onRetryTools;
  final VoidCallback onRetrySkills;
  final ValueChanged<List<PersonaSelectionEntry>?> onToolsChanged;
  final ValueChanged<List<PersonaSelectionEntry>?> onSkillsChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CapabilitySection(
          field: PersonaCapabilityField.tools,
          value: tools,
          options: toolOptions,
          loading: loadingTools,
          error: toolsError,
          onRetry: onRetryTools,
          onChanged: onToolsChanged,
        ),
        const SizedBox(height: 18),
        _CapabilitySection(
          field: PersonaCapabilityField.skills,
          value: skills,
          options: skillOptions,
          loading: loadingSkills,
          error: skillsError,
          onRetry: onRetrySkills,
          onChanged: onSkillsChanged,
        ),
      ],
    );
  }
}

class _CapabilitySection extends StatefulWidget {
  const _CapabilitySection({
    required this.field,
    required this.value,
    required this.options,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.onChanged,
  });

  final PersonaCapabilityField field;
  final List<PersonaSelectionEntry>? value;
  final List<PersonaCapabilityOption>? options;
  final bool loading;
  final String? error;
  final VoidCallback onRetry;
  final ValueChanged<List<PersonaSelectionEntry>?> onChanged;

  @override
  State<_CapabilitySection> createState() => _CapabilitySectionState();
}

class _CapabilitySectionState extends State<_CapabilitySection> {
  bool _editingPartial = false;
  final List<_UnavailableRow> _removed = [];

  bool get _isTools => widget.field == PersonaCapabilityField.tools;
  String get _fieldKey => _isTools ? 'tools' : 'skills';
  List<PersonaCapabilityOption> get _options =>
      widget.options ?? const <PersonaCapabilityOption>[];
  bool get _catalogReady => widget.options != null && !widget.loading;

  String get _mode {
    final value = widget.value;
    if (value == null) {
      return 'all';
    }
    return value.isNotEmpty || _editingPartial || _removed.isNotEmpty
        ? 'partial'
        : 'none';
  }

  List<PersonaCapabilityOption> _matches(String legacyName) => [
        for (final option in _options)
          if (option.legacyName == legacyName) option,
      ];

  List<PersonaCapabilityOption> _defaultOptions() {
    final available = [
      for (final option in _options)
        if (option.active) option,
    ];
    if (!_isTools) {
      return available;
    }
    final winners = <String, PersonaCapabilityOption>{};
    for (final option in available) {
      winners[option.legacyName] = option;
    }
    return winners.values.toList();
  }

  bool _isSelected(
    PersonaCapabilityOption item, [
    List<PersonaSelectionEntry>? value,
  ]) {
    final selection = value ?? widget.value;
    if (selection == null) {
      return item.active &&
          _defaultOptions().any((candidate) => candidate.key == item.key);
    }
    for (final entry in selection) {
      if (entry.isLegacy) {
        if (entry.legacyName == item.legacyName &&
            _matches(item.legacyName).length == 1) {
          return true;
        }
      } else if (_sameSource(entry, item)) {
        if (entry.items == null) {
          if (item.active) {
            return true;
          }
        } else if (entry.items!.contains(item.name)) {
          return true;
        }
      }
    }
    return false;
  }

  bool _sameSource(
    PersonaSelectionEntry entry,
    PersonaCapabilityOption item,
  ) =>
      entry.kind == item.kind &&
      entry.source == item.source &&
      entry.sourceId == item.sourceId;

  bool _optionMatchesEntry(
    PersonaCapabilityOption item,
    PersonaSelectionEntry entry,
  ) =>
      entry.isGroup &&
      entry.kind == item.kind &&
      entry.source == item.source &&
      entry.sourceId == item.sourceId;

  bool _entrySameSource(
    PersonaSelectionEntry entry,
    String? kind,
    String? source,
    String? sourceId,
  ) =>
      entry.isGroup &&
      entry.kind == kind &&
      entry.source == source &&
      entry.sourceId == sourceId;

  String? _conflict(List<PersonaSelectionEntry>? selection) {
    if (!_isTools || selection == null) {
      return null;
    }
    final seen = <String, String>{};
    for (final item in _options) {
      if (!_isSelected(item, selection)) {
        continue;
      }
      final previous = seen[item.legacyName];
      if (previous != null && previous != item.key) {
        return item.legacyName;
      }
      seen[item.legacyName] = item.key;
    }
    return null;
  }

  bool _applyValue(List<PersonaSelectionEntry>? next) {
    final conflict = _conflict(next);
    if (conflict != null) {
      showAppSnack(
        context,
        '同一时间只能选择一个名为 $conflict 的工具。',
        error: true,
      );
      return false;
    }
    widget.onChanged(next);
    return true;
  }

  void _addItem(
    List<PersonaSelectionEntry> value,
    PersonaCapabilityOption item,
  ) {
    final index = value.indexWhere(
      (entry) => entry.isGroup && _sameSource(entry, item),
    );
    if (index == -1) {
      value.add(
        PersonaSelectionEntry.group(
          kind: item.kind,
          source: item.source,
          sourceId: item.sourceId,
          items: [item.name],
        ),
      );
    } else if (value[index].items != null &&
        !value[index].items!.contains(item.name)) {
      value[index] = value[index].copyWithItems([
        ...value[index].items!,
        item.name,
      ]);
    }
  }

  List<PersonaSelectionEntry> _removeItemValue(
    List<PersonaSelectionEntry> value, {
    required String? kind,
    required String? source,
    required String? sourceId,
    required String name,
  }) {
    final result = <PersonaSelectionEntry>[];
    for (final entry in value) {
      if (entry.isLegacy || !_entrySameSource(entry, kind, source, sourceId)) {
        result.add(entry);
        continue;
      }
      final names = entry.items ??
          [
            for (final candidate in _options)
              if (_optionMatchesEntry(candidate, entry) && candidate.active)
                candidate.name,
          ];
      final items = [
        for (final candidate in names)
          if (candidate != name) candidate,
      ];
      if (items.isNotEmpty) {
        result.add(entry.copyWithItems(items));
      }
    }
    return result;
  }

  List<PersonaSelectionEntry> _editableSelection() {
    final value = [...?widget.value];
    if (widget.value == null) {
      for (final item in _defaultOptions()) {
        _addItem(value, item);
      }
    }
    return value;
  }

  List<PersonaSelectionEntry> _replaceSource(
    _CapabilityGroup group,
    List<String>? items,
  ) {
    final target = group.items.first;
    final value = _editableSelection().where((entry) {
      if (entry.isLegacy) {
        return !group.items.any(
          (item) =>
              item.legacyName == entry.legacyName &&
              _matches(item.legacyName).length == 1,
        );
      }
      return !_entrySameSource(
        entry,
        target.kind,
        target.source,
        target.sourceId,
      );
    }).toList();
    if (items == null || items.isNotEmpty) {
      value.add(
        PersonaSelectionEntry.group(
          kind: target.kind,
          source: target.source,
          sourceId: target.sourceId,
          items: items == null ? null : List<String>.unmodifiable(items),
        ),
      );
    }
    return value;
  }

  void _setMode(String mode) {
    if (mode == _mode) {
      return;
    }
    if (mode == 'partial') {
      if (widget.value == null) {
        if (!_catalogReady) {
          return;
        }
        if (!_applyValue(_editableSelection())) {
          return;
        }
      }
      setState(() => _editingPartial = true);
      return;
    }
    final next = mode == 'all' ? null : const <PersonaSelectionEntry>[];
    if (!_applyValue(next)) {
      return;
    }
    setState(() {
      _editingPartial = false;
      _removed.clear();
    });
  }

  List<_CapabilityGroup> get _groups {
    final map = <String, _CapabilityGroup>{};
    final order = <String>[];
    for (final item in _options) {
      final individual = !_isTools && item.source != 'plugin';
      final key =
          individual ? item.key : '${item.source}|${item.sourceId ?? ''}';
      if (!map.containsKey(key)) {
        order.add(key);
        map[key] = _CapabilityGroup(
          key: key,
          name: individual ? item.name : item.label,
          items: [item],
          individual: individual,
          description: individual ? item.description : null,
          badge: _sourceLabel(item.source),
        );
      } else {
        map[key]!.items.add(item);
      }
    }
    return [for (final key in order) map[key]!];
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

  bool _groupSelected(_CapabilityGroup group) {
    final eligible = group.eligible;
    return eligible.isNotEmpty && eligible.every(_isSelected);
  }

  void _toggleGroup(_CapabilityGroup group) {
    if (group.eligible.isEmpty) {
      return;
    }
    if (!group.individual) {
      final next = _replaceSource(
        group,
        _groupSelected(group) ? const <String>[] : null,
      );
      _applyValue(next);
      return;
    }
    final item = group.eligible.first;
    var value = _editableSelection();
    if (_groupSelected(group)) {
      value = _removeItemValue(
        value,
        kind: item.kind,
        source: item.source,
        sourceId: item.sourceId,
        name: item.name,
      );
      if (_matches(item.legacyName).length == 1) {
        value = [
          for (final entry in value)
            if (!(entry.isLegacy && entry.legacyName == item.legacyName)) entry,
        ];
      }
    } else {
      _addItem(value, item);
    }
    _applyValue(value);
  }

  Future<void> _configureGroup(_CapabilityGroup group) async {
    final savedEntries = [
      for (final entry in widget.value ?? const <PersonaSelectionEntry>[])
        if (entry.isGroup &&
            _entrySameSource(
              entry,
              group.items.first.kind,
              group.items.first.source,
              group.items.first.sourceId,
            ))
          entry,
    ];
    final saved = savedEntries.isEmpty ? null : savedEntries.first;
    final selectedKeys = {
      for (final item in group.items)
        if (_isSelected(item)) item.key,
    };
    final initialMode = saved?.items == null && saved != null
        ? 'all'
        : (selectedKeys.isNotEmpty || (saved?.items?.isNotEmpty ?? false))
            ? 'partial'
            : 'none';
    final unlistedItems = [
      for (final name in saved?.items ?? const <String>[])
        if (!group.items.any((item) => item.name == name)) name,
    ];
    final result = await showDialog<_GroupDialogResult>(
      context: context,
      builder: (_) => _GroupSelectionDialog(
        group: group,
        initialMode: initialMode,
        initialKeys: selectedKeys,
        unlistedItems: unlistedItems,
      ),
    );
    if (result == null) {
      return;
    }
    _applyValue(_replaceSource(group, result.items));
  }

  List<_UnavailableRow> _unavailableRows() {
    final selection = widget.value;
    if (selection == null || widget.options == null) {
      return const [];
    }
    final rows = <_UnavailableRow>[];
    final seenIds = <String>{};
    void add(_UnavailableRow row) {
      if (seenIds.add(row.id)) {
        rows.add(row);
      }
    }

    for (final entry in selection) {
      if (entry.isLegacy) {
        final name = entry.legacyName!;
        final candidates = _matches(name);
        if (candidates.length == 1 && candidates.first.active) {
          continue;
        }
        add(
          _UnavailableRow(
            id: 'legacy:$name',
            kind: _UnavailableKind.legacy,
            label: name,
            legacyName: name,
          ),
        );
        continue;
      }
      if (entry.items == null) {
        final members = [
          for (final item in _options)
            if (_sameSource(entry, item)) item,
        ];
        if (members.any((item) => item.active)) {
          continue;
        }
        final label = [
          members.isNotEmpty
              ? members.first.label
              : (entry.sourceId ?? _sourceLabel(entry.source)),
          '全部可用项',
        ].join(' / ');
        add(
          _UnavailableRow(
            id: 'groupAll:${entry.kind}|${entry.source}|${entry.sourceId ?? ''}',
            kind: _UnavailableKind.groupAll,
            label: label,
            group: entry,
          ),
        );
        continue;
      }
      for (final name in entry.items!) {
        final available = _options.any(
          (item) =>
              _optionMatchesEntry(item, entry) &&
              item.name == name &&
              item.active,
        );
        if (available) {
          continue;
        }
        PersonaCapabilityOption? source;
        for (final item in _options) {
          if (_optionMatchesEntry(item, entry)) {
            source = item;
            break;
          }
        }
        final label = [
          source?.label ?? entry.sourceId ?? entry.source ?? '',
          name,
        ].join(' / ');
        add(
          _UnavailableRow(
            id: 'groupItem:${entry.kind}|${entry.source}|${entry.sourceId ?? ''}|$name',
            kind: _UnavailableKind.groupItem,
            label: label,
            kindName: entry.kind,
            source: entry.source,
            sourceId: entry.sourceId,
            itemName: name,
          ),
        );
      }
    }
    return rows;
  }

  void _removeUnavailable(_UnavailableRow row) {
    final value = [...?widget.value];
    List<PersonaSelectionEntry>? next;
    switch (row.kind) {
      case _UnavailableKind.legacy:
        next = [
          for (final entry in value)
            if (!(entry.isLegacy && entry.legacyName == row.legacyName)) entry,
        ];
      case _UnavailableKind.groupAll:
        final group = row.group!;
        next = [
          for (final entry in value)
            if (!_entrySameSource(
              entry,
              group.kind,
              group.source,
              group.sourceId,
            ))
              entry,
        ];
      case _UnavailableKind.groupItem:
        next = _removeItemValue(
          value,
          kind: row.kindName,
          source: row.source,
          sourceId: row.sourceId,
          name: row.itemName!,
        );
    }
    if (!_applyValue(next)) {
      return;
    }
    setState(() {
      _editingPartial = true;
      _removed.add(row);
    });
  }

  void _undoUnavailable(_UnavailableRow row) {
    final value = [...?widget.value];
    switch (row.kind) {
      case _UnavailableKind.legacy:
        if (!value.any(
          (entry) => entry.isLegacy && entry.legacyName == row.legacyName,
        )) {
          value.add(PersonaSelectionEntry.legacy(row.legacyName!));
        }
      case _UnavailableKind.groupAll:
        final group = row.group!;
        value.removeWhere(
          (entry) => _entrySameSource(
            entry,
            group.kind,
            group.source,
            group.sourceId,
          ),
        );
        value.add(group);
      case _UnavailableKind.groupItem:
        final index = value.indexWhere(
          (entry) => _entrySameSource(
            entry,
            row.kindName,
            row.source,
            row.sourceId,
          ),
        );
        if (index == -1) {
          value.add(
            PersonaSelectionEntry.group(
              kind: row.kindName!,
              source: row.source!,
              sourceId: row.sourceId,
              items: [row.itemName!],
            ),
          );
        } else if (value[index].items != null &&
            !value[index].items!.contains(row.itemName)) {
          value[index] = value[index].copyWithItems([
            ...value[index].items!,
            row.itemName!,
          ]);
        }
    }
    if (!_applyValue(value)) {
      return;
    }
    setState(() => _removed.removeWhere((item) => item.id == row.id));
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final title = _isTools ? '工具与连接器' : 'Skills';
    final hint = _isTools ? '选择该人格可用的插件工具与 MCP 工具。' : '选择该人格可用的本地技能与插件技能。';
    final mode = _mode;
    final partialDisabled = widget.value == null && !_catalogReady;
    final unavailableRows = _unavailableRows();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: colors.ink,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          hint,
          style: TextStyle(fontSize: 11.5, height: 1.4, color: colors.muted),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _modeChip('all', '全部', mode, false),
            _modeChip('partial', '部分', mode, partialDisabled),
            _modeChip('none', '不使用', mode, false),
          ],
        ),
        if (mode == 'partial') ...[
          const SizedBox(height: 10),
          if (widget.loading && widget.options == null)
            _statusBox(
              context,
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '正在加载可选能力…',
                    style: TextStyle(fontSize: 12, color: colors.muted),
                  ),
                ],
              ),
            )
          else if (widget.error != null && widget.options == null)
            _statusBox(
              context,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.error!,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.danger,
                        height: 1.4,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onRetry,
                    child: const Text('重试'),
                  ),
                ],
              ),
            )
          else ...[
            if (_groups.isEmpty)
              _statusBox(
                context,
                child: Text(
                  _isTools ? '暂无可用的工具' : '暂无可用的技能',
                  style: TextStyle(fontSize: 12, color: colors.muted),
                ),
              )
            else
              Material(
                color: colors.surface,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: colors.line),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < _groups.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: colors.line),
                      _buildGroupRow(context, _groups[i]),
                    ],
                  ],
                ),
              ),
            if (widget.options != null &&
                !widget.loading &&
                (unavailableRows.isNotEmpty || _removed.isNotEmpty)) ...[
              const SizedBox(height: 8),
              _statusBox(
                context,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _isTools ? '已选但当前不可用的工具' : '已选但当前不可用的技能',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colors.muted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    for (final row in unavailableRows)
                      _buildUnavailableRow(context, row, removed: false),
                    for (final row in _removed)
                      _buildUnavailableRow(context, row, removed: true),
                  ],
                ),
              ),
            ],
          ],
        ],
      ],
    );
  }

  Widget _modeChip(
    String value,
    String label,
    String current,
    bool disabled,
  ) {
    return ChoiceChip(
      key: ValueKey('$_fieldKey-mode-$value'),
      label: Text(label),
      selected: current == value,
      onSelected: disabled ? null : (_) => _setMode(value),
    );
  }

  Widget _statusBox(BuildContext context, {required Widget child}) {
    final colors = AppColors.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.line),
      ),
      child: child,
    );
  }

  Widget _buildGroupRow(BuildContext context, _CapabilityGroup group) {
    final colors = AppColors.of(context);
    final eligible = group.eligible;
    final selectedCount = eligible.where((item) => _isSelected(item)).length;
    final selected = eligible.isNotEmpty && selectedCount == eligible.length;
    final indeterminate = selectedCount > 0 && selectedCount < eligible.length;
    final disabled = eligible.isEmpty;
    final configurable = !group.individual && eligible.isNotEmpty;
    final subtitle = group.individual
        ? (group.description?.trim().isNotEmpty == true
            ? group.description!.trim()
            : null)
        : '$selectedCount/${eligible.length} 个${_isTools ? '工具' : '技能'}已选';
    final showBadge = !group.individual || (group.badge.isNotEmpty);
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(left: 4, right: 8),
      enabled: !disabled,
      onTap: disabled ? null : () => _toggleGroup(group),
      leading: Checkbox(
        value: selected ? true : (indeterminate ? null : false),
        tristate: true,
        onChanged: disabled ? null : (_) => _toggleGroup(group),
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              group.name,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: disabled ? colors.subtle : colors.ink,
              ),
            ),
          ),
          if (showBadge && group.badge.isNotEmpty) ...[
            const SizedBox(width: 6),
            _badge(context, group.badge),
          ],
          if (disabled) ...[
            const SizedBox(width: 6),
            _badge(context, '未启用', warning: true),
          ],
        ],
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: colors.muted),
            ),
      trailing: configurable
          ? IconButton(
              tooltip: _isTools ? '配置工具' : '配置技能',
              visualDensity: VisualDensity.compact,
              onPressed: () => _configureGroup(group),
              icon: Icon(
                Icons.settings_outlined,
                size: 19,
                color: colors.muted,
              ),
            )
          : null,
    );
  }

  Widget _badge(
    BuildContext context,
    String label, {
    bool warning = false,
  }) {
    final colors = AppColors.of(context);
    return AppPill(
      label: label,
      compact: true,
      color: warning ? colors.warning : colors.accentDeep,
      background: warning ? colors.warningSoft : colors.accentSoft,
    );
  }

  Widget _buildUnavailableRow(
    BuildContext context,
    _UnavailableRow row, {
    required bool removed,
  }) {
    final colors = AppColors.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            row.label,
            style: TextStyle(
              fontSize: 12,
              color: removed ? colors.subtle : colors.muted,
              decoration: removed ? TextDecoration.lineThrough : null,
            ),
          ),
        ),
        TextButton(
          onPressed: () =>
              removed ? _undoUnavailable(row) : _removeUnavailable(row),
          child: Text(removed ? '撤销' : '移除'),
        ),
      ],
    );
  }
}

class _CapabilityGroup {
  _CapabilityGroup({
    required this.key,
    required this.name,
    required this.items,
    required this.individual,
    this.description,
    required this.badge,
  });

  final String key;
  final String name;
  final List<PersonaCapabilityOption> items;
  final bool individual;
  final String? description;
  final String badge;

  List<PersonaCapabilityOption> get eligible => [
        for (final item in items)
          if (item.active) item,
      ];
}

enum _UnavailableKind { legacy, groupAll, groupItem }

class _UnavailableRow {
  const _UnavailableRow({
    required this.id,
    required this.kind,
    required this.label,
    this.legacyName,
    this.group,
    this.kindName,
    this.source,
    this.sourceId,
    this.itemName,
  });

  final String id;
  final _UnavailableKind kind;
  final String label;
  final String? legacyName;
  final PersonaSelectionEntry? group;
  final String? kindName;
  final String? source;
  final String? sourceId;
  final String? itemName;
}

class _GroupDialogResult {
  const _GroupDialogResult(this.items);

  final List<String>? items;
}

class _GroupSelectionDialog extends StatefulWidget {
  const _GroupSelectionDialog({
    required this.group,
    required this.initialMode,
    required this.initialKeys,
    required this.unlistedItems,
  });

  final _CapabilityGroup group;
  final String initialMode;
  final Set<String> initialKeys;
  final List<String> unlistedItems;

  @override
  State<_GroupSelectionDialog> createState() => _GroupSelectionDialogState();
}

class _GroupSelectionDialogState extends State<_GroupSelectionDialog> {
  late String _mode;
  late Set<String> _keys;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _keys = {...widget.initialKeys};
  }

  void _save() {
    if (_mode == widget.initialMode && !_changed) {
      Navigator.of(context).pop();
      return;
    }
    if (_mode == 'all') {
      Navigator.of(context).pop(const _GroupDialogResult(null));
      return;
    }
    if (_mode == 'none') {
      Navigator.of(context).pop(const _GroupDialogResult(<String>[]));
      return;
    }
    final names = <String>[];
    for (final item in widget.group.items) {
      if (_keys.contains(item.key) && !names.contains(item.name)) {
        names.add(item.name);
      }
    }
    for (final name in widget.unlistedItems) {
      if (!names.contains(name)) {
        names.add(name);
      }
    }
    Navigator.of(context).pop(_GroupDialogResult(names));
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AlertDialog(
      title: Text(widget.group.name),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final entry in const {
                    'all': '全部',
                    'partial': '部分',
                    'none': '不使用',
                  }.entries)
                    ChoiceChip(
                      key: ValueKey('group-mode-${entry.key}'),
                      label: Text(entry.value),
                      selected: _mode == entry.key,
                      onSelected: (_) => setState(() {
                        _mode = entry.key;
                        _changed = true;
                      }),
                    ),
                ],
              ),
              if (_mode == 'partial') ...[
                const SizedBox(height: 10),
                for (final item in widget.group.items)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _keys.contains(item.key),
                    onChanged: item.active
                        ? (checked) => setState(() {
                              _changed = true;
                              if (checked == true) {
                                _keys = {..._keys, item.key};
                              } else {
                                _keys = {..._keys}..remove(item.key);
                              }
                            })
                        : null,
                    title: Text(
                      item.name,
                      style: TextStyle(
                        fontSize: 13,
                        color: item.active ? colors.ink : colors.subtle,
                      ),
                    ),
                    subtitle: item.active
                        ? (item.description?.trim().isNotEmpty == true
                            ? Text(
                                item.description!.trim(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: colors.muted,
                                ),
                              )
                            : null)
                        : Text(
                            '未启用',
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.warning,
                            ),
                          ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
