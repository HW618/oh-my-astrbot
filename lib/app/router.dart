import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/features/artifact/presentation/artifact_screen.dart';
import 'package:oh_my_astrbot/features/chat/presentation/chat_screen.dart';
import 'package:oh_my_astrbot/features/onboarding/presentation/connect_page.dart';
import 'package:oh_my_astrbot/features/ops_panel/presentation/ops_panel_screen.dart';
import 'package:oh_my_astrbot/features/settings/presentation/settings_screen.dart';

/// Central route configuration for the application.
final appRouterProvider = Provider<GoRouter>((ref) {
  final hasProfile = ref.read(profilesControllerProvider).hasActiveProfile;
  return GoRouter(
    initialLocation: hasProfile ? '/chat' : '/connect',
    redirect: (context, state) {
      final connected = ref.read(profilesControllerProvider).hasActiveProfile;
      if (!connected && state.matchedLocation != '/connect') {
        return '/connect';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/connect',
        name: 'connect',
        builder: (context, state) {
          final extra = state.extra;
          return ConnectPage(
            editing: extra is ServerProfile ? extra : null,
          );
        },
      ),
      GoRoute(
        path: '/chat',
        name: 'chat',
        builder: (context, state) => const ChatScreen(),
      ),
      GoRoute(
        path: '/chat/:sessionId',
        name: 'chat-session',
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
      GoRoute(
        path: '/artifact',
        name: 'artifact',
        builder: (context, state) {
          final extra = state.extra;
          return ArtifactScreen(
            artifact: extra is ArtifactDocument ? extra : null,
          );
        },
      ),
    ],
  );
});
