import 'package:flutter/material.dart';

/// Palette anchors. The app is black-and-blue: near-black surfaces with a
/// blue accent. Widgets use these tokens (or the [ColorScheme] roles); the
/// only place raw hex lives is here and in the generated palette below.
abstract final class AppColors {
  static const seed = Color(0xFF3B82F6);
  static const bg = Color(0xFF050506);
  static const surface = Color(0xFF121317);
  static const surface2 = Color(0xFF1C1F26);
  static const accent = Color(0xFF9DC0FF);
  static const text = Color(0xFFF2F4F8);
  static const muted = Color(0xFFA8B0BF);
  static const adult = Color(0xFF2F6BFF);
  static const youtube = Color(0xFF4D8DFF);
  static const movies = Color(0xFF8FB8FF);
  static const green = Color(0xFF7EE0C2);
}

/// The three surface treatments. Dark is the default; Dusk lifts the dark
/// surfaces toward onSurface; OLED forces black backgrounds.
enum ThemeVariant { dark, dusk, oled }

/// Builds the tonal schemes. The dark scheme is the black-and-blue Streamix
/// look: near-black surfaces, a blue accent and a blue secondary. Accent roles
/// can be re-derived from a profile seed without touching the neutral surfaces.
abstract final class StreamixSchemes {
  static const Color seed = AppColors.seed;

  static const ColorScheme dark = ColorScheme.dark(
    primary: Color(0xFF9DC0FF),
    onPrimary: Color(0xFF00325B),
    primaryContainer: Color(0xFF1B3A5E),
    onPrimaryContainer: Color(0xFFD6E3FF),
    secondary: Color(0xFF7FA9E8),
    onSecondary: Color(0xFF0A2B4D),
    secondaryContainer: Color(0xFF16324F),
    onSecondaryContainer: Color(0xFFD6E3FF),
    tertiary: Color(0xFFB8C7E0),
    onTertiary: Color(0xFF223144),
    tertiaryContainer: Color(0xFF33445A),
    onTertiaryContainer: Color(0xFFDCE6F5),
    surface: Color(0xFF050506),
    onSurface: Color(0xFFF2F4F8),
    surfaceContainerLowest: Color(0xFF000000),
    surfaceContainerLow: Color(0xFF0B0C0F),
    surfaceContainer: Color(0xFF121317),
    surfaceContainerHigh: Color(0xFF191B21),
    surfaceContainerHighest: Color(0xFF22252D),
    onSurfaceVariant: Color(0xFFA8B0BF),
    outline: Color(0xFF6B7484),
    outlineVariant: Color(0xFF262A33),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
  );

  /// Dusk: a softer dark. Surfaces lerp 5–10% toward onSurface, the same
  /// transform Orion uses because Material You ships no dusk tones.
  static ColorScheme dusk(ColorScheme base) {
    Color l(Color c, double k) => Color.lerp(c, base.onSurface, k)!;
    return base.copyWith(
      surface: l(base.surface, .07),
      surfaceDim: l(base.surface, .07),
      surfaceContainerLowest: l(base.surfaceContainerLowest, .05),
      surfaceContainerLow: l(base.surfaceContainerLow, .08),
      surfaceContainer: l(base.surfaceContainer, .08),
      surfaceContainerHigh: l(base.surfaceContainerHigh, .09),
      surfaceContainerHighest: l(base.surfaceContainerHighest, .10),
      surfaceBright: l(base.surfaceBright, .10),
    );
  }

  /// OLED: true black pages, half-lerped low container so cards still separate.
  static ColorScheme oled(ColorScheme base) => base.copyWith(
        surface: const Color(0xFF000000),
        surfaceDim: const Color(0xFF000000),
        surfaceContainerLowest: const Color(0xFF000000),
        surfaceContainerLow: Color.lerp(const Color(0xFF000000), base.surfaceContainerLow, .5),
      );

  /// Re-derives the accent roles from [seed] while keeping every neutral
  /// surface from [base], so the page identity stays while the accent changes.
  static ColorScheme withAccent(ColorScheme base, Color seed) {
    final a = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: base.brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.tonalSpot,
    );
    return base.copyWith(
      primary: a.primary,
      onPrimary: a.onPrimary,
      primaryContainer: a.primaryContainer,
      onPrimaryContainer: a.onPrimaryContainer,
      inversePrimary: a.inversePrimary,
      secondary: a.secondary,
      onSecondary: a.onSecondary,
      secondaryContainer: a.secondaryContainer,
      onSecondaryContainer: a.onSecondaryContainer,
      tertiary: a.tertiary,
      onTertiary: a.onTertiary,
      tertiaryContainer: a.tertiaryContainer,
      onTertiaryContainer: a.onTertiaryContainer,
    );
  }

  static ColorScheme scheme({ThemeVariant variant = ThemeVariant.dark, Color? accent}) {
    var s = dark;
    if (accent != null) s = withAccent(s, accent);
    return switch (variant) {
      ThemeVariant.dark => s,
      ThemeVariant.dusk => dusk(s),
      ThemeVariant.oled => oled(s),
    };
  }
}
