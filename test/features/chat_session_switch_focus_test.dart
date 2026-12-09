import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/app/app.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/sessions/application/sessions_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'test-token';
}

class _StaticSessionsController extends SessionsController {
  // ignore: use_super_parameters
  _StaticSessionsController(
    Ref ref,
    AppBootstrap bootstrap,
    this.sessions,
  ) : super(ref, bootstrap) {
    state = SessionsState(sessions: sessions);
  }

  final List<ChatSession> sessions;

  @override
  Future<void> refresh({bool silent = false}) async {
    state = SessionsState(sessions: sessions);
  }
}

class _DelayedChatController extends ChatController {
  // ignore: use_super_parameters
  _DelayedChatController(Ref ref, AppBootstrap bootstrap)
      : super(ref, bootstrap);

  final Completer<void> sessionRequest = Completer<void>();

  @override
  Future<void> openSession(ChatSession session, {bool force = false}) async {
    state = state.copyWith(
      session: session,
      messages: const [],
      loading: true,
      clearError: true,
    );
    await sessionRequest.future;
    state = state.copyWith(loading: false);
  }
}

void main() {
  late AppBootstrap bootstrap;
  late ServerProfile profile;
  late ChatSession session;
  late _DelayedChatController chatController;

  setUp(() async {
    profile = const ServerProfile(
      id: 'p1',
      name: 'Home',
      baseUrl: 'http://127.0.0.1:6185',
      username: 'admin',
    );
    session = ChatSession(
      id: 'session-1',
      title: '会话一',
      updatedAt: DateTime(2026, 12, 7, 12),
    );
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([profile.toJson()]),
      'astrbot_active_profile_v1': 'p1',
    });
    bootstrap = await AppBootstrap.load();
  });

  FocusNode composerFocus(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).focusNode!;

  testWidgets(
      'switching conversations opens the IME before the session request ends',
      (tester) async {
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
            (ref) => _StaticSessionsController(ref, bootstrap, [session]),
          ),
          chatControllerProvider.overrideWith((ref) {
            chatController = _DelayedChatController(ref, bootstrap);
            return chatController;
          }),
        ],
        child: const OhMyAstrBotApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    final focus = composerFocus(tester);
    expect(focus.hasFocus, isTrue);
    final navigator = tester.widget<Navigator>(find.byType(Navigator).first);
    expect(navigator.pages.last, isA<NoTransitionPage<void>>());

    // The user dismissed the keyboard before opening the drawer.
    focus.unfocus();
    tester.testTextInput.hide();
    await tester.pump();
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.tap(find.byTooltip('会话列表'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(session.displayTitle).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // The network request is still pending, but the IME is already opening.
    expect(chatController.sessionRequest.isCompleted, isFalse);
    expect(focus.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);

    chatController.sessionRequest.complete();
    await tester.pumpAndSettle();
    expect(find.text(session.displayTitle), findsWidgets);
    expect(composerFocus(tester).hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });
}
