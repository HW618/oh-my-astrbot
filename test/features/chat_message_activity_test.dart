import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/core/models/activity_display.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/message_view.dart';

ChatMessage _assistant({
  List<MessagePart>? parts,
  bool streaming = false,
}) =>
    ChatMessage(
      id: 'm1',
      role: ChatRole.assistant,
      parts: parts ??
          [
            const ReasoningPart(text: '秘密思考过程'),
            const ToolCallPart(
              ToolCallInfo(id: 't1', name: 'search'),
            ),
            const TextPart('正文回答'),
          ],
      createdAt: DateTime(2026, 12, 9),
      streaming: streaming,
    );

Widget _wrap(Widget child) => MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

void main() {
  testWidgets('hidden mode removes activity but keeps the answer',
      (tester) async {
    await tester.pumpWidget(
      _wrap(
        MessageView(
          message: _assistant(),
          activityDisplay: ActivityDisplay.hidden,
          recoveryPhase: ChatRecoveryPhase.none,
        ),
      ),
    );

    expect(find.text('正文回答'), findsOneWidget);
    expect(find.textContaining('秘密思考过程'), findsNothing);
    expect(find.textContaining('思考与工具'), findsNothing);
    expect(find.text('search'), findsNothing);
  });

  testWidgets('auto collapse keeps a finished turn to one summary row',
      (tester) async {
    await tester.pumpWidget(
      _wrap(
        MessageView(
          message: _assistant(),
          activityDisplay: ActivityDisplay.autoCollapse,
          recoveryPhase: ChatRecoveryPhase.none,
        ),
      ),
    );

    expect(find.textContaining('思考与工具 · 2 步'), findsOneWidget);
    expect(find.textContaining('秘密思考过程'), findsNothing);
    expect(find.text('正文回答'), findsOneWidget);
  });

  testWidgets('the last assistant turn shows the recovery status inline',
      (tester) async {
    await tester.pumpWidget(
      _wrap(
        MessageView(
          message: _assistant(),
          activityDisplay: ActivityDisplay.autoCollapse,
          recoveryPhase: ChatRecoveryPhase.visible,
          serverRunning: true,
          isLast: true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('仍在生成，正在恢复…'), findsOneWidget);
  });

  testWidgets('an empty finished assistant turn can still be regenerated',
      (tester) async {
    await tester.pumpWidget(
      _wrap(
        MessageView(
          message: ChatMessage(
            id: 'empty-a',
            role: ChatRole.assistant,
            parts: const [TextPart('')],
            createdAt: DateTime(2026, 12, 31, 17, 54),
          ),
          activityDisplay: ActivityDisplay.autoCollapse,
          recoveryPhase: ChatRecoveryPhase.none,
          onRegenerate: (_) {},
        ),
      ),
    );

    expect(find.text('没有生成内容'), findsOneWidget);
    expect(find.byTooltip('重新生成'), findsOneWidget);
  });

  testWidgets('recovery is visible even without an assistant bubble',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageListView(
            messages: [
              ChatMessage(
                id: 'u1',
                role: ChatRole.user,
                parts: const [TextPart('问题')],
                createdAt: DateTime(2026, 12, 9),
              ),
            ],
            scrollController: controller,
            activityDisplay: ActivityDisplay.autoCollapse,
            recoveryPhase: ChatRecoveryPhase.coldStart,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('正在恢复完整回答…'), findsOneWidget);
  });
}
