import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

/// Design tokens adapted from Su-Tube's Material 3 Expressive look:
/// deep lilac-on-ink surfaces, big rounded shapes, pill controls and a
/// floating capsule navigation bar.
class AppColors {
  static const seed = Color(0xFF6C2BD9);
  static const bg = Color(0xFF0A0817);
  static const surface = Color(0xFF1D1B29);
  static const surface2 = Color(0xFF2A2350);
  static const accent = Color(0xFFD4C0FF);
  static const text = Color(0xFFF1EDFF);
  static const muted = Color(0xFFC9C2E0);
  static const adult = Color(0xFFFF8FB0);
  static const youtube = Color(0xFFFF6B6B);
  static const movies = Color(0xFF8FB8FF);
  static const green = Color(0xFF7EE0C2);
}

/// Expressive shape scale (Su-Tube's `ExpressiveShapes`).
const expressiveShapes = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(28)),
);

ThemeData buildTheme() {
  final scheme = const ColorScheme.dark(
    primary: Color(0xFFD4C0FF),
    onPrimary: Color(0xFF23104F),
    primaryContainer: Color(0xFF33206B),
    onPrimaryContainer: Color(0xFFE6DBFF),
    secondary: Color(0xFFC9C2E0),
    onSecondary: Color(0xFF2A2350),
    secondaryContainer: Color(0xFF12303A),
    onSecondaryContainer: Color(0xFFC9EDF5),
    tertiary: Color(0xFFF0B4CC),
    onTertiary: Color(0xFF3A1628),
    tertiaryContainer: Color(0xFF4A2A3C),
    onTertiaryContainer: Color(0xFFFBE3EE),
    surface: Color(0xFF0A0817),
    onSurface: Color(0xFFF1EDFF),
    surfaceContainerLowest: Color(0xFF07050F),
    surfaceContainerLow: Color(0xFF141020),
    surfaceContainer: Color(0xFF1D1B29),
    surfaceContainerHigh: Color(0xFF1F1A3B),
    surfaceContainerHighest: Color(0xFF2A2350),
    onSurfaceVariant: Color(0xFFC9C2E0),
    outline: Color(0xFF7E76A8),
    outlineVariant: Color(0xFF2D2B38),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: scheme.surface,
    colorScheme: scheme,
    // Su-Tube has "no tap ripple": keep presses to the card's own scale.
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: scheme.primary.withValues(alpha: .06),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
    }),
  );
  final text = GoogleFonts.nunitoTextTheme(base.textTheme).apply(
    bodyColor: scheme.onSurface,
    displayColor: scheme.onSurface,
  );
  return base.copyWith(
    textTheme: text.copyWith(
      displaySmall: text.displaySmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -.5),
      headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -.4),
      headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      titleTextStyle: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: scheme.onSurface),
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainer,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      labelTextStyle: WidgetStatePropertyAll(GoogleFonts.nunito(fontSize: 11, fontWeight: FontWeight.w700)),
      elevation: 0,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      selectedIconTheme: IconThemeData(color: scheme.onPrimaryContainer),
      unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
      selectedLabelTextStyle: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w800),
      unselectedLabelTextStyle: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide(color: scheme.primary.withValues(alpha: .6), width: 1.5)),
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
      showDragHandle: true,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: scheme.surfaceContainerHigh,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      labelStyle: GoogleFonts.nunito(fontWeight: FontWeight.w700),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        textStyle: GoogleFonts.nunito(fontWeight: FontWeight.w800),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        side: BorderSide(color: scheme.outline),
        textStyle: GoogleFonts.nunito(fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(textStyle: GoogleFonts.nunito(fontWeight: FontWeight.w700)),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(shape: const CircleBorder()),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.onPrimary : scheme.onSurfaceVariant),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.primary : scheme.surfaceContainerHighest),
      trackOutlineColor: WidgetStatePropertyAll(Colors.transparent),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.surfaceContainerHighest,
      thumbColor: scheme.primary,
      overlayColor: scheme.primary.withValues(alpha: .15),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary),
  );
}
