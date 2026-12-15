import 'dart:async';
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
    this.profileId = 'p1',
  }) : super(
          profile: ServerProfile(
            id: profileId,
            name: 'Home',
            baseUrl: 'http://127.0.0.1:6185',
            username: 'admin',
          ),
          tokenProvider: _TokenProvider(),
        );

  final String profileId;
  List<PersonaInfo> personas;
  Object? throwOnFetch;
  int fetchCount = 0;
  Completer<void>? gate;

  @override
  Future<List<PersonaInfo>> fetchPersonas() async {
    fetchCount += 1;
    final hold = gate;
    if (hold != null) {
      await hold.future;
    }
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

  test('active profile change clears stale personas immediately', () async {
    const profile2 = ServerProfile(
      id: 'p2',
      name: 'Work',
      baseUrl: 'http://127.0.0.1:6186',
      username: 'admin',
    );
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([profile.toJson(), profile2.toJson()]),
      'astrbot_active_profile_v1': 'p1',
    });
    bootstrap = await AppBootstrap.load();

    final client = _FakePersonaClient(
      personas: [
        PersonaInfo.fromJson({
          'persona_id': 'from-p1',
          'name': 'P1',
          'system_prompt': 'a',
        }),
      ],
    );
    final container = containerWith(client);
    addTearDown(container.dispose);

    await container.read(personaCatalogProvider.notifier).load();
    expect(
      container.read(personaCatalogProvider).personas.single.id,
      'from-p1',
    );

    final gate = Completer<void>();
    client
      ..gate = gate
      ..personas = [
        PersonaInfo.fromJson({
          'persona_id': 'from-p2',
          'name': 'P2',
          'system_prompt': 'b',
        }),
      ];

    await container.read(profilesControllerProvider.notifier).setActive('p2');
    await Future<void>.delayed(Duration.zero);

    final mid = container.read(personaCatalogProvider);
    expect(mid.personas, isEmpty);
    expect(mid.loading, isTrue);
    expect(mid.loadedProfileId, isNull);

    gate.complete();
    for (var i = 0; i < 40 && container.read(personaCatalogProvider).loading; i++) {
      await Future<void>.delayed(Duration.zero);
    }

    final after = container.read(personaCatalogProvider);
    expect(after.personas.single.id, 'from-p2');
    expect(after.loadedProfileId, 'p2');
  });

  test('profile switch during in-flight load starts a new fetch', () async {
    const profile2 = ServerProfile(
      id: 'p2',
      name: 'Work',
      baseUrl: 'http://127.0.0.1:6186',
      username: 'admin',
    );
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([profile.toJson(), profile2.toJson()]),
      'astrbot_active_profile_v1': 'p1',
    });
    bootstrap = await AppBootstrap.load();

    final gate = Completer<void>();
    final client = _FakePersonaClient(
      personas: [
        PersonaInfo.fromJson({
          'persona_id': 'from-p1',
          'name': 'P1',
          'system_prompt': 'a',
        }),
      ],
    )..gate = gate;

    final container = containerWith(client);
    addTearDown(container.dispose);

    final catalog = container.read(personaCatalogProvider.notifier);
    final first = catalog.load();
    await Future<void>.delayed(Duration.zero);
    expect(client.fetchCount, 1);

    await container.read(profilesControllerProvider.notifier).setActive('p2');
    client.personas = [
      PersonaInfo.fromJson({
        'persona_id': 'from-p2',
        'name': 'P2',
        'system_prompt': 'b',
      }),
    ];
    final second = catalog.load();
    for (var i = 0; i < 20 && client.fetchCount < 2; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(client.fetchCount, 2);

    gate.complete();
    await Future.wait([first, second]);

    final state = container.read(personaCatalogProvider);
    expect(state.loading, isFalse);
    expect(state.personas.single.id, 'from-p2');
  });
}
