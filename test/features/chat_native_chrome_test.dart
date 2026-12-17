import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/navigation.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/chat/application/command_catalog.dart';
import 'package:oh_my_astrbot/features/chat/presentation/chat_screen.dart';
import 'package:oh_my_astrbot/features/chat/presentation/native_chat_chrome.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/command_palette.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/composer.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/message_view.dart';
import 'package:oh_my_astrbot/features/sessions/application/sessions_controller.dart';
import 'package:oh_my_astrbot/features/sessions/presentation/sessions_drawer.dart';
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

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

ResponseBody _sse(Stream<List<int>> bytes) => ResponseBody(
      bytes.map(Uint8List.fromList),
      200,
      headers: {
        Headers.contentTypeHeader: ['text/event-stream'],
      },
    );

Future<void> _sendNativeCall(
  WidgetTester tester,
  MethodChannel channel,
  String method, [
  Object? arguments,
]) async {
  final ByteData message = const StandardMethodCodec().encodeMethodCall(
    MethodCall(method, arguments),
  );
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    channel.name,
    message,
    (_) {},
  );
}

void main() {
  late AppBootstrap bootstrap;
  late ServerProfile profile;
  late List<ChatMessage> messages;

  setUp(() async {
    profile = const ServerProfile(
      id: 'p1',
      name: 'Home',
      baseUrl: 'http://127.0.0.1:6185',
      username: 'admin',
    );
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([profile.toJson()]),
      'astrbot_active_profile_v1': 'p1',
    });
    bootstrap = await AppBootstrap.load();
    messages = [
      for (var i = 0; i < 12; i++)
        ChatMessage(
          id: 'm$i',
          role: i.isEven ? ChatRole.user : ChatRole.assistant,
          parts: [TextPart('消息内容第 $i 条')],
          createdAt: DateTime(2026, 12, 9, 10, i),
        ),
    ];
  });

  testWidgets(
      'ChatScreen, MessageListView, and Composer do not rebuild on viewInsets animation',
      (tester) async {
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
    // Let initial focus retry settle so we isolate pure viewInsets animation frames.
    await tester.pump(const Duration(seconds: 12));

    final initialComposerWidget = tester.widget<Composer>(find.byType(Composer));
    final initialListWidget =
        tester.widget<MessageListView>(find.byType(MessageListView));

    for (final inset in [80.0, 160.0, 240.0, 320.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pump();
      expect(
        identical(
          tester.widget<Composer>(find.byType(Composer)),
          initialComposerWidget,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<MessageListView>(find.byType(MessageListView)),
          initialListWidget,
        ),
        isTrue,
      );
    }
  });

  testWidgets('fallback bottom inset respects max(viewInsets, viewPadding)',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    tester.view.padding = const FakeViewPadding(bottom: 24);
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

    expect(tester.getBottomLeft(find.byType(Composer)).dy, closeTo(776.0, 0.1));

    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pump();
    expect(tester.getBottomLeft(find.byType(Composer)).dy, closeTo(480.0, 0.1));

    await tester.pump(const Duration(seconds: 12));
  });

  testWidgets(
      'native chat chrome bridges input, command palette, metrics, overlays, and send',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const channel = MethodChannel('test/native_chat_chrome');
    final recordedCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        recordedCalls.add(call);
        if (call.method == 'attach') {
          return true;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
    });

    final adapter = _FakeAdapter((options) async {
      if (options.method == 'GET' && options.path == '/chat/sessions/new') {
        return _json(200, {
          'status': 'ok',
          'data': {'session_id': 's1'},
        });
      }
      if (options.method == 'POST' && options.path == '/chat') {
        return _sse(
          Stream<List<int>>.fromIterable([
            utf8.encode('data: {"type":"plain","data":"ok"}\n\n'),
            utf8.encode('data: [DONE]\n\n'),
          ]),
        );
      }
      throw StateError('unexpected ${options.method} ${options.path}');
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = adapter;
    final client = AstrBotApiClient(
      profile: profile,
      tokenProvider: _FakeTokenProvider(),
      dio: dio,
    );

    final bridge = NativeChatChromeBridge(channel: channel, enabled: true);
    addTearDown(bridge.dispose);

    final navigatorKey = GlobalKey<NavigatorState>();
    const catalog = CommandCatalog(
      commands: [
        ChatCommand(
          name: 'help',
          description: 'Show help',
          plugin: 'core',
        ),
      ],
      skills: [],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bootstrapProvider.overrideWithValue(bootstrap),
          apiClientProvider.overrideWith((ref) async => client),
          sessionsControllerProvider.overrideWith(
            (ref) => _SilentSessionsController(ref, bootstrap),
          ),
          commandCatalogProvider.overrideWith((ref) async => catalog),
          chatControllerProvider.overrideWith(
            (ref) => _SeededChatController(ref, bootstrap, messages),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          navigatorKey: navigatorKey,
          navigatorObservers: [routeObserver, chatOverlayObserver],
          home: ChatScreen(chromeBridge: bridge),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // Native chrome mode must not mount a competing Flutter TextField.
    expect(
      find.descendant(
        of: find.byType(ChatScreen),
        matching: find.byType(TextField),
      ),
      findsNothing,
    );
    // Mirror stays mounted for overlay scrims, but is offstage while native
    // chrome covers it (avoids a ghost border above the input).
    expect(
      find.byType(ComposerVisualMirror, skipOffstage: false),
      findsOneWidget,
    );
    expect(
      tester
          .widgetList<Offstage>(
            find.ancestor(
              of: find.byType(ComposerVisualMirror, skipOffstage: false),
              matching: find.byType(Offstage, skipOffstage: false),
            ),
          )
          .any((widget) => widget.offstage),
      isTrue,
    );
    // The full-screen stack holds only positioned children plus the collapsed
    // palette placeholder. It must keep the viewport size instead of shrinking
    // to the placeholder's 0x0 bounds.
    expect(tester.getSize(find.byType(MessageListView)), const Size(400, 800));
    expect(
      recordedCalls.any(
        (call) =>
            call.method == 'setChromeActive' &&
            (call.arguments as Map)['active'] == true,
      ),
      isTrue,
    );
    expect(
      recordedCalls.any((call) => call.method == 'focusComposer'),
      isTrue,
    );

    // 1. Native onTextChanged('/he') opens CommandPalette without echoing setText.
    recordedCalls.clear();
    await _sendNativeCall(tester, channel, 'onTextChanged', '/he');
    await tester.pump();
    await tester.pump();
    expect(find.byType(CommandPalette), findsOneWidget);
    await tester.pump();
    expect(find.text('/help'), findsOneWidget);
    expect(recordedCalls.where((c) => c.method == 'setText'), isEmpty);

    // 2. Tapping a command sends programmatic setText and focuses native composer.
    await tester.tap(find.text('/help'));
    await tester.pump();
    await tester.pump();
    expect(
      recordedCalls.any(
        (call) =>
            call.method == 'setText' &&
            (call.arguments as Map)['text'] == '/help ',
      ),
      isTrue,
    );
    expect(
      recordedCalls.any((call) => call.method == 'focusComposer'),
      isTrue,
    );
    expect(find.byType(CommandPalette), findsNothing);

    // 3. onMetricsChanged updates MessageListView top & bottom padding cleanly.
    await _sendNativeCall(tester, channel, 'onMetricsChanged', {
      'topBarHeightDp': 88.0,
      'composerHeightDp': 96.0,
      'navBarBottomDp': 24.0,
      'settledImeShiftDp': 296.0,
      'imeVisible': true,
    });
    await tester.pump();
    final listView = tester.widget<ListView>(
      find.descendant(
        of: find.byType(MessageListView),
        matching: find.byType(ListView),
      ),
    );
    expect(
      listView.padding,
      const EdgeInsets.fromLTRB(16, 12 + 88 + 296, 16, 10 + 96),
    );

    // 4. Opening SessionsDrawer hides native chrome; closing restores it.
    recordedCalls.clear();
    await _sendNativeCall(tester, channel, 'onMenuTap');
    await tester.pump();
    expect(find.byType(SessionsDrawer), findsOneWidget);
    expect(
      recordedCalls.any(
        (call) =>
            call.method == 'setChromeActive' &&
            (call.arguments as Map)['active'] == false,
      ),
      isTrue,
    );

    recordedCalls.clear();
    navigatorKey.currentState!.pop();
    await tester.pump();
    expect(find.byType(SessionsDrawer), findsNothing);
    expect(
      recordedCalls.any(
        (call) =>
            call.method == 'setChromeActive' &&
            (call.arguments as Map)['active'] == true,
      ),
      isTrue,
    );

    // 5. Pushing another PageRoute hides native chrome; popping restores it.
    recordedCalls.clear();
    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('settings')),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      recordedCalls.any(
        (call) =>
            call.method == 'setChromeActive' &&
            (call.arguments as Map)['active'] == false,
      ),
      isTrue,
    );

    recordedCalls.clear();
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(
      recordedCalls.any(
        (call) =>
            call.method == 'setChromeActive' &&
            (call.arguments as Map)['active'] == true,
      ),
      isTrue,
    );

    // 6. Native onSend submits message, clears native text, and hides keyboard.
    recordedCalls.clear();
    await _sendNativeCall(tester, channel, 'onSend', 'hello astrbot');
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(
      recordedCalls.any(
        (call) =>
            call.method == 'setText' && (call.arguments as Map)['text'] == '',
      ),
      isTrue,
    );
    expect(
      recordedCalls.any(
        (call) =>
            call.method == 'hideKeyboard' &&
            (call.arguments as Map)['clearFocus'] == true,
      ),
      isTrue,
    );

    // Let draft timer settle before test teardown.
    await tester.pump(const Duration(seconds: 1));
  });
}
