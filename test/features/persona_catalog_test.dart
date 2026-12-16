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
  bool? probeResult = true;
  int probeCount = 0;
  Object? throwOnMutation;
  final List<PersonaDraft> created = [];
  final List<PersonaDraft> updated = [];
  final List<String> deleted = [];

  @override
  Future<bool?> probePersonaWriteSupport() async {
    probeCount += 1;
    return probeResult;
  }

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

  @override
  Future<void> createPersona(PersonaDraft draft) async {
    created.add(draft);
    final error = throwOnMutation;
    if (error != null) {
      throw error;
    }
  }

  @override
  Future<void> updatePersona(PersonaDraft draft) async {
    updated.add(draft);
    final error = throwOnMutation;
    if (error != null) {
      throw error;
    }
  }

  @override
  Future<void> deletePersona(String personaId) async {
    deleted.add(personaId);
    final error = throwOnMutation;
    if (error != null) {
      throw error;
    }
  }
}

class _SequencedPersonaClient extends _FakePersonaClient {
  _SequencedPersonaClient(this.gates, this.responses);

  final List<Completer<void>> gates;
  final List<List<PersonaInfo>> responses;

  @override
  Future<List<PersonaInfo>> fetchPersonas() async {
    final index = fetchCount;
    fetchCount += 1;
    await gates[index].future;
    return responses[index];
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

  test('load records write capability from probe', () async {
    final writableClient = _FakePersonaClient();
    final writableContainer = containerWith(writableClient);
    addTearDown(writableContainer.dispose);
    await writableContainer.read(personaCatalogProvider.notifier).load();
    expect(
      writableContainer.read(personaCatalogProvider).capability,
      PersonaWriteCapability.writable,
    );
    expect(writableClient.probeCount, 1);

    final readOnlyClient = _FakePersonaClient()..probeResult = false;
    final readOnlyContainer = containerWith(readOnlyClient);
    addTearDown(readOnlyContainer.dispose);
    await readOnlyContainer.read(personaCatalogProvider.notifier).load();
    final readOnlyState = readOnlyContainer.read(personaCatalogProvider);
    expect(readOnlyState.capability, PersonaWriteCapability.readOnly);
    expect(readOnlyState.isReadOnly, isTrue);
    expect(readOnlyState.canWrite, isFalse);

    final unknownClient = _FakePersonaClient()..probeResult = null;
    final unknownContainer = containerWith(unknownClient);
    addTearDown(unknownContainer.dispose);
    await unknownContainer.read(personaCatalogProvider.notifier).load();
    expect(
      unknownContainer.read(personaCatalogProvider).capability,
      PersonaWriteCapability.unknown,
    );
  });

  test('unknown probe on refresh hides stale writable capability', () async {
    final client = _FakePersonaClient()..probeResult = true;
    final container = containerWith(client);
    addTearDown(container.dispose);
    final catalog = container.read(personaCatalogProvider.notifier);

    await catalog.load();
    expect(
      container.read(personaCatalogProvider).capability,
      PersonaWriteCapability.writable,
    );

    client.probeResult = null;
    await catalog.load(force: true);
    final state = container.read(personaCatalogProvider);
    expect(state.capability, PersonaWriteCapability.unknown);
    expect(state.canWrite, isFalse);
  });

  test('createPersona posts draft and inserts into the shared catalog',
      () async {
    final client = _FakePersonaClient();
    final container = containerWith(client);
    addTearDown(container.dispose);
    final catalog = container.read(personaCatalogProvider.notifier);
    await catalog.load();

    const draft = PersonaDraft(
      personaId: 'reviewer',
      systemPrompt: 'You are a careful reviewer.',
      beginDialogs: ['hi', 'hello'],
      tools: [PersonaSelectionEntry.legacy('web_search')],
      skills: null,
      customErrorMessage: 'failed',
      folderId: 'folder-1',
    );
    final created = await catalog.createPersona(draft);

    expect(client.created, [draft]);
    expect(created.id, 'reviewer');
    expect(created.folderId, 'folder-1');
    final state = container.read(personaCatalogProvider);
    expect(state.personas.single.id, 'reviewer');
    expect(state.personas.single.tools, draft.tools);
    expect(state.personas.single.skills, isNull);
    expect(state.personas.single.customErrorMessage, 'failed');
  });

  test('updatePersona replaces the entry and preserves existing metadata',
      () async {
    final client = _FakePersonaClient(
      personas: [
        PersonaInfo.fromJson({
          'persona_id': 'reviewer',
          'name': 'Reviewer Display',
          'system_prompt': 'old prompt text',
          'tools': null,
          'skills': [],
          'folder_id': 'folder-1',
          'created_at': '2026-10-30T07:44:25.159046',
        }),
      ],
    );
    final container = containerWith(client);
    addTearDown(container.dispose);
    final catalog = container.read(personaCatalogProvider.notifier);
    await catalog.load();

    const draft = PersonaDraft(
      personaId: 'reviewer',
      systemPrompt: 'new prompt text',
      tools: [],
      skills: [PersonaSelectionEntry.legacy('review')],
      customErrorMessage: null,
      folderId: 'folder-1',
    );
    await catalog.updatePersona(draft);

    expect(client.updated, [draft]);
    final persona = container.read(personaCatalogProvider).personas.single;
    expect(persona.id, 'reviewer');
    expect(persona.name, 'Reviewer Display');
    expect(persona.systemPrompt, 'new prompt text');
    expect(persona.tools, isEmpty);
    expect(persona.skills, const [PersonaSelectionEntry.legacy('review')]);
    expect(persona.folderId, 'folder-1');
    expect(persona.createdAt, isNotNull);
  });

  test('deletePersona removes the persona after server success', () async {
    final client = _FakePersonaClient(
      personas: [
        PersonaInfo.fromJson({
          'persona_id': 'reviewer',
          'system_prompt': 'prompt text',
        }),
        PersonaInfo.fromJson({
          'persona_id': 'writer',
          'system_prompt': 'prompt text',
        }),
      ],
    );
    final container = containerWith(client);
    addTearDown(container.dispose);
    final catalog = container.read(personaCatalogProvider.notifier);
    await catalog.load();

    await catalog.deletePersona('reviewer');

    expect(client.deleted, ['reviewer']);
    expect(
      container.read(personaCatalogProvider).personas.map((p) => p.id),
      ['writer'],
    );
  });

  test('mutation 404/405/403 demotes capability to read-only', () async {
    for (final status in [403, 404, 405]) {
      final client = _FakePersonaClient()
        ..throwOnMutation = ApiException(message: 'denied', statusCode: status);
      final container = containerWith(client);
      addTearDown(container.dispose);
      final catalog = container.read(personaCatalogProvider.notifier);
      await catalog.load();
      expect(
        container.read(personaCatalogProvider).capability,
        PersonaWriteCapability.writable,
      );

      await expectLater(
        catalog.createPersona(
          const PersonaDraft(
            personaId: 'new',
            systemPrompt: 'long enough prompt',
          ),
        ),
        throwsA(isA<ApiException>()),
      );
      final state = container.read(personaCatalogProvider);
      expect(state.capability, PersonaWriteCapability.readOnly);
      expect(state.personas, isEmpty);
    }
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
    for (var i = 0;
        i < 40 && container.read(personaCatalogProvider).loading;
        i++) {
      await Future<void>.delayed(Duration.zero);
    }

    final after = container.read(personaCatalogProvider);
    expect(after.personas.single.id, 'from-p2');
    expect(after.loadedProfileId, 'p2');
  });

  test('older load cannot overwrite a newer load for the same profile',
      () async {
    final gates = [Completer<void>(), Completer<void>()];
    final responses = [
      [
        PersonaInfo.fromJson({
          'persona_id': 'old',
          'name': 'Old',
          'system_prompt': 'a',
        }),
      ],
      [
        PersonaInfo.fromJson({
          'persona_id': 'fresh',
          'name': 'Fresh',
          'system_prompt': 'b',
        }),
      ],
    ];
    final client = _SequencedPersonaClient(gates, responses);
    final container = containerWith(client);
    addTearDown(container.dispose);

    final catalog = container.read(personaCatalogProvider.notifier);
    final first = catalog.load();
    await Future<void>.delayed(Duration.zero);
    expect(client.fetchCount, 1);

    final second = catalog.load(force: true);
    for (var i = 0; i < 20 && client.fetchCount < 2; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(client.fetchCount, 2);

    gates[1].complete();
    await second;
    expect(container.read(personaCatalogProvider).personas.single.id, 'fresh');

    gates[0].complete();
    await first;
    expect(container.read(personaCatalogProvider).personas.single.id, 'fresh');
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
