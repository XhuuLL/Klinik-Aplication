import 'package:material_ui/material_ui.dart';

/// Palet warna resmi SIM-ANTRE sesuai acuan desain.
abstract final class AppColors {
  static const Color primary = Color(0xFF00594C);
  static const Color primaryDark = Color(0xFF00453B);
  static const Color primarySoft = Color(0xFFE4F4EE);
  static const Color primaryBorder = Color(0xFF77BFA9);

  static const Color background = Color(0xFFF3F2FA);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceTint = Color(0xFFECEEF9);
  static const Color surfaceMuted = Color(0xFFF5F6FC);

  static const Color navy = Color(0xFF243044);
  static const Color textPrimary = Color(0xFF1A2233);
  static const Color textSecondary = Color(0xFF5A6577);
  static const Color textMuted = Color(0xFF7B8496);

  static const Color border = Color(0xFFE1E4F0);
  static const Color divider = Color(0xFFE8EAF3);

  static const Color mint = Color(0xFF8CF2A0);
  static const Color mintText = Color(0xFF0B3D24);
  static const Color activeBadgeBg = Color(0xFFE4F4EC);
  static const Color activeBadgeText = Color(0xFF0B6B4D);

  static const Color peach = Color(0xFFFFE3C4);
  static const Color brown = Color(0xFF8A4B00);

  static const Color errorBg = Color(0xFFFEEAEA);
  static const Color errorText = Color(0xFFB3261E);

  static const Color infoBg = Color(0xFFE7ECF8);
}

/// Gaya tipografi lokal SIM-ANTRE (Inter & JetBrains Mono).
abstract final class AppTextStyles {
  static const String sansFont = 'Inter';
  static const String monoFont = 'JetBrainsMono';

  static const TextStyle displayHero = TextStyle(
    fontFamily: monoFont,
    fontSize: 72,
    fontWeight: FontWeight.w700,
    letterSpacing: 2,
    color: AppColors.primary,
    height: 1.05,
  );

  static const TextStyle displayLarge = TextStyle(
    fontFamily: monoFont,
    fontSize: 52,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.5,
    color: AppColors.navy,
    height: 1.05,
  );

  static const TextStyle counterNumber = TextStyle(
    fontFamily: monoFont,
    fontSize: 34,
    fontWeight: FontWeight.w700,
    letterSpacing: 1,
    color: AppColors.navy,
    height: 1.1,
  );

  static const TextStyle monoMedium = TextStyle(
    fontFamily: monoFont,
    fontSize: 18,
    fontWeight: FontWeight.w700,
    color: AppColors.navy,
  );

  static const TextStyle monoSmall = TextStyle(
    fontFamily: monoFont,
    fontSize: 13,
    fontWeight: FontWeight.w700,
    color: AppColors.navy,
  );

  static const TextStyle clinicTitle = TextStyle(
    fontFamily: sansFont,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    height: 1.2,
  );

  static const TextStyle sectionTitle = TextStyle(
    fontFamily: sansFont,
    fontSize: 18,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    height: 1.25,
  );

  static const TextStyle cardTitle = TextStyle(
    fontFamily: sansFont,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    height: 1.3,
  );

  static const TextStyle body = TextStyle(
    fontFamily: sansFont,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    color: AppColors.textSecondary,
    height: 1.45,
  );

  static const TextStyle label = TextStyle(
    fontFamily: sansFont,
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: AppColors.textSecondary,
    height: 1.3,
  );

  static const TextStyle eyebrow = TextStyle(
    fontFamily: sansFont,
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.8,
    color: AppColors.primary,
    height: 1.2,
  );
}

/// Tema global aplikasi SIM-ANTRE.
abstract final class AppTheme {
  static ThemeData build() {
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.primary,
      onPrimary: Colors.white,
      secondary: AppColors.navy,
      onSecondary: Colors.white,
      error: AppColors.errorText,
      onError: Colors.white,
      surface: AppColors.surface,
      onSurface: AppColors.textPrimary,
    );

    return ThemeData(
      useMaterial3: true,
      fontFamily: AppTextStyles.sansFont,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.background,
      dividerColor: AppColors.divider,
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.border, width: 1),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(
            fontFamily: AppTextStyles.sansFont,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          side: const BorderSide(color: AppColors.border, width: 1.2),
          backgroundColor: AppColors.surfaceTint,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: const TextStyle(
            fontFamily: AppTextStyles.sansFont,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surfaceMuted,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.6),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
    );
  }
}
