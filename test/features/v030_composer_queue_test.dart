import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/features/chat/domain/queued_prompt.dart';
import 'package:oh_my_astrbot/features/chat/presentation/native_chat_chrome.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/composer.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/queue_summary_bar.dart';
import 'package:oh_my_astrbot/features/config_manager/presentation/schema_form.dart';
import 'package:flutter/services.dart';

void main() {
  testWidgets('composer shows enqueue and stop while sending with content',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controller = TextEditingController(text: 'next');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    var enqueued = false;
    var stopped = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Composer(
            controller: controller,
            focusNode: focus,
            sending: true,
            attachments: const [],
            onChanged: (_) {},
            onSend: (_, __) {},
            onStop: () => stopped = true,
            onPickImage: () {},
            onPickCamera: () {},
            onPickFile: () {},
            onRemoveAttachment: (_) {},
            onMic: () {},
            onEnqueue: () => enqueued = true,
            canEnqueue: true,
          ),
        ),
      ),
    );

    expect(find.byTooltip('加入队列'), findsOneWidget);
    expect(find.byTooltip('停止生成'), findsOneWidget);
    await tester.tap(find.byTooltip('加入队列'));
    await tester.tap(find.byTooltip('停止生成'));
    expect(enqueued, isTrue);
    expect(stopped, isTrue);
  });

  testWidgets('queue bar shows order, attachment count, edit and delete',
      (tester) async {
    QueuedPrompt? edited;
    QueuedPrompt? deleted;
    final items = [
      QueuedPrompt(
        id: 'q-1',
        profileId: 'p1',
        sessionId: 's1',
        text: 'hello',
        attachments: const [],
        createdAt: DateTime.utc(2026, 12, 30),
        seq: 1,
      ),
      QueuedPrompt(
        id: 'q-2',
        profileId: 'p1',
        sessionId: 's1',
        text: 'photo',
        attachments: const [
          AttachmentRef(id: 'a1', name: 'a.png'),
        ],
        createdAt: DateTime.utc(2026, 12, 30, 0, 0, 1),
        seq: 2,
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: QueueSummaryBar(
            items: items,
            phase: QueuePhase.paused,
            pauseReason: '已停止生成，队列已暂停。',
            onEdit: (item) => edited = item,
            onDelete: (item) => deleted = item,
            onContinue: () {},
          ),
        ),
      ),
    );
    expect(find.text('待发送 2'), findsOneWidget);
    expect(find.textContaining('1 个附件'), findsOneWidget);
    expect(find.text('继续队列'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.edit_outlined).first);
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    expect(edited?.id, 'q-1');
    expect(deleted?.id, 'q-2');
  });

  test('native chrome channel sends canEnqueue and queue snapshot', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('test/native_queue');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'attach') {
        return true;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final bridge = NativeChatChromeBridge(channel: channel, enabled: true);
    addTearDown(bridge.dispose);
    expect(await bridge.attach(), isTrue);
    await bridge.updateComposerState(
      sending: true,
      listening: false,
      enabled: true,
      hintText: '继续追问…',
      attachments: const [],
      canEnqueue: true,
      queue: [
        QueuedPrompt(
          id: 'q-1',
          profileId: 'p1',
          sessionId: 's1',
          text: 'queued',
          attachments: const [],
          createdAt: DateTime.utc(2026, 12, 30),
          seq: 1,
        ),
      ],
      queuePhase: QueuePhase.paused,
      queuePauseReason: '冷启动后队列已暂停，请确认后继续。',
    );
    final update = calls.lastWhere((call) => call.method == 'updateComposerState');
    final args = Map<Object?, Object?>.from(update.arguments as Map);
    expect(args['canEnqueue'], isTrue);
    expect(args['queuePhase'], 'paused');
    expect((args['queue'] as List).single['summary'], 'queued');

    String? enqueued;
    bridge.onEnqueue = (text) => enqueued = text;
    final message = const StandardMethodCodec().encodeMethodCall(
      const MethodCall('onEnqueue', 'queued'),
    );
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(channel.name, message, (_) {});
    expect(enqueued, 'queued');
  });

  testWidgets('schema form masks secrets until explicit reveal', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: SchemaForm(
            fields: [
              SchemaField(
                path: 'provider_settings.websearch_tavily_key',
                label: 'Tavily Key',
                secret: true,
              ),
            ],
            values: {
              'provider_settings.websearch_tavily_key': ['tvly-secret'],
            },
            onChanged: _noop,
          ),
        ),
      ),
    );
    expect(find.text('••••••••'), findsOneWidget);
    expect(find.textContaining('tvly-secret'), findsNothing);
    expect(find.text('查看/编辑'), findsOneWidget);
    expect(find.text('provider_settings.websearch_tavily_key'), findsNothing);
  });
}

void _noop(String path, dynamic value) {}
