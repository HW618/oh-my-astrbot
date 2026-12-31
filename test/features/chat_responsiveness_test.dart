import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/activity_display.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/chat/presentation/chat_screen.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/chat_activity.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/composer.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/empty_chat_view.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/message_view.dart';
import 'package:oh_my_astrbot/features/sessions/application/sessions_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'test-token';
}

class _SilentSessionsController extends SessionsController {
  // ignore: use_super_parameters
  _SilentSessionsController(Ref ref, AppBootstrap bootstrap)
      : super(ref, bootstrap);

  @override
  Future<void> refresh({bool silent = false}) async {}
}

class _SeededChatController extends ChatController {
  // ignore: use_super_parameters
  _SeededChatController(
    Ref ref,
    AppBootstrap bootstrap,
    List<ChatMessage> initialMessages,
  ) : super(ref, bootstrap) {
    state = state.copyWith(messages: initialMessages);
  }
}

void main() {
  test('all platforms disable page transition and ink sparkle animations', () {
    expect(AppTheme.light.splashFactory, NoSplash.splashFactory);
    expect(AppTheme.dark.splashFactory, NoSplash.splashFactory);
    for (final platform in TargetPlatform.values) {
      final builder = AppTheme.light.pageTransitionsTheme.builders[platform]!;
      expect(builder.transitionDuration, Duration.zero);
      expect(builder.reverseTransitionDuration, Duration.zero);
    }
  });

  testWidgets('MessageListView and Composer resize synchronously with viewInsets',
      (tester) async {
    const profile = ServerProfile(
      id: 'p1',
      name: 'Home',
      baseUrl: 'http://127.0.0.1:6185',
      username: 'admin',
    );
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([profile.toJson()]),
      'astrbot_active_profile_v1': 'p1',
    });
    final bootstrap = await AppBootstrap.load();
    final messages = [
      for (var i = 0; i < 16; i++)
        ChatMessage(
          id: 'm$i',
          role: i.isEven ? ChatRole.user : ChatRole.assistant,
          parts: [TextPart('消息内容第 $i 条，用于验证键盘弹出时的同步布局。')],
          createdAt: DateTime(2026, 12, 9, 10, i),
        ),
    ];

    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bootstrapProvider.overrideWithValue(bootstrap),
          apiClientProvider.overrideWith(
            (ref) async => AstrBotApiClient(
              profile: profile,
              tokenProvider: _FakeTokenProvider(),
            ),
          ),
          sessionsControllerProvider.overrideWith(
            (ref) => _SilentSessionsController(ref, bootstrap),
          ),
          chatControllerProvider.overrideWith(
            (ref) => _SeededChatController(ref, bootstrap, messages),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const ChatScreen(),
        ),
      ),
    );
    await tester.pump();

    // No per-message SelectableText (EditableText) inside the message list.
    expect(
      find.descendant(
        of: find.byType(MessageListView),
        matching: find.byType(SelectableText),
      ),
      findsNothing,
    );
    expect(find.byType(SelectionArea), findsOneWidget);

    // Latest message is immediately visible on frame 1 at the bottom.
    final lastMsgFinder = find.textContaining('消息内容第 15 条');
    expect(lastMsgFinder, findsOneWidget);
    final composerFinder = find.byType(Composer);
    expect(
      tester.getBottomLeft(lastMsgFinder).dy,
      lessThanOrEqualTo(tester.getTopLeft(composerFinder).dy),
    );

    // Simulate keyboard opening frame-by-frame: the latest message moves up
    // on the exact same frame as the composer without waiting for any timer.
    for (final inset in [100.0, 200.0, 320.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pump();
      expect(
        tester.getBottomLeft(lastMsgFinder).dy,
        lessThanOrEqualTo(tester.getTopLeft(composerFinder).dy),
      );
    }

    // Drain any pending focus retry timers cleanly.
    await tester.pump(const Duration(seconds: 12));
  });

  testWidgets('EmptyChatView uses reverse scrolling without LayoutBuilder',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: EmptyChatView(
            profileName: 'Home',
            modelLabel: 'claude',
            onSuggestion: (_) {},
          ),
        ),
      ),
    );

    final scrollView = tester.widget<SingleChildScrollView>(
      find.byType(SingleChildScrollView),
    );
    expect(scrollView.reverse, isTrue);
    expect(find.text('NEW CONVERSATION'), findsNothing);
    expect(find.text('新对话'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(EmptyChatView),
        matching: find.byType(LayoutBuilder),
      ),
      findsNothing,
    );
  });

  testWidgets('Composer and ChatActivityGroup have zero layout animations',
      (tester) async {
    final controller = TextEditingController();
    final focusNode = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Column(
            children: [
              const ChatActivityGroup(
                activity: ChatActivity(
                  steps: [
                    ActivityStep.reasoning(key: 'r1', text: '思考过程'),
                  ],
                ),
                streaming: false,
                display: ActivityDisplay.autoCollapse,
              ),
              Composer(
                controller: controller,
                focusNode: focusNode,
                sending: false,
                attachments: const [],
                onChanged: (_) {},
                onSend: (_, __) {},
                onStop: () {},
                onPickImage: () {},
                onPickCamera: () {},
                onPickFile: () {},
                onRemoveAttachment: (_) {},
                onMic: () {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(AnimatedSwitcher), findsNothing);
    expect(find.byType(AnimatedSize), findsNothing);
    expect(find.byType(AnimatedRotation), findsNothing);

    await tester.tap(find.textContaining('思考与工具'));
    await tester.pump();
    expect(find.text('思考'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'hello');
    await tester.pump();
    expect(find.byTooltip('发送'), findsOneWidget);
  });
}
