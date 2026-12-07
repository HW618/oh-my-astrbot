import 'package:flutter_test/flutter_test.dart';

import '../support/fixture_loader.dart';

void main() {
  test('loads a JSON fixture from the sanitized directory', () {
    final loader = FixtureLoader();
    final body = loader.readJson('sessions_list.json');

    expect(body, isA<Map<String, dynamic>>());
    expect((body as Map)['status'], 'ok');
  });

  test('throws a clear error when a fixture is missing', () {
    expect(
      () => FixtureLoader().readText('missing.json'),
      throwsA(isA<StateError>()),
    );
  });
}
