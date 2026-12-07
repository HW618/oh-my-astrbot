import 'dart:convert';
import 'dart:io';

/// Converts real captures in `test/fixtures/raw` into committable fixtures in
/// `test/fixtures/sanitized`.
///
/// The raw directory may contain tokens, bot secrets, session titles and
/// message text. This tool preserves keys, types and enum-like values while
/// replacing everything personal with deterministic placeholders.
void main(List<String> args) {
  final rawDir = Directory(args.isNotEmpty ? args[0] : 'test/fixtures/raw');
  final outDir =
      Directory(args.length > 1 ? args[1] : 'test/fixtures/sanitized');
  outDir.createSync(recursive: true);

  for (final entity in rawDir.listSync()) {
    if (entity is! File) {
      continue;
    }
    final name = entity.uri.pathSegments.last;
    if (name == '.gitignore') {
      continue;
    }
    final text = entity.readAsStringSync();
    if (name.endsWith('.json')) {
      final sanitized = _sanitize(jsonDecode(text));
      File('${outDir.path}/$name').writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(sanitized)}\n',
      );
    } else if (name.endsWith('.sse')) {
      File('${outDir.path}/$name').writeAsStringSync(_sanitizeSse(text));
    }
    stdout.writeln('sanitized $name');
  }
}

const _allowedStringKeys = {
  'status',
  'type',
  'platform',
  'provider',
  'provider_type',
  'transport',
  'runtime',
  'source_type',
  'source_label',
  'install_method',
  'knowledge',
  'release_date',
  'model',
  'role',
};

const _redactedSubstrings = [
  'password',
  'username',
  'secret',
  'token',
  'api_key',
  'api-key',
  'authorization',
  'sync_buf',
  'prompt',
  'path',
  'creator',
  'sender_name',
  'display_name',
  'title',
  'preview',
  'text',
  'think',
  'reasoning',
  'message',
  'umo',
  'repo',
  'logo',
  'url',
  'domain',
  'proxy',
  'download_url',
  'webhook_uuid',
  'uuid',
  'root_dir_name',
  'consumer-api-key',
  'name',
  'desc',
  'author',
  'error',
  'key',
];

final _idPlaceholders = <String, String>{};
final _mapKeyPlaceholders = <String, String>{};

dynamic _sanitize(dynamic value, {String key = ''}) {
  if (value is Map) {
    return value.map((rawKey, rawValue) {
      final sanitizedKey = _sanitizeMapKey(rawKey.toString());
      return MapEntry(
        sanitizedKey,
        _sanitize(rawValue, key: sanitizedKey),
      );
    });
  }
  if (value is List) {
    return value.map((item) => _sanitize(item, key: key)).toList();
  }
  if (value is String) {
    return _sanitizeString(key, value);
  }
  return value;
}

String _sanitizeMapKey(String key) {
  if (key.contains('@')) {
    return _mapKeyPlaceholders.putIfAbsent(
      key,
      () => 'umo-${_mapKeyPlaceholders.length + 1}',
    );
  }
  return key;
}

String _sanitizeString(String key, String value) {
  final lower = key.toLowerCase();
  if (_allowedStringKeys.contains(lower)) {
    return value;
  }
  if (lower.endsWith('_at') ||
      lower == 'timestamp' ||
      lower == 'time' ||
      lower == 'started_at') {
    return value;
  }
  if (lower == 'id' || lower.endsWith('_id')) {
    return _idPlaceholders.putIfAbsent(
      '$lower::$value',
      () => '<$lower>-${_idPlaceholders.length + 1}',
    );
  }
  if (lower == 'key' || _redactedSubstrings.any(lower.contains)) {
    return '<$key>';
  }
  if (value.contains('@') || value.startsWith('http')) {
    return 'https://example.invalid/resource';
  }
  return '<$key>';
}

String _sanitizeSse(String text) {
  final buffer = StringBuffer();
  for (final line in const LineSplitter().convert(text)) {
    if (!line.startsWith('data:')) {
      buffer.writeln(line);
      continue;
    }
    final payload = line.substring(5).trim();
    if (payload.isEmpty || payload == '[DONE]') {
      buffer.writeln(line);
      continue;
    }
    try {
      final decoded = jsonDecode(payload);
      buffer.writeln('data: ${jsonEncode(_sanitize(decoded))}');
    } catch (_) {
      buffer.writeln(line);
    }
  }
  return buffer.toString();
}
