import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/storage/plugin_market_cache.dart';

void main() {
  late Directory root;
  late PluginMarketCache cache;

  setUp(() {
    root = Directory.systemTemp.createTempSync('plugin_market_cache_test');
    cache = PluginMarketCache(supportDirectory: () async => root);
  });

  tearDown(() {
    if (root.existsSync()) {
      root.deleteSync(recursive: true);
    }
  });

  test('round-trips raw payload and fetch timestamp per profile', () async {
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    final fetchedAt = DateTime.utc(2026, 12, 11, 9, 30);

    await cache.write('profile/with-slash', bytes, fetchedAt);
    final entry = await cache.read('profile/with-slash');

    expect(entry, isNotNull);
    expect(entry!.bytes, bytes);
    expect(entry.fetchedAt, fetchedAt);
    expect(await cache.read('other-profile'), isNull);
  });

  test('clear removes both payload and metadata', () async {
    await cache.write(
      'profile-1',
      Uint8List.fromList([1]),
      DateTime.utc(2026),
    );

    await cache.clear('profile-1');

    expect(await cache.read('profile-1'), isNull);
  });

  test('missing metadata never yields a stale entry', () async {
    final directory = Directory('${root.path}/plugin_market')
      ..createSync(recursive: true);
    File('${directory.path}/profile-2.json').writeAsBytesSync([9, 9]);

    expect(await cache.read('profile-2'), isNull);
  });
}
