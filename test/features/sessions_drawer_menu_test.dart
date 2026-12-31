import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/features/sessions/application/sessions_controller.dart';
import 'package:oh_my_astrbot/features/sessions/presentation/sessions_drawer.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentSessionsController extends SessionsController {
  // ignore: use_super_parameters
  _SilentSessionsController(Ref ref, AppBootstrap bootstrap)
      : super(ref, bootstrap);

  @override
  Future<void> refresh({bool silent = false}) async {}
}

void main() {
  testWidgets('drawer shows persona manager above market and opens it',
      (tester) async {
    const profile = ServerProfile(
      id: 'profile-menu',
      name: 'Home',
      baseUrl: 'http://127.0.0.1:6185',
      username: 'admin',
    );
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([profile.toJson()]),
      'astrbot_active_profile_v1': profile.id,
    });
    final bootstrap = await AppBootstrap.load();

    final router = GoRouter(
      initialLocation: '/chat',
      routes: [
        GoRoute(
          path: '/chat',
          builder: (context, state) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => context.push('/drawer'),
                child: const Text('打开抽屉'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/drawer',
          builder: (context, state) => Scaffold(
            body: SessionsDrawer(
              onOpenSession: (_) {},
              onNewChat: () {},
            ),
          ),
        ),
        GoRoute(
          path: '/personas',
          builder: (context, state) => const Scaffold(
            body: Text('personas-stub'),
          ),
        ),
        GoRoute(
          path: '/market',
          builder: (context, state) => const Scaffold(
            body: Text('market-stub'),
          ),
        ),
        GoRoute(
          path: '/ops',
          builder: (context, state) => const Scaffold(
            body: Text('ops-stub'),
          ),
        ),
        GoRoute(
          path: '/config-manager',
          builder: (context, state) => const Scaffold(
            body: Text('config-manager-stub'),
          ),
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) => const Scaffold(
            body: Text('settings-stub'),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bootstrapProvider.overrideWithValue(bootstrap),
          sessionsControllerProvider.overrideWith(
            (ref) => _SilentSessionsController(ref, bootstrap),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开抽屉'));
    await tester.pumpAndSettle();

    final personaY = tester.getTopLeft(find.text('人格管理')).dy;
    final marketY = tester.getTopLeft(find.text('插件市场')).dy;
    final opsY = tester.getTopLeft(find.text('轻运维')).dy;
    final configY = tester.getTopLeft(find.text('配置管理')).dy;
    final settingsY = tester.getTopLeft(find.text('设置')).dy;
    expect(personaY, lessThan(marketY));
    expect(marketY, lessThan(opsY));
    expect(opsY, lessThan(configY));
    expect(configY, lessThan(settingsY));

    await tester.tap(find.text('人格管理'));
    await tester.pumpAndSettle();

    expect(find.text('personas-stub'), findsOneWidget);
  });
}
