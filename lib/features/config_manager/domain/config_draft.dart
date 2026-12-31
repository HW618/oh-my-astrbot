import 'package:oh_my_astrbot/features/config_manager/domain/config_json.dart';

class ConfigSchemaSnapshot {
  const ConfigSchemaSnapshot({
    required this.config,
    required this.metadata,
  });

  /// Default template from GET /config-profiles/schema. Not the current profile.
  final Map<String, dynamic> config;
  final Map<String, dynamic> metadata;
}

class ConfigDraft {
  ConfigDraft({
    required this.configId,
    required this.originalConfig,
    required this.draftConfig,
    required this.editableRoot,
    required this.schema,
    this.dirtyPaths = const {},
    this.saving = false,
    this.totpRequired = false,
  });

  final String configId;
  final Map<String, dynamic> originalConfig;
  Map<String, dynamic> draftConfig;
  final Set<String> editableRoot;
  Set<String> dirtyPaths;
  final ConfigSchemaSnapshot schema;
  bool saving;
  bool totpRequired;

  bool get isDirty => dirtyPaths.isNotEmpty;

  factory ConfigDraft.fromLoaded({
    required String configId,
    required Map<String, dynamic> currentConfig,
    required ConfigSchemaSnapshot schema,
  }) {
    final original = deepCopyConfig(currentConfig);
    final draft = deepCopyConfig(currentConfig);
    final editable = collectAiGroupSelectors(schema.metadata);
    return ConfigDraft(
      configId: configId,
      originalConfig: original,
      draftConfig: draft,
      editableRoot: editable,
      schema: schema,
    );
  }

  void recomputeDirty() {
    final dirty = <String>{};
    for (final path in editableRoot) {
      if (!valuesEqualNormalized(
        readDotted(originalConfig, path),
        readDotted(draftConfig, path),
      )) {
        dirty.add(path);
      }
    }
    if (dirty.contains('agent.runtime') &&
        !valuesEqualNormalized(
          readDotted(originalConfig, 'agent.config'),
          readDotted(draftConfig, 'agent.config'),
        )) {
      dirty.add('agent.config');
    }
    dirtyPaths = dirty;
  }

  /// PUT body is the full config object. Unmodified paths (and secrets) keep
  /// their original values without injecting absent null keys.
  Map<String, dynamic> payloadForSave() {
    final payload = deepCopyConfig(originalConfig);
    final runtimeChanged = dirtyPaths.contains('agent.runtime');
    if (runtimeChanged) {
      final nextAgentConfig = readDotted(draftConfig, 'agent.config');
      if (nextAgentConfig is Map) {
        writeDotted(
          payload,
          'agent.config',
          deepCopyConfig(Map<String, dynamic>.from(nextAgentConfig)),
        );
      }
    }
    for (final path in dirtyPaths) {
      if (path == 'agent.config' ||
          path == 'agent.config.misc.follow_up_mode' ||
          (runtimeChanged && path.startsWith('agent.config.'))) {
        continue;
      }
      final next = readDotted(draftConfig, path);
      final previous = readDotted(originalConfig, path);
      if (_isSecretPath(path) &&
          looksLikeSecretPlaceholder(next) &&
          !valuesEqualNormalized(next, previous)) {
        if (hasDotted(originalConfig, path)) {
          writeDotted(payload, path, previous);
        }
        continue;
      }
      writeDotted(payload, path, next);
    }
    return payload;
  }

  bool _isSecretPath(String path) {
    final item = schemaItemFor(schema.metadata, path);
    return item != null && item['secret'] == true;
  }
}

const Set<String> kAiGroupSubgroups = {
  'agent',
  'dify_runner',
  'coze_runner',
  'dashscope_runner',
  'deerflow_runner',
  'ai',
  'persona',
  'knowledgebase',
  'websearch',
  'agent_computer_use',
  'subagents',
  'proactive_capability',
  'truncate_and_compress',
  'others',
};

Set<String> collectAiGroupSelectors(Map<String, dynamic> metadata) {
  final aiGroup = metadata['ai_group'];
  if (aiGroup is! Map) {
    return {};
  }
  final subgroups = aiGroup['metadata'];
  if (subgroups is! Map) {
    return {};
  }
  final selectors = <String>{};
  for (final entry in subgroups.entries) {
    final subgroup = entry.value;
    if (subgroup is! Map) {
      continue;
    }
    final items = subgroup['items'];
    if (items is! Map) {
      continue;
    }
    for (final key in items.keys) {
      final path = key.toString();
      if (path == 'agent.config.misc.follow_up_mode') {
        continue;
      }
      selectors.add(path);
    }
  }
  return selectors;
}

Map<String, dynamic>? schemaItemFor(Map<String, dynamic> metadata, String path) {
  final aiGroup = metadata['ai_group'];
  if (aiGroup is Map) {
    final subgroups = aiGroup['metadata'];
    if (subgroups is Map) {
      for (final subgroup in subgroups.values) {
        if (subgroup is! Map) {
          continue;
        }
        final items = subgroup['items'];
        if (items is Map && items[path] is Map) {
          return Map<String, dynamic>.from(items[path] as Map);
        }
      }
    }
  }
  return _pluginItemFor(metadata, path);
}

Map<String, dynamic>? _pluginItemFor(Map<String, dynamic> metadata, String path) {
  if (metadata[path] is Map && (metadata[path] as Map).containsKey('type')) {
    return Map<String, dynamic>.from(metadata[path] as Map);
  }
  final items = metadata['items'];
  if (items is Map && items[path] is Map) {
    return Map<String, dynamic>.from(items[path] as Map);
  }
  for (final value in metadata.values) {
    if (value is Map) {
      final nestedItems = value['items'];
      if (nestedItems is Map && nestedItems[path] is Map) {
        return Map<String, dynamic>.from(nestedItems[path] as Map);
      }
      final nested = value['config'];
      if (nested is Map && nested[path] is Map) {
        return Map<String, dynamic>.from(nested[path] as Map);
      }
    }
  }
  return null;
}

dynamic runtimeDefaultsFor(ConfigSchemaSnapshot schema, String runtime) {
  final fromMeta = _searchRuntimeDefaults(schema.metadata, runtime);
  if (fromMeta != null) {
    return fromMeta;
  }
  final agent = schema.config['agent'];
  if (agent is Map) {
    final defaults = agent['runtime_defaults'];
    if (defaults is Map && defaults[runtime] != null) {
      return defaults[runtime];
    }
  }
  return readDotted(schema.config, 'agent.config');
}

dynamic _searchRuntimeDefaults(dynamic node, String runtime) {
  if (node is! Map) {
    return null;
  }
  final direct = node['runtime_defaults'];
  if (direct is Map && direct[runtime] != null) {
    return direct[runtime];
  }
  for (final value in node.values) {
    final found = _searchRuntimeDefaults(value, runtime);
    if (found != null) {
      return found;
    }
  }
  return null;
}
