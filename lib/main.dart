import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/app.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final bootstrap = await AppBootstrap.load();
    runApp(
      ProviderScope(
        overrides: [bootstrapProvider.overrideWithValue(bootstrap)],
        child: const OhMyAstrBotApp(),
      ),
    );
  } catch (error) {
    runApp(_BootstrapFailureApp(error: error));
  }
}

/// Minimal fallback shown when local storage cannot be opened, so the user
/// gets a readable error instead of a blank window.
class _BootstrapFailureApp extends StatelessWidget {
  const _BootstrapFailureApp({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFFFAF9F5),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 40,
                  color: Color(0xFFB53333),
                ),
                const SizedBox(height: 14),
                const Text(
                  '初始化失败',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF141413),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '$error',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.6,
                    color: Color(0xFF6E6C66),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
