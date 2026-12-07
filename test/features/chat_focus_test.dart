import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/app/navigation.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/features/chat/presentation/chat_screen.dart';
import 'package:oh_my_astrbot/features/sessions/application/sessions_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'test-token';
}

/// Avoids network calls during the widget test while keeping the real
/// [SessionsController] state shape.
class _SilentSessionsController extends SessionsController {
  // The super constructor exposes library-private positional parameters, so
  // super-parameters cannot be used from this test library.
  // ignore: use_super_parameters
  _SilentSessionsController(Ref ref, AppBootstrap bootstrap)
      : super(ref, bootstrap);

  @override
  Future<void> refresh({bool silent = false}) async {}
}

void main() {
  late AppBootstrap bootstrap;
  late ServerProfile profile;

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
  });

  Future<void> pumpChat(
    WidgetTester tester, {
    GlobalKey<NavigatorState>? navigatorKey,
    List<NavigatorObserver> observers = const [],
    bool settle = true,
  }) async {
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
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          navigatorKey: navigatorKey,
          navigatorObservers: observers,
          home: const ChatScreen(),
        ),
      ),
    );
    // Let post-frame focus run; optionally let the focus retry and the draft
    // timer settle.
    await tester.pump();
    if (settle) {
      await tester.pump(const Duration(milliseconds: 600));
    }
  }

  FocusNode composerFocus(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).focusNode!;

  testWidgets('composer is focused and the IME opens on chat entry',
      (tester) async {
    await pumpChat(tester);

    expect(composerFocus(tester).hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('pushing a page releases focus and the IME', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await pumpChat(
      tester,
      navigatorKey: navigatorKey,
      observers: [routeObserver],
    );
    final focus = composerFocus(tester);
    expect(focus.hasFocus, isTrue);

    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('settings')),
      ),
    );
    await tester.pumpAndSettle();

    expect(focus.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('returning to the chat focuses the composer again',
      (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await pumpChat(
      tester,
      navigatorKey: navigatorKey,
      observers: [routeObserver],
    );
    final focus = composerFocus(tester);

    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('settings')),
      ),
    );
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);

    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));

    expect(focus.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('returning to the chat reopens the IME after it was dismissed',
      (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await pumpChat(
      tester,
      navigatorKey: navigatorKey,
      observers: [routeObserver],
    );
    final focus = composerFocus(tester);

    // The user put the keyboard away, then opened Settings.
    focus.unfocus();
    await tester.pump();
    expect(focus.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);

    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('settings')),
      ),
    );
    await tester.pumpAndSettle();

    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));

    expect(focus.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  test('Android pages swap without a transition duration', () {
    final builder =
        AppTheme.light.pageTransitionsTheme.builders[TargetPlatform.android]!;
    expect(builder.transitionDuration, Duration.zero);
    expect(builder.reverseTransitionDuration, Duration.zero);
  });

  testWidgets('returning from a page reopens the IME immediately',
      (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await pumpChat(
      tester,
      navigatorKey: navigatorKey,
      observers: [routeObserver],
    );

    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('settings')),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);

    navigatorKey.currentState!.pop();
    // The route must not sit on screen while a transition reverses: the chat
    // is current again within a frame and the IME show goes out right away.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(composerFocus(tester).hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('a lost initial IME show is retried', (tester) async {
    await pumpChat(tester, settle: false);
    expect(tester.testTextInput.isVisible, isTrue);

    // Simulate Android dropping the first show request because the window had
    // not gained input focus yet: the field stays focused but the IME closes.
    tester.testTextInput.hide();
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.pump(const Duration(milliseconds: 600));

    expect(composerFocus(tester).hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('keeps retrying the IME while Android drops the show requests',
      (tester) async {
    await pumpChat(tester, settle: false);
    expect(tester.testTextInput.isVisible, isTrue);

    // Android ignores show requests until the window is served by the IME.
    // Simulate a window that takes a few seconds before it accepts them.
    for (var i = 0; i < 20; i++) {
      tester.testTextInput.hide();
      await tester.pump(const Duration(milliseconds: 150));
    }

    // Stop dropping: the next retry should stick.
    await tester.pump(const Duration(seconds: 2));
    expect(composerFocus(tester).hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);

    // The retry train is bounded: once it has given up, hiding the keyboard
    // stays hidden instead of popping it back up.
    await tester.pump(const Duration(seconds: 20));
    tester.testTextInput.hide();
    await tester.pump(const Duration(seconds: 2));
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('retries stop once the user moves focus away', (tester) async {
    await pumpChat(tester, settle: false);

    // The user dismissed the keyboard and tapped somewhere else before the
    // window was ready; the retry train must not steal focus back.
    final focus = composerFocus(tester);
    tester.testTextInput.hide();
    focus.unfocus();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.pump(const Duration(seconds: 3));

    expect(focus.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
  });
}
