import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// FaceGuard design tokens. Mirrors the design canvas: ink text on a soft
/// canvas, cobalt brand, green / red / amber for verified, blocked, caution.
class AppColors {
  static const Color ink = Color(0xFF0B1324);
  static const Color body = Color(0xFF475467);
  static const Color muted = Color(0xFF98A2B3);
  static const Color label = Color(0xFF344054);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color canvas = Color(0xFFF5F7FB);
  static const Color line = Color(0xFFE6EAF2);
  static const Color lineSoft = Color(0xFFF0F2F7);
  static const Color border = Color(0xFFD0D5DD);
  static const Color fill = Color(0xFFF2F4F7);

  static const Color brand = Color(0xFF2B59FF);
  static const Color brandDeep = Color(0xFF1A2E9E);
  static const Color brandPressed = Color(0xFF1E40D8);
  static const Color brandTint = Color(0xFFEEF2FF);

  static const Color success = Color(0xFF12B76A);
  static const Color successDeep = Color(0xFF05603A);
  static const Color successDark = Color(0xFF067647);
  static const Color successTint = Color(0xFFECFDF3);
  static const Color successBorder = Color(0xFFABEFC6);

  static const Color danger = Color(0xFFF04438);
  static const Color dangerDeep = Color(0xFFB42318);
  static const Color dangerTint = Color(0xFFFEF3F2);

  static const Color caution = Color(0xFFF79009);
  static const Color cautionDark = Color(0xFFDC6803);
  static const Color cautionTint = Color(0xFFFFFAEB);
  static const Color cautionLight = Color(0xFFFEC84B);

  static const Color camera = Color(0xFF070B14);
}

class AppRadius {
  static const double card = 16;
  static const double button = 14;
  static const double sheet = 28;
}

class AppTheme {
  static TextTheme _text(Color color) {
    final base = GoogleFonts.plusJakartaSansTextTheme();
    return base.apply(bodyColor: color, displayColor: color);
  }

  static ThemeData light() {
    final text = _text(AppColors.ink);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.canvas,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.brand,
        primary: AppColors.brand,
        surface: AppColors.surface,
        error: AppColors.danger,
      ),
      textTheme: text,
      fontFamily: GoogleFonts.plusJakartaSans().fontFamily,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.canvas,
        foregroundColor: AppColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: text.titleLarge
            ?.copyWith(fontWeight: FontWeight.w800, fontSize: 22),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? AppColors.brand : AppColors.border),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
    );
  }
}

/// Text styles used across screens, so sizes stay consistent with the design.
class AppText {
  static TextStyle get h1 => GoogleFonts.plusJakartaSans(
      fontSize: 28, height: 34 / 28, fontWeight: FontWeight.w800,
      letterSpacing: -0.6, color: AppColors.ink);
  static TextStyle get h2 => GoogleFonts.plusJakartaSans(
      fontSize: 22, height: 28 / 22, fontWeight: FontWeight.w800,
      letterSpacing: -0.4, color: AppColors.ink);
  static TextStyle get title => GoogleFonts.plusJakartaSans(
      fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink);
  static TextStyle get body => GoogleFonts.plusJakartaSans(
      fontSize: 15, height: 22 / 15, fontWeight: FontWeight.w400,
      color: AppColors.body);
  static TextStyle get small => GoogleFonts.plusJakartaSans(
      fontSize: 13, height: 18 / 13, fontWeight: FontWeight.w500,
      color: AppColors.body);
  static TextStyle get caption => GoogleFonts.plusJakartaSans(
      fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.6,
      color: AppColors.muted);
  static TextStyle get button => GoogleFonts.plusJakartaSans(
      fontSize: 16, fontWeight: FontWeight.w700);
}
