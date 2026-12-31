import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/storage/pending_run_store.dart';
import 'package:oh_my_astrbot/features/chat/data/queued_prompt_store.dart';
import 'package:oh_my_astrbot/features/chat/domain/queued_prompt.dart';
import 'package:oh_my_astrbot/features/persona_model/application/model_catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('queue store keeps FIFO, isolation, edit order, and delete renumber source',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = QueuedPromptStore(preferences: prefs);
    final first = QueuedPrompt(
      id: 'q-1',
      profileId: 'p1',
      sessionId: 's1',
      text: 'one',
      attachments: const [
        AttachmentRef(id: 'a1', name: 'a.png'),
      ],
      createdAt: DateTime.utc(2026, 12, 30, 10),
      seq: store.nextSeq(),
    );
    final second = QueuedPrompt(
      id: 'q-2',
      profileId: 'p1',
      sessionId: 's1',
      text: 'two',
      attachments: const [],
      createdAt: DateTime.utc(2026, 12, 30, 10),
      seq: store.nextSeq(),
    );
    await store.write('p1', 's1', [second, first]);
    expect(store.read('p1', 's1').map((item) => item.id), ['q-1', 'q-2']);
    expect(store.read('p1', 's2'), isEmpty);
    expect(store.read('p2', 's1'), isEmpty);

    final edited = first.copyWith(text: 'one-edited');
    await store.write('p1', 's1', [edited, second]);
    expect(store.read('p1', 's1').first.seq, first.seq);
    expect(store.read('p1', 's1').first.text, 'one-edited');

    await store.write('p1', 's1', [second]);
    expect(store.read('p1', 's1').single.id, 'q-2');

    await store.clearSession('p1', 's1');
    expect(store.read('p1', 's1'), isEmpty);
  });

  test('pending run store migrates old profile-only keys', () async {
    SharedPreferences.setMockInitialValues({
      'chat_pending_runs_v1': jsonEncode({
        'p1': {
          'profileId': 'p1',
          'sessionId': 's-old',
          'assistantId': 'a1',
          'startedAt': '2026-12-30T10:00:00.000Z',
        },
      }),
    });
    final prefs = await SharedPreferences.getInstance();
    final store = PendingRunStore(preferences: prefs);
    expect(store.read('p1', 's-old')?.assistantId, 'a1');
    expect(store.read('p1')?.sessionId, 's-old');

    await store.write(
      PendingRun(
        profileId: 'p1',
        sessionId: 's-new',
        assistantId: 'a2',
        startedAt: DateTime.utc(2026, 12, 30, 11),
      ),
    );
    expect(store.read('p1', 's-old')?.assistantId, 'a1');
    expect(store.read('p1', 's-new')?.assistantId, 'a2');
  });

  test('catalog cache writes models without wiping configs and skips empty overwrite',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    ChatConfigCatalogCache.debugReset();
    ChatConfigCatalogCache.bind(prefs);
    ChatConfigCatalogCache.writeConfigs(
      'p1',
      const [ChatConfigProfile(id: 'default', name: 'Default')],
    );
    ChatConfigCatalogCache.writeModels(
      'p1',
      const [ModelInfo(id: 'glm', name: 'GLM', providerId: 'prov-a')],
    );
    ChatConfigCatalogCache.writeModels('p1', const []);
    ChatConfigCatalogCache.writeConfigs('p1', const []);
    final snapshot = ChatConfigCatalogCache.read('p1');
    expect(snapshot?.configs.single.id, 'default');
    expect(snapshot?.models.single.id, 'glm');
    ChatConfigCatalogCache.debugReset();
  });

  test('model match uses providerId + modelId', () {
    const models = [
      ModelInfo(id: 'shared', name: 'A', providerId: 'p-a'),
      ModelInfo(id: 'shared', name: 'B', providerId: 'p-b'),
    ];
    expect(
      findModel(models, providerId: 'p-b', modelId: 'shared')?.name,
      'B',
    );
    expect(modelsMatch(models.first, providerId: 'p-b', modelId: 'shared'), isFalse);
  });
}
