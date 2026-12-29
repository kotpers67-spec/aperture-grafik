import 'package:flutter/material.dart';

import '../../domain/models.dart';
import 'style_spec.dart';

/// Material 3 + StyleSpec design system with independent color palettes
/// and 6 physically grounded visual materials.
class AppTheme {
  const AppTheme._();

  static ThemeData forMode(
    AppThemeMode mode, {
    AppDesignStyle designStyle = AppDesignStyle.swiss,
  }) {
    final palette = switch (mode) {
      AppThemeMode.standard => const _Palette(
        seed: Color(0xFF334155),
        surface: Color(0xFFF8FAFC),
        brightness: Brightness.light,
      ),
      AppThemeMode.laboratory => const _Palette(
        seed: Color(0xFF8D6E63),
        surface: Color(0xFFFAF8F5),
        brightness: Brightness.light,
      ),
      AppThemeMode.aperture => const _Palette(
        seed: Color(0xFFB45309),
        surface: Color(0xFFFFFBEB),
        brightness: Brightness.light,
      ),
      AppThemeMode.chamber => const _Palette(
        seed: Color(0xFF94A3B8),
        surface: Color(0xFF0F172A),
        brightness: Brightness.dark,
      ),
      AppThemeMode.ocean => const _Palette(
        seed: Color(0xFF0369A1),
        surface: Color(0xFFF0F9FF),
        brightness: Brightness.light,
      ),
      AppThemeMode.forest => const _Palette(
        seed: Color(0xFF047857),
        surface: Color(0xFFF0FDF4),
        brightness: Brightness.light,
      ),
      AppThemeMode.sakura => const _Palette(
        seed: Color(0xFFE11D48),
        surface: Color(0xFFFFF1F2),
        brightness: Brightness.light,
      ),
      AppThemeMode.sunset => const _Palette(
        seed: Color(0xFFC2410C),
        surface: Color(0xFFFFF7ED),
        brightness: Brightness.light,
      ),
      AppThemeMode.slate => const _Palette(
        seed: Color(0xFF4F46E5),
        surface: Color(0xFFEEF2FF),
        brightness: Brightness.light,
      ),
    };

    final generated = ColorScheme.fromSeed(
      seedColor: palette.seed,
      brightness: palette.brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
    );
    final isDark = palette.brightness == Brightness.dark;
    final spec = StyleSpec.fromDesignStyle(
      designStyle,
      generated,
      palette.brightness,
    );
    final scheme = generated.copyWith(
      surface: spec.surfaceCanvas,
      surfaceContainerLowest: isDark
          ? const Color(0xFF0B0F17)
          : const Color(0xFFFFFFFF),
      surfaceContainerLow: spec.surfaceCard,
      surfaceContainer: spec.surfaceElevated,
    );

    final baseTypography = Typography.material2021(
      platform: TargetPlatform.android,
      colorScheme: scheme,
    );
    final rawText = (isDark ? baseTypography.white : baseTypography.black)
        .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
    final textTheme = rawText.copyWith(
      displaySmall: rawText.displaySmall?.copyWith(
        fontWeight: spec.headingWeight,
        letterSpacing: spec.displayTracking * 1.2,
        fontFeatures: spec.numericFeatures,
        height: 1.1,
      ),
      headlineMedium: rawText.headlineMedium?.copyWith(
        fontWeight: spec.headingWeight,
        letterSpacing: spec.displayTracking,
        fontFeatures: spec.numericFeatures,
        height: 1.15,
      ),
      headlineSmall: rawText.headlineSmall?.copyWith(
        fontWeight: spec.headingWeight,
        letterSpacing: spec.displayTracking * 0.75,
        fontFeatures: spec.numericFeatures,
        height: 1.2,
      ),
      titleLarge: rawText.titleLarge?.copyWith(
        fontWeight: spec.headingWeight,
        letterSpacing: spec.displayTracking * 0.4,
        fontFeatures: spec.numericFeatures,
      ),
      titleMedium: rawText.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
        fontFeatures: spec.numericFeatures,
      ),
      titleSmall: rawText.titleSmall?.copyWith(
        fontWeight: FontWeight.w700,
        fontFeatures: spec.numericFeatures,
      ),
      labelLarge: rawText.labelLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: spec.monoLabels ? 0.25 : 0,
        fontFeatures: spec.numericFeatures,
      ),
      labelMedium: rawText.labelMedium?.copyWith(
        letterSpacing: spec.monoLabels ? 0.35 : 0.1,
        fontFeatures: spec.numericFeatures,
      ),
      bodyLarge: rawText.bodyLarge?.copyWith(
        height: 1.45,
        fontFeatures: spec.numericFeatures,
      ),
      bodyMedium: rawText.bodyMedium?.copyWith(
        height: 1.4,
        fontFeatures: spec.numericFeatures,
      ),
      bodySmall: rawText.bodySmall?.copyWith(
        height: 1.35,
        fontFeatures: spec.numericFeatures,
      ),
    );

    final outerShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(spec.outerRadius),
      side: spec.borderWidth > 0
          ? BorderSide(color: spec.borderColor, width: spec.borderWidth)
          : BorderSide.none,
    );
    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(spec.controlRadius),
    );
    final pillShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(spec.pillRadius),
    );
    final sheetRadius = BorderRadius.vertical(
      top: Radius.circular(spec.outerRadius + 4),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: palette.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: spec.surfaceCanvas,
      dividerColor:
          (spec.borderWidth > 0 ? spec.borderColor : scheme.outlineVariant)
              .withValues(alpha: isDark ? 0.35 : 0.55),
      visualDensity: VisualDensity(
        horizontal: (spec.densityScale - 1.0) * 2.0,
        vertical: (spec.densityScale - 1.0) * 2.0,
      ),
      extensions: [spec],
      textTheme: textTheme,
      cardTheme: CardThemeData(
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        color: spec.surfaceCard,
        margin: EdgeInsets.symmetric(vertical: spec.elementGap * 0.5),
        clipBehavior: Clip.antiAlias,
        shape: outerShape,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: spec.surfaceElevated,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(spec.controlRadius),
          borderSide: BorderSide(
            color: spec.borderWidth > 0
                ? spec.borderColor
                : scheme.outlineVariant,
            width: spec.borderWidth > 0 ? spec.borderWidth : 1,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(spec.controlRadius),
          borderSide: BorderSide(
            color: spec.borderWidth > 0
                ? spec.borderColor
                : scheme.outlineVariant,
            width: spec.borderWidth > 0 ? spec.borderWidth : 1,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(spec.controlRadius),
          borderSide: BorderSide(
            color: scheme.primary,
            width: spec.physics == MaterialPhysics.neobrutalism ? 2.5 : 1.8,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 52),
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: TextStyle(
            fontWeight: FontWeight.w700,
            fontFeatures: spec.numericFeatures,
          ),
          shape: controlShape.copyWith(
            side: spec.physics == MaterialPhysics.neobrutalism
                ? BorderSide(color: spec.borderColor, width: spec.borderWidth)
                : BorderSide.none,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: TextStyle(
            fontWeight: FontWeight.w700,
            fontFeatures: spec.numericFeatures,
          ),
          side: BorderSide(
            color: spec.borderWidth > 0
                ? spec.borderColor
                : scheme.outlineVariant,
            width: spec.borderWidth > 0 ? spec.borderWidth : 1,
          ),
          shape: controlShape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: controlShape,
          textStyle: TextStyle(
            fontWeight: FontWeight.w700,
            fontFeatures: spec.numericFeatures,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: controlShape,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: spec.surfaceElevated,
        selectedColor: scheme.primaryContainer,
        side: spec.borderWidth > 0
            ? BorderSide(color: spec.borderColor, width: spec.borderWidth)
            : BorderSide.none,
        labelStyle: TextStyle(
          color: scheme.onSurface,
          fontFeatures: spec.numericFeatures,
        ),
        secondaryLabelStyle: TextStyle(
          color: scheme.onPrimaryContainer,
          fontFeatures: spec.numericFeatures,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        shape: pillShape,
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        minVerticalPadding: 8,
        iconColor: scheme.primary,
        shape: controlShape,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        elevation: 0,
        backgroundColor: spec.surfaceOverlay,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primaryContainer,
        indicatorShape: controlShape,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          return IconThemeData(
            size: 24,
            color: states.contains(WidgetState.selected)
                ? scheme.onPrimaryContainer
                : scheme.onSurfaceVariant,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          return TextStyle(
            fontSize: 12,
            letterSpacing: spec.monoLabels ? 0.2 : 0,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w800
                : FontWeight.w600,
            color: states.contains(WidgetState.selected)
                ? scheme.onSurface
                : scheme.onSurfaceVariant,
          );
        }),
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 64,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleSpacing: 20,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 22,
          fontWeight: spec.headingWeight,
          letterSpacing: spec.displayTracking * 0.65,
          fontFeatures: spec.numericFeatures,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
          textStyle: WidgetStatePropertyAll(
            TextStyle(
              fontWeight: FontWeight.w700,
              fontFeatures: spec.numericFeatures,
            ),
          ),
          shape: WidgetStatePropertyAll(controlShape),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: spec.surfaceOverlay,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(borderRadius: sheetRadius),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: spec.surfaceOverlay,
        surfaceTintColor: Colors.transparent,
        shape: outerShape,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(
          color: scheme.onInverseSurface,
          fontFeatures: spec.numericFeatures,
        ),
        shape: controlShape,
      ),
    );
  }
}

class _Palette {
  const _Palette({
    required this.seed,
    required this.surface,
    required this.brightness,
  });

  final Color seed;
  final Color surface;
  final Brightness brightness;
}
