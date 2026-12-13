import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Type scale: the full Material 3 text theme, the user's font family and a
/// 0.80–1.35 font scale, plus the Emphasized variants M3 Expressive uses for
/// titles. Widgets ask for `titleLargeEmphasized` instead of restyling text.
abstract final class StreamixType {
  /// Selectable families. `nunito` is the current Streamix look; Space Grotesk
  /// is the Orion default and stays available as an option.
  static const Map<String, String> families = {
    'nunito': 'Nunito',
    'spaceGrotesk': 'Space Grotesk',
    'inter': 'Inter',
    'poppins': 'Poppins',
    'manrope': 'Manrope',
    'outfit': 'Outfit',
    'dmSans': 'DM Sans',
    'plusJakartaSans': 'Plus Jakarta Sans',
    'rubik': 'Rubik',
    'system': 'System',
  };

  static const double minScale = .80;
  static const double maxScale = 1.35;

  static TextTheme build(TextTheme base, {String fontFamily = 'nunito', double scale = 1}) {
    final themed = _withFamily(base, fontFamily);
    final scaled = _scaled(themed, scale.clamp(minScale, maxScale).toDouble());
    // The weights from the v1.0.6 theme, kept so the look is unchanged.
    return scaled.copyWith(
      displaySmall: scaled.displaySmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -.5),
      headlineMedium: scaled.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -.4),
      headlineSmall: scaled.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      titleLarge: scaled.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      titleMedium: scaled.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: scaled.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      labelLarge: scaled.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    );
  }

  static TextTheme _withFamily(TextTheme base, String id) {
    if (id == 'system') return base;
    final name = families[id] ?? families['nunito']!;
    return GoogleFonts.getTextTheme(name, base);
  }

  static TextStyle? _one(TextStyle? s, double k) =>
      s == null || s.fontSize == null ? s : s.copyWith(fontSize: s.fontSize! * k);

  static TextTheme _scaled(TextTheme t, double k) => TextTheme(
        displayLarge: _one(t.displayLarge, k),
        displayMedium: _one(t.displayMedium, k),
        displaySmall: _one(t.displaySmall, k),
        headlineLarge: _one(t.headlineLarge, k),
        headlineMedium: _one(t.headlineMedium, k),
        headlineSmall: _one(t.headlineSmall, k),
        titleLarge: _one(t.titleLarge, k),
        titleMedium: _one(t.titleMedium, k),
        titleSmall: _one(t.titleSmall, k),
        bodyLarge: _one(t.bodyLarge, k),
        bodyMedium: _one(t.bodyMedium, k),
        bodySmall: _one(t.bodySmall, k),
        labelLarge: _one(t.labelLarge, k),
        labelMedium: _one(t.labelMedium, k),
        labelSmall: _one(t.labelSmall, k),
      );
}

/// M3 Expressive Emphasized variants: the same role with a heavier weight.
extension EmphasizedTextTheme on TextTheme {
  TextStyle _em(TextStyle? s, FontWeight w) => (s ?? const TextStyle()).copyWith(fontWeight: w);

  TextStyle get displayLargeEmphasized => _em(displayLarge, FontWeight.w800);
  TextStyle get displayMediumEmphasized => _em(displayMedium, FontWeight.w800);
  TextStyle get displaySmallEmphasized => _em(displaySmall, FontWeight.w800);
  TextStyle get headlineLargeEmphasized => _em(headlineLarge, FontWeight.w800);
  TextStyle get headlineMediumEmphasized => _em(headlineMedium, FontWeight.w800);
  TextStyle get headlineSmallEmphasized => _em(headlineSmall, FontWeight.w800);
  TextStyle get titleLargeEmphasized => _em(titleLarge, FontWeight.w800);
  TextStyle get titleMediumEmphasized => _em(titleMedium, FontWeight.w700);
  TextStyle get titleSmallEmphasized => _em(titleSmall, FontWeight.w700);
  TextStyle get bodyLargeEmphasized => _em(bodyLarge, FontWeight.w600);
  TextStyle get bodyMediumEmphasized => _em(bodyMedium, FontWeight.w600);
  TextStyle get bodySmallEmphasized => _em(bodySmall, FontWeight.w600);
  TextStyle get labelLargeEmphasized => _em(labelLarge, FontWeight.w700);
  TextStyle get labelMediumEmphasized => _em(labelMedium, FontWeight.w700);
  TextStyle get labelSmallEmphasized => _em(labelSmall, FontWeight.w700);
}
