// ─────────────────────────────────────────────────────────────────────────────
// Professional Enterprise Design System
// V3 Final — clean, minimal, enterprise-grade
// UI-only file. No inference or model logic here.
// ─────────────────────────────────────────────────────────────────────────────
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

// ── Palette ──────────────────────────────────────────────────────────────────
class AppColors {
  AppColors._();

  // Brand — single restrained blue
  static const Color primary     = Color(0xFF2563EB); // professional blue
  static const Color primaryDark = Color(0xFF1D4ED8);
  static const Color accent      = Color(0xFF3B82F6); // lighter blue

  // Status — clear semantic colours only
  static const Color live        = Color(0xFF16A34A); // professional green – LIVE
  static const Color spoof       = Color(0xFFDC2626); // deep red – SPOOF
  static const Color warning     = Color(0xFFD97706); // amber
  static const Color neutral     = Color(0xFF6B7280);

  // Backgrounds — dark charcoal, not deep navy
  static const Color bg          = Color(0xFF0F1117); // near black
  static const Color surface     = Color(0xFF171923); // dark surface
  static const Color card        = Color(0xFF1E2130); // card surface
  static const Color cardBorder  = Color(0xFF2A2F45); // subtle border
  static const Color divider     = Color(0xFF252A3A);

  // Text
  static const Color textPrimary   = Color(0xFFECEFF4);
  static const Color textSecondary = Color(0xFF8B92A9);
  static const Color textDisabled  = Color(0xFF3D4258);

  // Scanner
  static const Color scanRing    = Color(0xFF2563EB);
  static const Color scanGlow    = Color(0x332563EB);

  // Simple gradients — subtle, not flashy
  static const LinearGradient bgGradient = LinearGradient(
    colors: [Color(0xFF0F1117), Color(0xFF171923)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  // Status gradients — used only on result states
  static const LinearGradient liveGradient = LinearGradient(
    colors: [Color(0xFF15803D), Color(0xFF16A34A)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient spoofGradient = LinearGradient(
    colors: [Color(0xFFB91C1C), Color(0xFFDC2626)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // Single, calm primary gradient — used only on the main CTA button
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [Color(0xFF1D4ED8), Color(0xFF2563EB)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

// ── Typography ────────────────────────────────────────────────────────────────
class AppTextStyles {
  AppTextStyles._();

  static TextStyle headline1 = GoogleFonts.inter(
    fontSize: 26, fontWeight: FontWeight.w700,
    color: AppColors.textPrimary, letterSpacing: -0.5,
  );

  static TextStyle headline2 = GoogleFonts.inter(
    fontSize: 20, fontWeight: FontWeight.w600,
    color: AppColors.textPrimary, letterSpacing: -0.3,
  );

  static TextStyle headline3 = GoogleFonts.inter(
    fontSize: 16, fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static TextStyle body1 = GoogleFonts.inter(
    fontSize: 14, fontWeight: FontWeight.w400,
    color: AppColors.textPrimary,
  );

  static TextStyle body2 = GoogleFonts.inter(
    fontSize: 13, fontWeight: FontWeight.w400,
    color: AppColors.textSecondary,
  );

  static TextStyle caption = GoogleFonts.inter(
    fontSize: 11, fontWeight: FontWeight.w500,
    color: AppColors.textSecondary, letterSpacing: 0.4,
  );

  static TextStyle label = GoogleFonts.inter(
    fontSize: 10, fontWeight: FontWeight.w600,
    color: AppColors.textDisabled, letterSpacing: 0.8,
  );

  static TextStyle button = GoogleFonts.inter(
    fontSize: 14, fontWeight: FontWeight.w600,
    color: AppColors.textPrimary, letterSpacing: 0.2,
  );

  static TextStyle mono = GoogleFonts.jetBrainsMono(
    fontSize: 11, fontWeight: FontWeight.w400,
    color: AppColors.textSecondary,
  );

  static TextStyle statusLive = GoogleFonts.inter(
    fontSize: 18, fontWeight: FontWeight.w700,
    color: AppColors.live, letterSpacing: 1.2,
  );

  static TextStyle statusSpoof = GoogleFonts.inter(
    fontSize: 18, fontWeight: FontWeight.w700,
    color: AppColors.spoof, letterSpacing: 1.2,
  );
}

// ── Theme ────────────────────────────────────────────────────────────────────
class AppTheme {
  AppTheme._();

  static ThemeData dark() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.bg,
      colorScheme: const ColorScheme.dark(
        primary:   AppColors.primary,
        secondary: AppColors.accent,
        surface:   AppColors.surface,
        error:     AppColors.spoof,
      ),
      textTheme: GoogleFonts.interTextTheme(ThemeData.dark().textTheme),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.bg,
        elevation: 0,
        centerTitle: true,
        iconTheme: const IconThemeData(color: AppColors.textPrimary),
        titleTextStyle: AppTextStyles.headline3,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: AppColors.card,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.cardBorder, width: 1),
        ),
        margin: const EdgeInsets.symmetric(horizontal: 0, vertical: 4),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.textPrimary,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
          textStyle: AppTextStyles.button,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.card,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.cardBorder, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.cardBorder, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
        hintStyle: AppTextStyles.body2,
        labelStyle: AppTextStyles.body2,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.divider,
        thickness: 1,
        space: 1,
      ),
    );
  }
}
