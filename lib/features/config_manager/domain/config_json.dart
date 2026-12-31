import 'dart:convert';

/// Deep-copies a JSON-like config object so drafts never share mutable maps.
Map<String, dynamic> deepCopyConfig(Map<String, dynamic> source) =>
    jsonDecode(jsonEncode(source)) as Map<String, dynamic>;

bool hasDotted(Map<String, dynamic> root, String path) {
  dynamic current = root;
  final parts = path.split('.');
  for (var i = 0; i < parts.length; i++) {
    if (current is! Map || !current.containsKey(parts[i])) {
      return false;
    }
    current = current[parts[i]];
  }
  return true;
}

dynamic readDotted(Map<String, dynamic> root, String path) {
  dynamic current = root;
  for (final part in path.split('.')) {
    if (current is! Map) {
      return null;
    }
    current = current[part];
  }
  return current;
}

/// Reads a plugin field from either a nested group config or a flat map.
dynamic readPluginConfigValue(Map<String, dynamic> root, String path) {
  if (path.contains('.')) {
    final nested = readDotted(root, path);
    if (nested != null) {
      return nested;
    }
  } else if (root.containsKey(path)) {
    return root[path];
  }
  return _findLeafValue(root, path.split('.').last);
}

/// Writes a plugin field back into nested groups when the config uses them.
void writePluginConfigValue(
  Map<String, dynamic> root,
  String path,
  dynamic value,
) {
  if (path.contains('.')) {
    if (_parentExists(root, path) || readDotted(root, path) != null) {
      writeDotted(root, path, value);
      return;
    }
    writePluginConfigValue(root, path.split('.').last, value);
    return;
  }
  if (root.containsKey(path) || !_containsLeafKey(root, path)) {
    root[path] = value;
    return;
  }
  _writeLeafValue(root, path, value);
}

dynamic _findLeafValue(Map<dynamic, dynamic> root, String leaf) {
  if (root.containsKey(leaf)) {
    return root[leaf];
  }
  for (final value in root.values) {
    if (value is Map) {
      final found = _findLeafValue(value, leaf);
      if (found != null || value.containsKey(leaf)) {
        return found;
      }
    }
  }
  return null;
}

bool _containsLeafKey(Map<dynamic, dynamic> root, String leaf) {
  if (root.containsKey(leaf)) {
    return true;
  }
  for (final value in root.values) {
    if (value is Map && _containsLeafKey(value, leaf)) {
      return true;
    }
  }
  return false;
}

bool _parentExists(Map<String, dynamic> root, String path) {
  final parts = path.split('.');
  dynamic current = root;
  for (var i = 0; i < parts.length - 1; i++) {
    if (current is! Map || !current.containsKey(parts[i])) {
      return false;
    }
    current = current[parts[i]];
  }
  return current is Map;
}

bool _writeLeafValue(Map<dynamic, dynamic> root, String leaf, dynamic value) {
  if (root.containsKey(leaf)) {
    root[leaf] = value;
    return true;
  }
  for (final entry in root.entries) {
    final child = entry.value;
    if (child is Map && _writeLeafValue(child, leaf, value)) {
      return true;
    }
  }
  return false;
}

void writeDotted(Map<String, dynamic> root, String path, dynamic value) {
  final parts = path.split('.');
  Map<String, dynamic> current = root;
  for (var i = 0; i < parts.length - 1; i++) {
    final key = parts[i];
    final next = current[key];
    if (next is Map<String, dynamic>) {
      current = next;
    } else if (next is Map) {
      final copy = Map<String, dynamic>.from(next);
      current[key] = copy;
      current = copy;
    } else {
      final created = <String, dynamic>{};
      current[key] = created;
      current = created;
    }
  }
  current[parts.last] = value;
}

bool valuesEqualNormalized(dynamic left, dynamic right) {
  if (left is num && right is num) {
    return left == right;
  }
  if (_isEmptyish(left) && _isEmptyish(right)) {
    return true;
  }
  if (left is List && right is List) {
    if (left.length != right.length) {
      return false;
    }
    for (var i = 0; i < left.length; i++) {
      if (!valuesEqualNormalized(left[i], right[i])) {
        return false;
      }
    }
    return true;
  }
  if (left is Map && right is Map) {
    final keys = {
      ...left.keys.map((k) => k.toString()),
      ...right.keys.map((k) => k.toString())
    };
    for (final key in keys) {
      if (!valuesEqualNormalized(left[key], right[key])) {
        return false;
      }
    }
    return true;
  }
  return left == right;
}

bool _isEmptyish(dynamic value) {
  if (value == null) {
    return true;
  }
  if (value is String && value.isEmpty) {
    return true;
  }
  if (value is List && value.isEmpty) {
    return true;
  }
  if (value is Map && value.isEmpty) {
    return true;
  }
  return false;
}

const Set<String> kSecretPlaceholders = {
  '',
  '********',
  '••••••••',
  '******',
  '<redacted>',
  '***',
};

bool looksLikeSecretPlaceholder(dynamic value) {
  if (value == null) {
    return true;
  }
  if (value is List) {
    return value.isEmpty || value.every(looksLikeSecretPlaceholder);
  }
  if (value is! String) {
    return false;
  }
  final trimmed = value.trim();
  if (kSecretPlaceholders.contains(trimmed)) {
    return true;
  }
  return trimmed.isNotEmpty &&
      (trimmed.replaceAll('*', '').isEmpty ||
          trimmed.replaceAll('•', '').isEmpty);
}

bool isTotpCode(String value) => RegExp(r'^\d{6}$').hasMatch(value.trim());
