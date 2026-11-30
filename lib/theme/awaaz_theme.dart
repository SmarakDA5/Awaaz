import 'package:flutter/material.dart';

/// Minimal, high-contrast design tokens for Awaaz Light & Dark modes.
@immutable
class AwaazColors extends ThemeExtension<AwaazColors> {
  const AwaazColors({
    required this.canvas,
    required this.surface,
    required this.surfaceSubtle,
    required this.border,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.accent,
    required this.pillActiveBg,
    required this.pillActiveFg,
    required this.cardShadow,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceSubtle;
  final Color border;
  final Color inkPrimary;
  final Color inkSecondary;
  final Color accent;
  final Color pillActiveBg;
  final Color pillActiveFg;
  final Color cardShadow;

  static const light = AwaazColors(
    canvas: Color(0xFFF7F8FA),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFF1F3F7),
    border: Color(0xFFE5E7EE),
    inkPrimary: Color(0xFF111318),
    inkSecondary: Color(0xFF64748B),
    accent: Color(0xFFEA580C),
    pillActiveBg: Color(0xFF111318),
    pillActiveFg: Color(0xFFFFFFFF),
    cardShadow: Color(0x0A0F172A),
  );

  static const dark = AwaazColors(
    canvas: Color(0xFF0A0B0F),
    surface: Color(0xFF12141B),
    surfaceSubtle: Color(0xFF181B24),
    border: Color(0xFF232734),
    inkPrimary: Color(0xFFF3F4F8),
    inkSecondary: Color(0xFF8B95A7),
    accent: Color(0xFFF97316),
    pillActiveBg: Color(0xFFF3F4F8),
    pillActiveFg: Color(0xFF0A0B0F),
    cardShadow: Color(0x33000000),
  );

  @override
  AwaazColors copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceSubtle,
    Color? border,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? accent,
    Color? pillActiveBg,
    Color? pillActiveFg,
    Color? cardShadow,
  }) {
    return AwaazColors(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      border: border ?? this.border,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      accent: accent ?? this.accent,
      pillActiveBg: pillActiveBg ?? this.pillActiveBg,
      pillActiveFg: pillActiveFg ?? this.pillActiveFg,
      cardShadow: cardShadow ?? this.cardShadow,
    );
  }

  @override
  AwaazColors lerp(ThemeExtension<AwaazColors>? other, double t) {
    if (other is! AwaazColors) return this;
    return AwaazColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      border: Color.lerp(border, other.border, t)!,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      pillActiveBg: Color.lerp(pillActiveBg, other.pillActiveBg, t)!,
      pillActiveFg: Color.lerp(pillActiveFg, other.pillActiveFg, t)!,
      cardShadow: Color.lerp(cardShadow, other.cardShadow, t)!,
    );
  }
}

extension AwaazThemeContext on BuildContext {
  AwaazColors get awaazColors =>
      Theme.of(this).extension<AwaazColors>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? AwaazColors.dark
          : AwaazColors.light);
}

class AwaazTheme {
  const AwaazTheme._();

  static ThemeData light() => _build(Brightness.light, AwaazColors.light);
  static ThemeData dark() => _build(Brightness.dark, AwaazColors.dark);

  static ThemeData _build(Brightness brightness, AwaazColors tokens) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFFEA580C),
      brightness: brightness,
      surface: tokens.surface,
    ).copyWith(
      primary: tokens.accent,
      onPrimary: Colors.white,
      surface: tokens.surface,
      surfaceContainerLow: tokens.surfaceSubtle,
      surfaceContainerHighest: tokens.surfaceSubtle,
      onSurface: tokens.inkPrimary,
      onSurfaceVariant: tokens.inkSecondary,
      outlineVariant: tokens.border,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: tokens.canvas,
      extensions: [tokens],
      appBarTheme: AppBarTheme(
        backgroundColor: tokens.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: tokens.inkPrimary,
      ),
      cardTheme: CardThemeData(
        color: tokens.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: tokens.border),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: tokens.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: tokens.border),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: tokens.border,
        thickness: 1,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: tokens.surfaceSubtle,
        selectedColor: tokens.pillActiveBg,
        side: BorderSide(color: tokens.border),
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          color: tokens.inkPrimary,
          fontWeight: FontWeight.w500,
          fontSize: 12.5,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tokens.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tokens.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tokens.accent, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          side: BorderSide(color: tokens.border),
          foregroundColor: tokens.inkPrimary,
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: Color(0xFF12141B),
        contentTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
        actionTextColor: Color(0xFFFB923C),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return tokens.accent;
          return isDark ? const Color(0xFF232734) : const Color(0xFFE2E8F0);
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    );
  }
}
