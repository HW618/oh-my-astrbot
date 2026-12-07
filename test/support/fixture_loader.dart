import 'dart:convert';
import 'dart:io';

/// Reads sanitized fixtures from `test/fixtures/sanitized`.
///
/// Raw captures live in `test/fixtures/raw`, which is never committed.
class FixtureLoader {
  FixtureLoader({String? root})
      : _root = Directory(root ?? 'test/fixtures/sanitized');

  final Directory _root;

  String readText(String name) {
    final file = File('${_root.path}/$name');
    if (!file.existsSync()) {
      throw StateError(
        'Missing fixture "${file.path}". '
        'Capture it into test/fixtures/raw/ and sanitize it before committing.',
      );
    }
    return file.readAsStringSync();
  }

  dynamic readJson(String name) => jsonDecode(readText(name));

  List<int> readBytes(String name) =>
      File('${_root.path}/$name').readAsBytesSync();
}
