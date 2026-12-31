import 'package:oh_my_astrbot/features/config_manager/domain/config_json.dart';

enum PluginReviewState { edit, savedReloadFailed }

class PluginConfigDraft {
  PluginConfigDraft({
    required this.pluginName,
    required this.originalConfig,
    required this.draftConfig,
    required this.schema,
    this.i18n,
    this.dirtyPaths = const {},
    this.saving = false,
    this.reviewState = PluginReviewState.edit,
    this.logLevel,
  });

  /// PluginInfo.apiHandle, never display_name.
  final String pluginName;
  final Map<String, dynamic> originalConfig;
  Map<String, dynamic> draftConfig;
  final Map<String, dynamic> schema;
  final Map<String, dynamic>? i18n;
  Set<String> dirtyPaths;
  bool saving;
  PluginReviewState reviewState;
  String? logLevel;

  bool get isDirty => dirtyPaths.isNotEmpty;

  void recomputeDirty() {
    final dirty = <String>{};
    final keys = <String>{
      ...originalConfig.keys,
      ...draftConfig.keys,
    };
    for (final key in keys) {
      if (!valuesEqualNormalized(originalConfig[key], draftConfig[key])) {
        dirty.add(key);
      }
    }
    dirtyPaths = dirty;
  }

  Map<String, dynamic> payloadForSave() {
    final payload = deepCopyConfig(draftConfig);
    _restoreSecrets(payload, originalConfig, schema);
    return payload;
  }

  void _restoreSecrets(
    Map<String, dynamic> payload,
    Map<String, dynamic> original,
    Map schema,
  ) {
    for (final key in {...payload.keys, ...original.keys}) {
      final next = payload[key];
      final previous = original[key];
      if (next is Map && previous is Map) {
        final nestedPayload = Map<String, dynamic>.from(next);
        _restoreSecrets(
          nestedPayload,
          Map<String, dynamic>.from(previous),
          schema,
        );
        payload[key] = nestedPayload;
        continue;
      }
      final item = _item(key.toString());
      if (item != null &&
          item['secret'] == true &&
          looksLikeSecretPlaceholder(next) &&
          !valuesEqualNormalized(next, previous)) {
        payload[key] = previous;
      }
    }
  }

  Map<String, dynamic>? _item(String key) {
    return _findItem(schema, key.split('.').last);
  }

  Map<String, dynamic>? _findItem(Map map, String key) {
    if (map[key] is Map) {
      final direct = Map<String, dynamic>.from(map[key] as Map);
      if (direct.containsKey('type') ||
          direct.containsKey('description') ||
          direct.containsKey('secret') ||
          direct.containsKey('_special')) {
        return direct;
      }
    }
    for (final value in map.values) {
      if (value is! Map) {
        continue;
      }
      final nested = value['items'] is Map
          ? value['items'] as Map
          : (value['config'] is Map ? value['config'] as Map : null);
      if (nested != null) {
        final found = _findItem(nested, key);
        if (found != null) {
          return found;
        }
      }
      final found = _findItem(value, key);
      if (found != null) {
        return found;
      }
    }
    return null;
  }
}

bool pluginHasConfigurableItems({
  required dynamic metadata,
  required dynamic config,
}) {
  if (metadata == null || config == null) {
    return false;
  }
  if (metadata is Map && metadata.isEmpty && config is Map && config.isEmpty) {
    return false;
  }
  return true;
}

bool isReloadFailedMessage(String? message) {
  if (message == null) {
    return false;
  }
  return message.contains('已保存') && message.contains('重载失败');
}

const List<String?> kPluginLogLevels = [
  null,
  'DEBUG',
  'INFO',
  'WARNING',
  'ERROR',
  'CRITICAL',
];
