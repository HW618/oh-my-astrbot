import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:oh_my_astrbot/app/navigation.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/features/artifact/presentation/artifact_screen.dart';
import 'package:oh_my_astrbot/features/config_manager/presentation/config_ai_screen.dart';
import 'package:oh_my_astrbot/features/config_manager/presentation/config_manager_screen.dart';
import 'package:oh_my_astrbot/features/config_manager/presentation/plugin_config_form_screen.dart';
import 'package:oh_my_astrbot/features/config_manager/presentation/plugin_config_list_screen.dart';
import 'package:oh_my_astrbot/features/chat/presentation/chat_screen.dart';
import 'package:oh_my_astrbot/features/market/presentation/plugin_detail_screen.dart';
import 'package:oh_my_astrbot/features/market/presentation/plugin_market_screen.dart';
import 'package:oh_my_astrbot/features/onboarding/presentation/connect_page.dart';
import 'package:oh_my_astrbot/features/ops_panel/presentation/ops_panel_screen.dart';
import 'package:oh_my_astrbot/features/persona_manager/presentation/persona_detail_screen.dart';
import 'package:oh_my_astrbot/features/persona_manager/presentation/persona_editor_screen.dart';
import 'package:oh_my_astrbot/features/persona_manager/presentation/persona_list_screen.dart';
import 'package:oh_my_astrbot/features/settings/presentation/settings_screen.dart';

/// The conversation surface owns the IME. A page slide would compete with the
/// keyboard animation, so both chat paths reuse one instantly-replaced page.
NoTransitionPage<void> _chatPage() => const NoTransitionPage<void>(
      key: ValueKey<String>('chat-page'),
      child: ChatScreen(),
    );

/// Central route configuration for the application.
final appRouterProvider = Provider<GoRouter>((ref) {
  final hasProfile = ref.read(profilesControllerProvider).hasActiveProfile;
  return GoRouter(
    initialLocation: hasProfile ? '/chat' : '/connect',
    observers: [routeObserver, chatOverlayObserver],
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
        pageBuilder: (context, state) => _chatPage(),
      ),
      GoRoute(
        path: '/chat/:sessionId',
        name: 'chat-session',
        pageBuilder: (context, state) => _chatPage(),
      ),
      GoRoute(
        path: '/ops',
        name: 'ops',
        builder: (context, state) => OpsPanelScreen(
          initialTab: state.uri.queryParameters['tab'],
        ),
      ),
      GoRoute(
        path: '/settings',
        name: 'settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/config-manager',
        name: 'config-manager',
        builder: (context, state) => const ConfigManagerScreen(),
      ),
      GoRoute(
        path: '/config-ai',
        name: 'config-ai',
        builder: (context, state) => ConfigAiScreen(
          from: state.uri.queryParameters['from'],
        ),
      ),
      GoRoute(
        path: '/config-plugins',
        name: 'config-plugins',
        builder: (context, state) => PluginConfigListScreen(
          from: state.uri.queryParameters['from'],
        ),
      ),
      GoRoute(
        path: '/plugin-config',
        name: 'plugin-config',
        builder: (context, state) => PluginConfigFormScreen(
          pluginId: state.uri.queryParameters['plugin'] ?? '',
          from: state.uri.queryParameters['from'],
        ),
      ),
      GoRoute(
        path: '/market',
        name: 'market',
        builder: (context, state) => const PluginMarketScreen(),
      ),
      GoRoute(
        path: '/market/detail',
        name: 'market-detail',
        builder: (context, state) => PluginDetailScreen(
          marketKey: state.uri.queryParameters['key'] ?? '',
        ),
      ),
      GoRoute(
        path: '/personas',
        name: 'personas',
        builder: (context, state) => const PersonaListScreen(),
      ),
      GoRoute(
        path: '/personas/detail',
        name: 'personas-detail',
        builder: (context, state) => PersonaDetailScreen(
          personaId: state.uri.queryParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        path: '/personas/editor',
        name: 'personas-editor',
        builder: (context, state) => PersonaEditorScreen(
          personaId: state.uri.queryParameters['id'],
        ),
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
