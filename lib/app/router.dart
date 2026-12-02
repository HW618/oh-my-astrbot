import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:oh_my_astrbot/features/chat/presentation/chat_screen.dart';
import 'package:oh_my_astrbot/features/onboarding/presentation/onboarding_screen.dart';
import 'package:oh_my_astrbot/features/ops_panel/presentation/ops_panel_screen.dart';
import 'package:oh_my_astrbot/features/settings/presentation/settings_screen.dart';

/// Central route configuration for the application.
final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/chat',
    routes: [
      GoRoute(
        path: '/onboarding',
        name: 'onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/chat',
        name: 'chat',
        builder: (context, state) => const ChatScreen(),
      ),
      GoRoute(
        path: '/ops',
        name: 'ops',
        builder: (context, state) => const OpsPanelScreen(),
      ),
      GoRoute(
        path: '/settings',
        name: 'settings',
        builder: (context, state) => const SettingsScreen(),
      ),
    ],
  );
});
