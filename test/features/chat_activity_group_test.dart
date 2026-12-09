import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/core/models/activity_display.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/chat_activity.dart';

Widget _wrap(Widget child) => MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

ActivityStep reasoning(String key, String text, {int? durationMs}) =>
    ActivityStep.reasoning(key: key, text: text, durationMs: durationMs);

ActivityStep tool(
  String key, {
  required String name,
  ToolCallStatus status = ToolCallStatus.success,
  int? durationMs,
  String? argumentsText,
}) =>
    ActivityStep.tool(
      key: key,
      call: ToolCallInfo(
        id: key,
        name: name,
        status: status,
        durationMs: durationMs,
        argumentsText: argumentsText,
      ),
    );

void main() {
  testWidgets('a finished turn collapses into one summary row', (tester) async {
    await tester.pumpWidget(
      _wrap(
        ChatActivityGroup(
          activity: ChatActivity(
            steps: [
              reasoning('r1', '第一步思考', durationMs: 2000),
              tool('t1', name: 'search', durationMs: 1000),
            ],
          ),
          streaming: false,
          display: ActivityDisplay.autoCollapse,
        ),
      ),
    );

    expect(find.textContaining('思考与工具 · 2 步'), findsOneWidget);
    expect(find.text('第一步思考'), findsNothing);
    expect(find.text('search'), findsNothing);
  });

  testWidgets('expanding the summary reveals the one-line steps',
      (tester) async {
    await tester.pumpWidget(
      _wrap(
        ChatActivityGroup(
          activity: ChatActivity(
            steps: [
              reasoning('r1', '第一步思考', durationMs: 2000),
              tool('t1', name: 'search', durationMs: 1000),
            ],
          ),
          streaming: false,
          display: ActivityDisplay.autoCollapse,
        ),
      ),
    );

    await tester.tap(find.textContaining('思考与工具'));
    await tester.pumpAndSettle();

    expect(find.text('思考'), findsOneWidget);
    expect(find.text('search'), findsOneWidget);
    expect(find.text('第一步思考'), findsNothing);
  });

  testWidgets('expanding a step reveals its details', (tester) async {
    await tester.pumpWidget(
      _wrap(
        ChatActivityGroup(
          activity: ChatActivity(
            steps: [
              reasoning('r1', '第一步思考', durationMs: 2000),
              tool('t1', name: 'search', argumentsText: '{"q":"astrbot"}'),
            ],
          ),
          streaming: false,
          display: ActivityDisplay.autoCollapse,
        ),
      ),
    );

    await tester.tap(find.textContaining('思考与工具'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('思考'));
    await tester.pumpAndSettle();
    expect(find.text('第一步思考'), findsOneWidget);

    await tester.tap(find.text('search'));
    await tester.pumpAndSettle();
    expect(find.text('参数 · ARGUMENTS'), findsOneWidget);
    expect(find.textContaining('astrbot'), findsWidgets);
  });

  testWidgets('a failed step is expanded and counted', (tester) async {
    await tester.pumpWidget(
      _wrap(
        ChatActivityGroup(
          activity: ChatActivity(
            steps: [
              tool(
                't1',
                name: 'fetch_page',
                status: ToolCallStatus.error,
                argumentsText: '{"url":"https://example.com"}',
              ),
            ],
          ),
          streaming: false,
          display: ActivityDisplay.autoCollapse,
        ),
      ),
    );

    expect(find.textContaining('1 个失败'), findsOneWidget);
    expect(find.text('参数 · ARGUMENTS'), findsOneWidget);
  });

  testWidgets('always expand shows steps and details immediately',
      (tester) async {
    await tester.pumpWidget(
      _wrap(
        ChatActivityGroup(
          activity: ChatActivity(
            steps: [
              reasoning('r1', '完整思考'),
              tool('t1', name: 'search', argumentsText: '{"q":"x"}'),
            ],
          ),
          streaming: false,
          display: ActivityDisplay.alwaysExpand,
        ),
      ),
    );

    expect(find.text('完整思考'), findsOneWidget);
    expect(find.text('search'), findsOneWidget);
    expect(find.text('参数 · ARGUMENTS'), findsOneWidget);
  });

  testWidgets('hidden mode renders nothing at all', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const ChatActivityGroup(
          activity: ChatActivity(
            steps: [ActivityStep.reasoning(key: 'r1', text: '思考')],
          ),
          streaming: false,
          display: ActivityDisplay.hidden,
        ),
      ),
    );

    expect(find.textContaining('思考与工具'), findsNothing);
    expect(find.text('思考'), findsNothing);
  });

  testWidgets('a manual expansion survives the end of the turn',
      (tester) async {
    final activity = ChatActivity(
      steps: [
        tool('t1', name: 'search', argumentsText: '{"q":"x"}'),
      ],
    );
    await tester.pumpWidget(
      _wrap(
        ChatActivityGroup(
          activity: activity,
          streaming: true,
          display: ActivityDisplay.autoCollapse,
        ),
      ),
    );

    // Streaming expands the group; the user opens the tool's detail.
    await tester.tap(find.text('search'));
    await tester.pumpAndSettle();
    expect(find.text('参数 · ARGUMENTS'), findsOneWidget);

    await tester.pumpWidget(
      _wrap(
        ChatActivityGroup(
          activity: activity,
          streaming: false,
          display: ActivityDisplay.autoCollapse,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('search'), findsOneWidget);
    expect(find.text('参数 · ARGUMENTS'), findsOneWidget);
  });

  group('ChatRecoveryStatus', () {
    Future<void> pumpStatus(
      WidgetTester tester, {
      required ChatRecoveryPhase phase,
      bool serverRunning = false,
    }) async {
      await tester.pumpWidget(
        _wrap(
          ChatRecoveryStatus(
            phase: phase,
            serverRunning: serverRunning,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('stays quiet-looking during the silent phase', (tester) async {
      await pumpStatus(tester, phase: ChatRecoveryPhase.silent);

      expect(find.text('思考中…'), findsOneWidget);
      expect(find.textContaining('恢复'), findsNothing);
    });

    testWidgets('admits recovery after the grace period', (tester) async {
      await pumpStatus(
        tester,
        phase: ChatRecoveryPhase.visible,
        serverRunning: true,
      );

      expect(find.text('仍在生成，正在恢复…'), findsOneWidget);
    });

    testWidgets('does not claim the server is running when it is unknown',
        (tester) async {
      await pumpStatus(tester, phase: ChatRecoveryPhase.visible);

      expect(find.text('正在恢复连接…'), findsOneWidget);
    });

    testWidgets('announces a cold-start restore immediately', (tester) async {
      await pumpStatus(tester, phase: ChatRecoveryPhase.coldStart);

      expect(find.text('正在恢复完整回答…'), findsOneWidget);
    });

    testWidgets('renders nothing when no recovery is running', (tester) async {
      await pumpStatus(tester, phase: ChatRecoveryPhase.none);

      expect(find.text('思考中…'), findsNothing);
      expect(find.textContaining('恢复'), findsNothing);
    });
  });
}
