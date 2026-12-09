import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';

/// Claude-inspired warm paper theme system.
abstract final class AppTheme {
  static const serifFallback = <String>[
    'Iowan Old Style',
    'Charter',
    'Songti SC',
    'Noto Serif SC',
    'Georgia',
  ];

  static const sansFallback = <String>[
    'SF Pro Text',
    'PingFang SC',
    'Noto Sans SC',
    'system-ui',
  ];

  static const monoFallback = <String>[
    'SF Mono',
    'JetBrains Mono',
    'Roboto Mono',
    'Menlo',
  ];

  static final ThemeData light = _build(Brightness.light, AppColors.light);

  static final ThemeData dark = _build(Brightness.dark, AppColors.dark);

  static TextStyle serif({
    double size = 28,
    FontWeight weight = FontWeight.w500,
    Color? color,
    double height = 1.2,
    double letterSpacing = -0.3,
  }) =>
      TextStyle(
        fontSize: size,
        fontWeight: weight,
        height: height,
        letterSpacing: letterSpacing,
        color: color,
        fontFamilyFallback: serifFallback,
      );

  static TextStyle mono({
    double size = 12,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double height = 1.5,
    double letterSpacing = 0,
  }) =>
      TextStyle(
        fontSize: size,
        fontWeight: weight,
        height: height,
        letterSpacing: letterSpacing,
        color: color,
        fontFamilyFallback: monoFallback,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static ThemeData _build(Brightness brightness, AppColors colors) {
    final scheme = ColorScheme.fromSeed(
      seedColor: colors.accent,
      brightness: brightness,
      primary: colors.accent,
      surface: colors.bg,
      error: colors.danger,
    ).copyWith(
      onPrimary: colors.onAccent,
      secondary: colors.accent,
      onSecondary: colors.onAccent,
      surface: colors.bg,
      onSurface: colors.ink,
      surfaceContainer: colors.surface,
      surfaceContainerHigh: colors.surfaceSoft,
      surfaceContainerHighest: colors.surfaceSoft,
      outline: colors.line,
      outlineVariant: colors.lineStrong,
      onSurfaceVariant: colors.muted,
      error: colors.danger,
      onError: colors.onAccent,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
    );
    final textTheme = base.textTheme
        .apply(bodyColor: colors.ink, displayColor: colors.ink)
        .copyWith(
          displayLarge: serif(
            size: 40,
            height: 1.1,
            letterSpacing: -1,
            color: colors.ink,
          ),
          displayMedium: serif(size: 34, color: colors.ink),
          displaySmall: serif(size: 30, color: colors.ink),
          headlineLarge: serif(size: 28, color: colors.ink),
          headlineMedium: serif(size: 24, color: colors.ink),
          headlineSmall: serif(size: 21, color: colors.ink),
          titleLarge: serif(size: 20, color: colors.ink),
          titleMedium: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
            height: 1.35,
            color: colors.ink,
            fontFamilyFallback: sansFallback,
          ),
          titleSmall: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            height: 1.35,
            color: colors.ink,
            fontFamilyFallback: sansFallback,
          ),
          bodyLarge: TextStyle(
            fontSize: 15.5,
            height: 1.65,
            color: colors.ink,
            fontFamilyFallback: sansFallback,
          ),
          bodyMedium: TextStyle(
            fontSize: 14,
            height: 1.6,
            color: colors.ink2,
            fontFamilyFallback: sansFallback,
          ),
          bodySmall: TextStyle(
            fontSize: 12,
            height: 1.5,
            color: colors.muted,
            fontFamilyFallback: sansFallback,
          ),
          labelLarge: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: colors.ink,
            fontFamilyFallback: sansFallback,
          ),
          labelMedium: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: colors.muted,
            fontFamilyFallback: sansFallback,
          ),
          labelSmall: mono(
            size: 10,
            letterSpacing: 1.1,
            color: colors.subtle,
          ),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: colors.bg,
      canvasColor: colors.bg,
      cardColor: colors.surface,
      dividerColor: colors.line,
      shadowColor: colors.shadow,
      splashFactory: InkSparkle.splashFactory,
      textTheme: textTheme,
      extensions: [colors],
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: colors.ink2, size: 22),
        titleTextStyle: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: colors.ink,
          fontFamilyFallback: sansFallback,
        ),
      ),
      iconTheme: IconThemeData(color: colors.ink2),
      dividerTheme:
          DividerThemeData(color: colors.line, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surface,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
        hintStyle: TextStyle(
          color: colors.subtle,
          fontSize: 14.5,
          fontFamilyFallback: sansFallback,
        ),
        labelStyle: TextStyle(color: colors.muted, fontSize: 13),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.accent, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.danger, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.accent,
          foregroundColor: colors.onAccent,
          minimumSize: const Size(64, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            fontFamilyFallback: sansFallback,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.ink,
          backgroundColor: colors.surface,
          minimumSize: const Size(64, 52),
          side: BorderSide(color: colors.line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            fontFamilyFallback: sansFallback,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.accent,
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            fontFamilyFallback: sansFallback,
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Color(0xFFFFFBF6)),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return colors.surfaceMuted;
          }
          if (states.contains(WidgetState.selected)) {
            return colors.accent;
          }
          return colors.lineStrong;
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.bg,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: colors.bg,
        modalBarrierColor: Colors.black.withValues(alpha: 0.42),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: colors.line),
        ),
        titleTextStyle: serif(size: 21, color: colors.ink),
        contentTextStyle: TextStyle(
          fontSize: 14.5,
          height: 1.6,
          color: colors.ink2,
          fontFamilyFallback: sansFallback,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.codeBg,
        contentTextStyle: TextStyle(
          color: colors.codeFg,
          fontSize: 13.5,
          fontFamilyFallback: sansFallback,
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      cardTheme: CardThemeData(
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: colors.line),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.surfaceSoft,
        selectedColor: colors.ink,
        disabledColor: colors.surfaceMuted,
        labelStyle: TextStyle(
          color: colors.ink2,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          fontFamilyFallback: sansFallback,
        ),
        secondaryLabelStyle: TextStyle(
          color: colors.bg,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          fontFamilyFallback: sansFallback,
        ),
        side: BorderSide(color: colors.line),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colors.accent,
        linearTrackColor: colors.surfaceSoft,
        circularTrackColor: colors.surfaceSoft,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colors.line),
        ),
        textStyle: TextStyle(
          color: colors.ink,
          fontSize: 14,
          fontFamilyFallback: sansFallback,
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.codeBg,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: TextStyle(color: colors.codeFg, fontSize: 12),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          // Android runs next to a system IME that animates the whole window
          // when it opens. A page slide on top of that reads as lag, so pages
          // swap instantly. iOS keeps its native slide + edge-swipe gesture.
          TargetPlatform.android: _NoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }
}

/// Swaps pages with no animation at all.
class _NoPageTransitionsBuilder extends PageTransitionsBuilder {
  const _NoPageTransitionsBuilder();

  // A no-op transition still keeps the outgoing page on screen for the route's
  // default 300ms while it reverses, so "back" looks frozen before the previous
  // page appears. Zeroing the duration makes push and pop land on the same
  // frame as the tap.
  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}
