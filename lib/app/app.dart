import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/router.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';

/// Root widget for the Oh My AstrBot mobile application.
class OhMyAstrBotApp extends ConsumerWidget {
  const OhMyAstrBotApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    return MaterialApp.router(
      title: 'Oh My AstrBot',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      routerConfig: router,
    );
  }
}
