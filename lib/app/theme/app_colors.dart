import 'package:material_ui/material_ui.dart';

/// Warm-paper design tokens extracted from the approved prototype.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.stage,
    required this.bg,
    required this.bgDeep,
    required this.surface,
    required this.surfaceSoft,
    required this.surfaceMuted,
    required this.ink,
    required this.ink2,
    required this.muted,
    required this.subtle,
    required this.line,
    required this.lineStrong,
    required this.accent,
    required this.accentDeep,
    required this.accentSoft,
    required this.accentFaint,
    required this.onAccent,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.warningSoft,
    required this.danger,
    required this.dangerSoft,
    required this.codeBg,
    required this.codeFg,
    required this.userBubble,
    required this.glass,
    required this.shadow,
  });

  final Color stage;
  final Color bg;
  final Color bgDeep;
  final Color surface;
  final Color surfaceSoft;
  final Color surfaceMuted;
  final Color ink;
  final Color ink2;
  final Color muted;
  final Color subtle;
  final Color line;
  final Color lineStrong;
  final Color accent;
  final Color accentDeep;
  final Color accentSoft;
  final Color accentFaint;
  final Color onAccent;
  final Color success;
  final Color successSoft;
  final Color warning;
  final Color warningSoft;
  final Color danger;
  final Color dangerSoft;
  final Color codeBg;
  final Color codeFg;
  final Color userBubble;
  final Color glass;
  final Color shadow;

  static const light = AppColors(
    stage: Color(0xFFE9E6DE),
    bg: Color(0xFFFAF9F5),
    bgDeep: Color(0xFFF5F4ED),
    surface: Color(0xFFFFFFFF),
    surfaceSoft: Color(0xFFF3F1EA),
    surfaceMuted: Color(0xFFEFEDE4),
    ink: Color(0xFF141413),
    ink2: Color(0xFF3D3D3A),
    muted: Color(0xFF6E6C66),
    subtle: Color(0xFF8B8981),
    line: Color(0xFFE8E6DC),
    lineStrong: Color(0xFFD6D3C8),
    accent: Color(0xFFC96442),
    accentDeep: Color(0xFFA94F31),
    accentSoft: Color(0xFFF5E6DD),
    accentFaint: Color(0xFFFBF1EB),
    onAccent: Color(0xFFFFFAF5),
    success: Color(0xFF3F7A5A),
    successSoft: Color(0xFFE9F2EC),
    warning: Color(0xFF96652B),
    warningSoft: Color(0xFFF8EFDF),
    danger: Color(0xFFB53333),
    dangerSoft: Color(0xFFF8E8E4),
    codeBg: Color(0xFF1D1C1A),
    codeFg: Color(0xFFF2EFE7),
    userBubble: Color(0xFFEDE9DE),
    glass: Color(0xE1FAF9F5),
    shadow: Color(0x14141413),
  );

  static const dark = AppColors(
    stage: Color(0xFF0C0C0B),
    bg: Color(0xFF1A1917),
    bgDeep: Color(0xFF141413),
    surface: Color(0xFF242320),
    surfaceSoft: Color(0xFF2B2A27),
    surfaceMuted: Color(0xFF201F1D),
    ink: Color(0xFFF7F4EC),
    ink2: Color(0xFFD8D4C9),
    muted: Color(0xFFA8A49A),
    subtle: Color(0xFF817E75),
    line: Color(0xFF34322E),
    lineStrong: Color(0xFF474540),
    accent: Color(0xFFD97757),
    accentDeep: Color(0xFFE08B6F),
    accentSoft: Color(0x29D97757),
    accentFaint: Color(0x14D97757),
    onAccent: Color(0xFF1A1917),
    success: Color(0xFF8BB99F),
    successSoft: Color(0x333F7A5A),
    warning: Color(0xFFD8AC6D),
    warningSoft: Color(0x3396652B),
    danger: Color(0xFFE0857E),
    dangerSoft: Color(0x2EB53333),
    codeBg: Color(0xFF0F0F0E),
    codeFg: Color(0xFFE9E5DA),
    userBubble: Color(0xFF2E2C29),
    glass: Color(0xE61A1917),
    shadow: Color(0x66000000),
  );

  static AppColors of(BuildContext context) {
    return Theme.of(context).extension<AppColors>() ?? light;
  }

  @override
  AppColors copyWith({
    Color? stage,
    Color? bg,
    Color? bgDeep,
    Color? surface,
    Color? surfaceSoft,
    Color? surfaceMuted,
    Color? ink,
    Color? ink2,
    Color? muted,
    Color? subtle,
    Color? line,
    Color? lineStrong,
    Color? accent,
    Color? accentDeep,
    Color? accentSoft,
    Color? accentFaint,
    Color? onAccent,
    Color? success,
    Color? successSoft,
    Color? warning,
    Color? warningSoft,
    Color? danger,
    Color? dangerSoft,
    Color? codeBg,
    Color? codeFg,
    Color? userBubble,
    Color? glass,
    Color? shadow,
  }) =>
      AppColors(
        stage: stage ?? this.stage,
        bg: bg ?? this.bg,
        bgDeep: bgDeep ?? this.bgDeep,
        surface: surface ?? this.surface,
        surfaceSoft: surfaceSoft ?? this.surfaceSoft,
        surfaceMuted: surfaceMuted ?? this.surfaceMuted,
        ink: ink ?? this.ink,
        ink2: ink2 ?? this.ink2,
        muted: muted ?? this.muted,
        subtle: subtle ?? this.subtle,
        line: line ?? this.line,
        lineStrong: lineStrong ?? this.lineStrong,
        accent: accent ?? this.accent,
        accentDeep: accentDeep ?? this.accentDeep,
        accentSoft: accentSoft ?? this.accentSoft,
        accentFaint: accentFaint ?? this.accentFaint,
        onAccent: onAccent ?? this.onAccent,
        success: success ?? this.success,
        successSoft: successSoft ?? this.successSoft,
        warning: warning ?? this.warning,
        warningSoft: warningSoft ?? this.warningSoft,
        danger: danger ?? this.danger,
        dangerSoft: dangerSoft ?? this.dangerSoft,
        codeBg: codeBg ?? this.codeBg,
        codeFg: codeFg ?? this.codeFg,
        userBubble: userBubble ?? this.userBubble,
        glass: glass ?? this.glass,
        shadow: shadow ?? this.shadow,
      );

  @override
  AppColors lerp(covariant AppColors? other, double t) {
    if (other == null) {
      return this;
    }
    return AppColors(
      stage: Color.lerp(stage, other.stage, t)!,
      bg: Color.lerp(bg, other.bg, t)!,
      bgDeep: Color.lerp(bgDeep, other.bgDeep, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSoft: Color.lerp(surfaceSoft, other.surfaceSoft, t)!,
      surfaceMuted: Color.lerp(surfaceMuted, other.surfaceMuted, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      ink2: Color.lerp(ink2, other.ink2, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      subtle: Color.lerp(subtle, other.subtle, t)!,
      line: Color.lerp(line, other.line, t)!,
      lineStrong: Color.lerp(lineStrong, other.lineStrong, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentDeep: Color.lerp(accentDeep, other.accentDeep, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      accentFaint: Color.lerp(accentFaint, other.accentFaint, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      success: Color.lerp(success, other.success, t)!,
      successSoft: Color.lerp(successSoft, other.successSoft, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningSoft: Color.lerp(warningSoft, other.warningSoft, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerSoft: Color.lerp(dangerSoft, other.dangerSoft, t)!,
      codeBg: Color.lerp(codeBg, other.codeBg, t)!,
      codeFg: Color.lerp(codeFg, other.codeFg, t)!,
      userBubble: Color.lerp(userBubble, other.userBubble, t)!,
      glass: Color.lerp(glass, other.glass, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
    );
  }
}
