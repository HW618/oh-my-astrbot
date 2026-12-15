import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/features/persona_manager/application/persona_catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'test-token';
}

class _FakePersonaClient extends AstrBotApiClient {
  _FakePersonaClient({
    this.personas = const [],
  }) : super(
          profile: const ServerProfile(
            id: 'p1',
            name: 'Home',
            baseUrl: 'http://127.0.0.1:6185',
            username: 'admin',
          ),
          tokenProvider: _TokenProvider(),
        );

  List<PersonaInfo> personas;
  Object? throwOnFetch;
  int fetchCount = 0;

  @override
  Future<List<PersonaInfo>> fetchPersonas() async {
    fetchCount += 1;
    final error = throwOnFetch;
    if (error != null) {
      throw error;
    }
    return personas;
  }
}

void main() {
  const profile = ServerProfile(
    id: 'p1',
    name: 'Home',
    baseUrl: 'http://127.0.0.1:6185',
    username: 'admin',
  );

  late AppBootstrap bootstrap;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([profile.toJson()]),
      'astrbot_active_profile_v1': 'p1',
    });
    bootstrap = await AppBootstrap.load();
  });

  ProviderContainer containerWith(AstrBotApiClient? client) {
    return ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
  }

  test('load populates personas from the client', () async {
    final client = _FakePersonaClient(
      personas: [
        PersonaInfo.fromJson({
          'persona_id': 'writer',
          'name': 'Writer',
          'system_prompt': 'write well',
        }),
      ],
    );
    final container = containerWith(client);
    addTearDown(container.dispose);

    final catalog = container.read(personaCatalogProvider.notifier);
    await catalog.load();

    final state = container.read(personaCatalogProvider);
    expect(state.loading, isFalse);
    expect(state.error, isNull);
    expect(state.personas, hasLength(1));
    expect(state.personas.single.id, 'writer');
    expect(state.personas.single.name, 'Writer');
    expect(client.fetchCount, 1);
  });

  test('load records an empty list without error', () async {
    final client = _FakePersonaClient(personas: const []);
    final container = containerWith(client);
    addTearDown(container.dispose);

    await container.read(personaCatalogProvider.notifier).load();

    final state = container.read(personaCatalogProvider);
    expect(state.loading, isFalse);
    expect(state.error, isNull);
    expect(state.personas, isEmpty);
  });

  test('load keeps prior personas and surfaces ApiException message', () async {
    final client = _FakePersonaClient(
      personas: [
        PersonaInfo.fromJson({
          'persona_id': 'cached',
          'name': 'Cached',
          'system_prompt': 'hi',
        }),
      ],
    );
    final container = containerWith(client);
    addTearDown(container.dispose);

    final catalog = container.read(personaCatalogProvider.notifier);
    await catalog.load();
    expect(container.read(personaCatalogProvider).personas, hasLength(1));

    client.throwOnFetch = ApiException(message: '人格：权限不足', statusCode: 403);
    await catalog.load(force: true);

    final state = container.read(personaCatalogProvider);
    expect(state.loading, isFalse);
    expect(state.error, '人格：权限不足');
    expect(state.personas.single.id, 'cached');
  });

  test('cached load refreshes without clearing the in-memory list first',
      () async {
    final client = _FakePersonaClient(
      personas: [
        PersonaInfo.fromJson({
          'persona_id': 'a',
          'name': 'A',
          'system_prompt': 'a',
        }),
      ],
    );
    final container = containerWith(client);
    addTearDown(container.dispose);

    final catalog = container.read(personaCatalogProvider.notifier);
    await catalog.load();

    var sawCleared = false;
    container.listen(personaCatalogProvider, (previous, next) {
      if (previous != null &&
          previous.hasPersonas &&
          next.loading &&
          next.personas.isEmpty) {
        sawCleared = true;
      }
    });

    client.personas = [
      PersonaInfo.fromJson({
        'persona_id': 'b',
        'name': 'B',
        'system_prompt': 'b',
      }),
    ];
    await catalog.load();

    expect(sawCleared, isFalse);
    expect(container.read(personaCatalogProvider).personas.single.id, 'b');
    expect(client.fetchCount, 2);
  });

  test('null client sets a configuration error', () async {
    final container = containerWith(null);
    addTearDown(container.dispose);

    await container.read(personaCatalogProvider.notifier).load();

    final state = container.read(personaCatalogProvider);
    expect(state.personas, isEmpty);
    expect(state.loading, isFalse);
    expect(state.error, '尚未配置可用的实例。');
  });
}
