import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

class AppColors {
  static const seed = Color(0xFFE50914);
  static const bg = Color(0xFF0B0B0F);
  static const surface = Color(0xFF141419);
  static const surface2 = Color(0xFF1C1C23);
  static const accent = Color(0xFFE50914);
  static const text = Color(0xFFF5F5F7);
  static const muted = Color(0xFF9A9AA5);
  static const adult = Color(0xFFFF5C8A);
  static const youtube = Color(0xFFFF3D3D);
  static const movies = Color(0xFF7CA6FF);
  static const green = Color(0xFF31D0AA);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.seed,
    brightness: Brightness.dark,
  ).copyWith(
    surface: const Color(0xFF111116),
    surfaceContainerLowest: const Color(0xFF0B0B0F),
    surfaceContainerLow: const Color(0xFF131318),
    surfaceContainer: const Color(0xFF17171D),
    surfaceContainerHigh: const Color(0xFF1E1E25),
    surfaceContainerHighest: const Color(0xFF26262E),
    primary: const Color(0xFFFFB3B5),
    onPrimary: const Color(0xFF5F0006),
    primaryContainer: const Color(0xFFB3000A),
    onPrimaryContainer: const Color(0xFFFFDAD8),
    secondary: const Color(0xFFE7BDC0),
    tertiary: const Color(0xFFC9C3E8),
    tertiaryContainer: const Color(0xFF3B3557),
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: scheme.surfaceContainerLowest,
    colorScheme: scheme,
    splashFactory: InkSparkle.splashFactory,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
    }),
  );
  return base.copyWith(
    textTheme: GoogleFonts.interTextTheme(base.textTheme),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      titleTextStyle: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: scheme.onSurface),
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainer,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.primaryContainer.withValues(alpha: .55),
      labelTextStyle: WidgetStatePropertyAll(GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600)),
      elevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainer,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      showDragHandle: true,
    ),
    dialogTheme: DialogThemeData(backgroundColor: scheme.surfaceContainerHigh),
    chipTheme: base.chipTheme.copyWith(backgroundColor: scheme.surfaceContainerHigh, side: BorderSide.none),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: const StadiumBorder())),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.surfaceContainerHighest,
      thumbColor: scheme.primary,
      overlayColor: scheme.primary.withValues(alpha: .15),
    ),
  );
}
