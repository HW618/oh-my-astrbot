import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/storage/pending_run_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late PendingRunStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    store = PendingRunStore(preferences: preferences);
  });

  PendingRun run({
    String profileId = 'p1',
    String sessionId = 's1',
    String assistantId = 'a1',
    String? runId = 'run-1',
    String text = '部分回答',
    String reasoning = '思考',
    String userText = '问题',
  }) =>
      PendingRun(
        profileId: profileId,
        sessionId: sessionId,
        assistantId: assistantId,
        runId: runId,
        userText: userText,
        text: text,
        reasoning: reasoning,
        startedAt: DateTime.utc(2026, 12, 9, 9, 3),
      );

  test('round-trips a pending run', () async {
    await store.write(run());

    final restored = store.read('p1');

    expect(restored, isNotNull);
    expect(restored!.profileId, 'p1');
    expect(restored.sessionId, 's1');
    expect(restored.assistantId, 'a1');
    expect(restored.runId, 'run-1');
    expect(restored.userText, '问题');
    expect(restored.text, '部分回答');
    expect(restored.reasoning, '思考');
    expect(restored.startedAt, DateTime.utc(2026, 12, 9, 9, 3));
  });

  test('returns null when a profile has no pending run', () {
    expect(store.read('missing'), isNull);
  });

  test('keeps profiles isolated and clears only the requested one', () async {
    await store.write(run(profileId: 'p1', sessionId: 's1'));
    await store.write(run(profileId: 'p2', sessionId: 's2', runId: null));

    await store.clear('p1');

    expect(store.read('p1'), isNull);
    expect(store.read('p2')?.sessionId, 's2');
    expect(store.read('p2')?.runId, isNull);
  });

  test('ignores corrupted storage', () async {
    SharedPreferences.setMockInitialValues({
      'chat_pending_runs_v1': 'not-json',
    });
    final preferences = await SharedPreferences.getInstance();
    final corrupted = PendingRunStore(preferences: preferences);

    expect(corrupted.read('p1'), isNull);
  });
}
