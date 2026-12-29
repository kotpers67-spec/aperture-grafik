import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../domain/models.dart';

/// Physical material model driving geometry, shadows, lighting, borders,
/// typography and press-physics across the entire app.
enum MaterialPhysics {
  swiss,
  liquidGlass,
  skeuomorphism,
  neumorphism,
  neobrutalism,
  claymorphism,
}

extension MaterialPhysicsX on MaterialPhysics {
  static MaterialPhysics fromDesignStyle(AppDesignStyle style) =>
      switch (style) {
        AppDesignStyle.swiss => MaterialPhysics.swiss,
        AppDesignStyle.liquidGlass => MaterialPhysics.liquidGlass,
        AppDesignStyle.skeuomorphism => MaterialPhysics.skeuomorphism,
        AppDesignStyle.neumorphism => MaterialPhysics.neumorphism,
        AppDesignStyle.neobrutalism => MaterialPhysics.neobrutalism,
        AppDesignStyle.claymorphism => MaterialPhysics.claymorphism,
      };
}

@immutable
class StyleSpec extends ThemeExtension<StyleSpec> {
  const StyleSpec({
    required this.physics,
    required this.displayNameRu,
    required this.displayNameEn,
    required this.outerRadius,
    required this.controlRadius,
    required this.pillRadius,
    required this.cardPadding,
    required this.sectionGap,
    required this.elementGap,
    required this.densityScale,
    required this.borderWidth,
    required this.borderColor,
    required this.highlightBorderColor,
    required this.surfaceCanvas,
    required this.surfaceCard,
    required this.surfaceElevated,
    required this.surfaceOverlay,
    required this.blurSigma,
    required this.surfaceGradient,
    required this.lightDirection,
    required this.cardShadows,
    required this.controlShadows,
    required this.pressedShadows,
    required this.floatingShadows,
    required this.innerHighlightColor,
    required this.innerShadeColor,
    required this.displayTracking,
    required this.monoLabels,
    required this.numericFeatures,
    required this.headingWeight,
    required this.pressSpring,
    required this.layoutSpring,
    required this.pressedScale,
    required this.pressedOffset,
    required this.invertOnPress,
    required this.showGridHairlines,
    required this.accentDotColor,
  });

  final MaterialPhysics physics;
  final String displayNameRu;
  final String displayNameEn;

  // Geometry & spacing (4px / 8px grid)
  final double outerRadius;
  final double controlRadius;
  final double pillRadius;
  final double cardPadding;
  final double sectionGap;
  final double elementGap;
  final double densityScale;

  /// Concentric inner radius law: R_inner = max(0, R_outer - padding).
  double innerRadius(double padding) => math.max(0.0, outerRadius - padding);

  // Borders & surfaces
  final double borderWidth;
  final Color borderColor;
  final Color highlightBorderColor;
  final Color surfaceCanvas;
  final Color surfaceCard;
  final Color surfaceElevated;
  final Color surfaceOverlay;
  final double blurSigma;
  final Gradient? surfaceGradient;

  // Lighting & multi-layer shadows (single 135° light vector by default)
  final Offset lightDirection;
  final List<BoxShadow> cardShadows;
  final List<BoxShadow> controlShadows;
  final List<BoxShadow> pressedShadows;
  final List<BoxShadow> floatingShadows;
  final Color innerHighlightColor;
  final Color innerShadeColor;

  // Typography
  final double displayTracking;
  final bool monoLabels;
  final List<FontFeature> numericFeatures;
  final FontWeight headingWeight;

  // Motion & press physics
  final SpringDescription pressSpring;
  final SpringDescription layoutSpring;
  final double pressedScale;
  final Offset pressedOffset;
  final bool invertOnPress;

  // Structural cues
  final bool showGridHairlines;
  final Color accentDotColor;

  static const Offset defaultLightDirection = Offset(-0.707, -0.707);

  static StyleSpec of(BuildContext context) {
    final ext = Theme.of(context).extension<StyleSpec>();
    if (ext != null) return ext;
    final theme = Theme.of(context);
    return fromDesignStyle(
      AppDesignStyle.swiss,
      theme.colorScheme,
      theme.brightness,
    );
  }

  static StyleSpec fromDesignStyle(
    AppDesignStyle style,
    ColorScheme scheme,
    Brightness brightness,
  ) {
    final isDark = brightness == Brightness.dark;
    final primary = scheme.primary;

    switch (style) {
      case AppDesignStyle.swiss:
        final canvas = isDark
            ? const Color(0xFF0E1116)
            : Color.alphaBlend(
                const Color(0xFF111827).withValues(alpha: 0.02),
                const Color(0xFFF7F7F5),
              );
        final card = isDark ? const Color(0xFF161B22) : const Color(0xFFFFFFFF);
        final elevated = isDark
            ? const Color(0xFF1F2630)
            : const Color(0xFFF1F1EE);
        final hairline = isDark
            ? Colors.white.withValues(alpha: 0.14)
            : const Color(0xFF111827).withValues(alpha: 0.16);
        return StyleSpec(
          physics: MaterialPhysics.swiss,
          displayNameRu: 'Швейцарский',
          displayNameEn: 'Swiss',
          outerRadius: 8,
          controlRadius: 6,
          pillRadius: 4,
          cardPadding: 16,
          sectionGap: 20,
          elementGap: 12,
          densityScale: 0.96,
          borderWidth: 1,
          borderColor: hairline,
          highlightBorderColor: primary.withValues(alpha: 0.72),
          surfaceCanvas: canvas,
          surfaceCard: card,
          surfaceElevated: elevated,
          surfaceOverlay: isDark
              ? const Color(0xFF161B22)
              : const Color(0xFFFFFFFF),
          blurSigma: 0,
          surfaceGradient: null,
          lightDirection: defaultLightDirection,
          cardShadows: const [],
          controlShadows: const [],
          pressedShadows: const [],
          floatingShadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.10),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
          innerHighlightColor: Colors.transparent,
          innerShadeColor: Colors.transparent,
          displayTracking: -0.9,
          monoLabels: true,
          numericFeatures: const [FontFeature.tabularFigures()],
          headingWeight: FontWeight.w800,
          pressSpring: const SpringDescription(
            mass: 1,
            stiffness: 650,
            damping: 38,
          ),
          layoutSpring: const SpringDescription(
            mass: 1,
            stiffness: 520,
            damping: 36,
          ),
          pressedScale: 0.985,
          pressedOffset: Offset.zero,
          invertOnPress: true,
          showGridHairlines: true,
          accentDotColor: primary,
        );

      case AppDesignStyle.liquidGlass:
        final canvas = isDark
            ? const Color(0xFF0A0F1A)
            : Color.alphaBlend(
                primary.withValues(alpha: 0.05),
                const Color(0xFFEFF4FA),
              );
        final card = isDark
            ? Colors.white.withValues(alpha: 0.085)
            : Colors.white.withValues(alpha: 0.62);
        final elevated = isDark
            ? Colors.white.withValues(alpha: 0.13)
            : Colors.white.withValues(alpha: 0.78);
        final border = isDark
            ? Colors.white.withValues(alpha: 0.22)
            : Color.lerp(
                const Color(0xFF475569),
                primary,
                0.25,
              )!.withValues(alpha: 0.24);
        return StyleSpec(
          physics: MaterialPhysics.liquidGlass,
          displayNameRu: 'Жидкое стекло',
          displayNameEn: 'Liquid Glass',
          outerRadius: 24,
          controlRadius: 16,
          pillRadius: 99,
          cardPadding: 18,
          sectionGap: 20,
          elementGap: 12,
          densityScale: 1.0,
          borderWidth: 1,
          borderColor: border,
          highlightBorderColor: isDark
              ? Colors.white.withValues(alpha: 0.42)
              : primary.withValues(alpha: 0.45),
          surfaceCanvas: canvas,
          surfaceCard: card,
          surfaceElevated: elevated,
          surfaceOverlay: isDark
              ? const Color(0xCC101828)
              : const Color(0xDCF8FBFF),
          blurSigma: 20,
          surfaceGradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [
                    Color.alphaBlend(
                      primary.withValues(alpha: 0.22),
                      const Color(0xFF090E1A),
                    ),
                    const Color(0xFF0E1626),
                    Color.alphaBlend(
                      scheme.secondary.withValues(alpha: 0.16),
                      const Color(0xFF0B1220),
                    ),
                  ]
                : [
                    Color.alphaBlend(
                      primary.withValues(alpha: 0.12),
                      const Color(0xFFF6F9FE),
                    ),
                    const Color(0xFFEDF3FB),
                    Color.alphaBlend(
                      scheme.secondary.withValues(alpha: 0.10),
                      const Color(0xFFF8FBFF),
                    ),
                  ],
          ),
          lightDirection: defaultLightDirection,
          cardShadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.08),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
            BoxShadow(
              color: primary.withValues(alpha: isDark ? 0.12 : 0.06),
              blurRadius: 12,
              offset: const Offset(0, 2),
            ),
          ],
          controlShadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.06),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
          pressedShadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
          floatingShadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.14),
              blurRadius: 32,
              offset: const Offset(0, 14),
            ),
          ],
          innerHighlightColor: Colors.white.withValues(
            alpha: isDark ? 0.20 : 0.65,
          ),
          innerShadeColor: primary.withValues(alpha: isDark ? 0.10 : 0.05),
          displayTracking: -0.5,
          monoLabels: false,
          numericFeatures: const [FontFeature.tabularFigures()],
          headingWeight: FontWeight.w700,
          pressSpring: const SpringDescription(
            mass: 1,
            stiffness: 380,
            damping: 26,
          ),
          layoutSpring: const SpringDescription(
            mass: 1,
            stiffness: 320,
            damping: 28,
          ),
          pressedScale: 0.97,
          pressedOffset: Offset.zero,
          invertOnPress: false,
          showGridHairlines: false,
          accentDotColor: primary,
        );

      case AppDesignStyle.skeuomorphism:
        final canvas = isDark
            ? const Color(0xFF1A1C20)
            : const Color(0xFFE7E4DE);
        final card = isDark ? const Color(0xFF262A30) : const Color(0xFFF6F4F0);
        final elevated = isDark
            ? const Color(0xFF30353D)
            : const Color(0xFFFFFEFC);
        final border = isDark
            ? Colors.black.withValues(alpha: 0.55)
            : const Color(0xFFBDB6A8).withValues(alpha: 0.85);
        return StyleSpec(
          physics: MaterialPhysics.skeuomorphism,
          displayNameRu: 'Скевоморфизм',
          displayNameEn: 'Skeuomorphism',
          outerRadius: 16,
          controlRadius: 10,
          pillRadius: 10,
          cardPadding: 16,
          sectionGap: 18,
          elementGap: 12,
          densityScale: 1.0,
          borderWidth: 1,
          borderColor: border,
          highlightBorderColor: primary.withValues(alpha: 0.6),
          surfaceCanvas: canvas,
          surfaceCard: card,
          surfaceElevated: elevated,
          surfaceOverlay: elevated,
          blurSigma: 0,
          surfaceGradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isDark
                ? [const Color(0xFF22252B), const Color(0xFF15171B)]
                : [const Color(0xFFECE9E3), const Color(0xFFDDD8CF)],
          ),
          lightDirection: const Offset(0, -1),
          cardShadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.16),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
            BoxShadow(
              color: Colors.white.withValues(alpha: isDark ? 0.08 : 0.72),
              blurRadius: 1,
              offset: const Offset(0, -1),
            ),
          ],
          controlShadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.18),
              blurRadius: 6,
              offset: const Offset(0, 3),
            ),
            BoxShadow(
              color: Colors.white.withValues(alpha: isDark ? 0.10 : 0.80),
              blurRadius: 0.5,
              offset: const Offset(0, -1),
            ),
          ],
          pressedShadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.14),
              blurRadius: 2,
              offset: const Offset(0, 1),
            ),
          ],
          floatingShadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.58 : 0.24),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
          innerHighlightColor: Colors.white.withValues(
            alpha: isDark ? 0.11 : 0.75,
          ),
          innerShadeColor: Colors.black.withValues(alpha: isDark ? 0.32 : 0.12),
          displayTracking: -0.3,
          monoLabels: false,
          numericFeatures: const [FontFeature.tabularFigures()],
          headingWeight: FontWeight.w800,
          pressSpring: const SpringDescription(
            mass: 1,
            stiffness: 520,
            damping: 30,
          ),
          layoutSpring: const SpringDescription(
            mass: 1,
            stiffness: 420,
            damping: 30,
          ),
          pressedScale: 0.99,
          pressedOffset: const Offset(0, 1.5),
          invertOnPress: false,
          showGridHairlines: false,
          accentDotColor: primary,
        );

      case AppDesignStyle.neumorphism:
        final base = isDark
            ? const Color(0xFF1F242D)
            : Color.alphaBlend(
                const Color(0xFF7B8794).withValues(alpha: 0.08),
                const Color(0xFFE6EBF1),
              );
        final card = isDark ? const Color(0xFF232832) : const Color(0xFFE8EDF3);
        final lightShadow = isDark
            ? Colors.white.withValues(alpha: 0.065)
            : Colors.white.withValues(alpha: 0.92);
        final darkShadow = isDark
            ? Colors.black.withValues(alpha: 0.52)
            : const Color(0xFF9AA5B1).withValues(alpha: 0.42);
        return StyleSpec(
          physics: MaterialPhysics.neumorphism,
          displayNameRu: 'Неоморфизм',
          displayNameEn: 'Neumorphism',
          outerRadius: 22,
          controlRadius: 14,
          pillRadius: 99,
          cardPadding: 18,
          sectionGap: 20,
          elementGap: 14,
          densityScale: 1.04,
          borderWidth: 0,
          borderColor: isDark
              ? const Color(0x24FFFFFF)
              : const Color(0x24000000),
          highlightBorderColor: primary.withValues(alpha: 0.45),
          surfaceCanvas: base,
          surfaceCard: card,
          surfaceElevated: isDark
              ? const Color(0xFF282E3A)
              : const Color(0xFFEEF2F7),
          surfaceOverlay: card,
          blurSigma: 0,
          surfaceGradient: null,
          lightDirection: defaultLightDirection,
          cardShadows: [
            BoxShadow(
              color: lightShadow,
              blurRadius: 14,
              offset: const Offset(-6, -6),
            ),
            BoxShadow(
              color: darkShadow,
              blurRadius: 16,
              offset: const Offset(6, 6),
            ),
          ],
          controlShadows: [
            BoxShadow(
              color: lightShadow,
              blurRadius: 9,
              offset: const Offset(-4, -4),
            ),
            BoxShadow(
              color: darkShadow,
              blurRadius: 10,
              offset: const Offset(4, 4),
            ),
          ],
          pressedShadows: [
            BoxShadow(
              color: darkShadow.withValues(alpha: isDark ? 0.36 : 0.25),
              blurRadius: 4,
              offset: const Offset(2, 2),
            ),
            BoxShadow(
              color: lightShadow.withValues(alpha: isDark ? 0.04 : 0.55),
              blurRadius: 4,
              offset: const Offset(-2, -2),
            ),
          ],
          floatingShadows: [
            BoxShadow(
              color: darkShadow,
              blurRadius: 22,
              offset: const Offset(10, 10),
            ),
            BoxShadow(
              color: lightShadow,
              blurRadius: 18,
              offset: const Offset(-8, -8),
            ),
          ],
          innerHighlightColor: lightShadow,
          innerShadeColor: darkShadow,
          displayTracking: -0.4,
          monoLabels: false,
          numericFeatures: const [FontFeature.tabularFigures()],
          headingWeight: FontWeight.w700,
          pressSpring: const SpringDescription(
            mass: 1,
            stiffness: 360,
            damping: 30,
          ),
          layoutSpring: const SpringDescription(
            mass: 1,
            stiffness: 340,
            damping: 30,
          ),
          pressedScale: 0.985,
          pressedOffset: Offset.zero,
          invertOnPress: false,
          showGridHairlines: false,
          accentDotColor: primary,
        );

      case AppDesignStyle.neobrutalism:
        final canvas = isDark
            ? const Color(0xFF121318)
            : const Color(0xFFF9F5EB);
        final card = isDark ? const Color(0xFF1E2028) : const Color(0xFFFFFFFF);
        final ink = isDark ? const Color(0xFFF4F4F0) : const Color(0xFF111111);
        return StyleSpec(
          physics: MaterialPhysics.neobrutalism,
          displayNameRu: 'Необрутализм',
          displayNameEn: 'Neobrutalism',
          outerRadius: 6,
          controlRadius: 4,
          pillRadius: 4,
          cardPadding: 16,
          sectionGap: 18,
          elementGap: 12,
          densityScale: 0.98,
          borderWidth: 2.5,
          borderColor: ink,
          highlightBorderColor: primary,
          surfaceCanvas: canvas,
          surfaceCard: card,
          surfaceElevated: isDark
              ? const Color(0xFF282B36)
              : Color.alphaBlend(
                  primary.withValues(alpha: 0.10),
                  const Color(0xFFFFFFFF),
                ),
          surfaceOverlay: card,
          blurSigma: 0,
          surfaceGradient: null,
          lightDirection: defaultLightDirection,
          cardShadows: [
            BoxShadow(color: ink, blurRadius: 0, offset: const Offset(4, 4)),
          ],
          controlShadows: [
            BoxShadow(color: ink, blurRadius: 0, offset: const Offset(3, 3)),
          ],
          pressedShadows: const [],
          floatingShadows: [
            BoxShadow(color: ink, blurRadius: 0, offset: const Offset(6, 6)),
          ],
          innerHighlightColor: Colors.transparent,
          innerShadeColor: Colors.transparent,
          displayTracking: -0.8,
          monoLabels: true,
          numericFeatures: const [FontFeature.tabularFigures()],
          headingWeight: FontWeight.w900,
          pressSpring: const SpringDescription(
            mass: 1,
            stiffness: 700,
            damping: 34,
          ),
          layoutSpring: const SpringDescription(
            mass: 1,
            stiffness: 620,
            damping: 32,
          ),
          pressedScale: 1.0,
          pressedOffset: const Offset(4, 4),
          invertOnPress: false,
          showGridHairlines: false,
          accentDotColor: primary,
        );

      case AppDesignStyle.claymorphism:
        final canvas = isDark
            ? Color.alphaBlend(
                primary.withValues(alpha: 0.08),
                const Color(0xFF151822),
              )
            : Color.alphaBlend(
                primary.withValues(alpha: 0.08),
                const Color(0xFFF3F6FC),
              );
        final card = isDark
            ? Color.alphaBlend(
                Colors.white.withValues(alpha: 0.08),
                const Color(0xFF202535),
              )
            : Color.alphaBlend(
                primary.withValues(alpha: 0.03),
                const Color(0xFFFFFFFF),
              );
        return StyleSpec(
          physics: MaterialPhysics.claymorphism,
          displayNameRu: 'Клейморфизм',
          displayNameEn: 'Claymorphism',
          outerRadius: 28,
          controlRadius: 20,
          pillRadius: 99,
          cardPadding: 18,
          sectionGap: 20,
          elementGap: 14,
          densityScale: 1.05,
          borderWidth: 1.5,
          borderColor: Colors.white.withValues(alpha: isDark ? 0.14 : 0.90),
          highlightBorderColor: primary.withValues(alpha: 0.45),
          surfaceCanvas: canvas,
          surfaceCard: card,
          surfaceElevated: isDark
              ? const Color(0xFF2A3145)
              : const Color(0xFFFFFFFF),
          surfaceOverlay: card,
          blurSigma: 0,
          surfaceGradient: null,
          lightDirection: defaultLightDirection,
          cardShadows: [
            BoxShadow(
              color: primary.withValues(alpha: isDark ? 0.24 : 0.16),
              blurRadius: 22,
              offset: const Offset(0, 12),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.08),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
          controlShadows: [
            BoxShadow(
              color: primary.withValues(alpha: isDark ? 0.28 : 0.20),
              blurRadius: 14,
              offset: const Offset(0, 7),
            ),
          ],
          pressedShadows: [
            BoxShadow(
              color: primary.withValues(alpha: isDark ? 0.18 : 0.12),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
          floatingShadows: [
            BoxShadow(
              color: primary.withValues(alpha: isDark ? 0.36 : 0.24),
              blurRadius: 28,
              offset: const Offset(0, 14),
            ),
          ],
          innerHighlightColor: Colors.white.withValues(
            alpha: isDark ? 0.18 : 0.85,
          ),
          innerShadeColor: primary.withValues(alpha: isDark ? 0.16 : 0.12),
          displayTracking: -0.4,
          monoLabels: false,
          numericFeatures: const [FontFeature.tabularFigures()],
          headingWeight: FontWeight.w800,
          pressSpring: const SpringDescription(
            mass: 1,
            stiffness: 300,
            damping: 18,
          ),
          layoutSpring: const SpringDescription(
            mass: 1,
            stiffness: 280,
            damping: 20,
          ),
          pressedScale: 0.95,
          pressedOffset: Offset.zero,
          invertOnPress: false,
          showGridHairlines: false,
          accentDotColor: primary,
        );
    }
  }

  @override
  StyleSpec copyWith({
    MaterialPhysics? physics,
    String? displayNameRu,
    String? displayNameEn,
    double? outerRadius,
    double? controlRadius,
    double? pillRadius,
    double? cardPadding,
    double? sectionGap,
    double? elementGap,
    double? densityScale,
    double? borderWidth,
    Color? borderColor,
    Color? highlightBorderColor,
    Color? surfaceCanvas,
    Color? surfaceCard,
    Color? surfaceElevated,
    Color? surfaceOverlay,
    double? blurSigma,
    Gradient? surfaceGradient,
    Offset? lightDirection,
    List<BoxShadow>? cardShadows,
    List<BoxShadow>? controlShadows,
    List<BoxShadow>? pressedShadows,
    List<BoxShadow>? floatingShadows,
    Color? innerHighlightColor,
    Color? innerShadeColor,
    double? displayTracking,
    bool? monoLabels,
    List<FontFeature>? numericFeatures,
    FontWeight? headingWeight,
    SpringDescription? pressSpring,
    SpringDescription? layoutSpring,
    double? pressedScale,
    Offset? pressedOffset,
    bool? invertOnPress,
    bool? showGridHairlines,
    Color? accentDotColor,
  }) {
    return StyleSpec(
      physics: physics ?? this.physics,
      displayNameRu: displayNameRu ?? this.displayNameRu,
      displayNameEn: displayNameEn ?? this.displayNameEn,
      outerRadius: outerRadius ?? this.outerRadius,
      controlRadius: controlRadius ?? this.controlRadius,
      pillRadius: pillRadius ?? this.pillRadius,
      cardPadding: cardPadding ?? this.cardPadding,
      sectionGap: sectionGap ?? this.sectionGap,
      elementGap: elementGap ?? this.elementGap,
      densityScale: densityScale ?? this.densityScale,
      borderWidth: borderWidth ?? this.borderWidth,
      borderColor: borderColor ?? this.borderColor,
      highlightBorderColor: highlightBorderColor ?? this.highlightBorderColor,
      surfaceCanvas: surfaceCanvas ?? this.surfaceCanvas,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceOverlay: surfaceOverlay ?? this.surfaceOverlay,
      blurSigma: blurSigma ?? this.blurSigma,
      surfaceGradient: surfaceGradient ?? this.surfaceGradient,
      lightDirection: lightDirection ?? this.lightDirection,
      cardShadows: cardShadows ?? this.cardShadows,
      controlShadows: controlShadows ?? this.controlShadows,
      pressedShadows: pressedShadows ?? this.pressedShadows,
      floatingShadows: floatingShadows ?? this.floatingShadows,
      innerHighlightColor: innerHighlightColor ?? this.innerHighlightColor,
      innerShadeColor: innerShadeColor ?? this.innerShadeColor,
      displayTracking: displayTracking ?? this.displayTracking,
      monoLabels: monoLabels ?? this.monoLabels,
      numericFeatures: numericFeatures ?? this.numericFeatures,
      headingWeight: headingWeight ?? this.headingWeight,
      pressSpring: pressSpring ?? this.pressSpring,
      layoutSpring: layoutSpring ?? this.layoutSpring,
      pressedScale: pressedScale ?? this.pressedScale,
      pressedOffset: pressedOffset ?? this.pressedOffset,
      invertOnPress: invertOnPress ?? this.invertOnPress,
      showGridHairlines: showGridHairlines ?? this.showGridHairlines,
      accentDotColor: accentDotColor ?? this.accentDotColor,
    );
  }

  @override
  StyleSpec lerp(covariant ThemeExtension<StyleSpec>? other, double t) {
    if (other is! StyleSpec) return this;
    final useOther = t >= 0.5;
    return StyleSpec(
      physics: useOther ? other.physics : physics,
      displayNameRu: useOther ? other.displayNameRu : displayNameRu,
      displayNameEn: useOther ? other.displayNameEn : displayNameEn,
      outerRadius: lerpDouble(outerRadius, other.outerRadius, t)!,
      controlRadius: lerpDouble(controlRadius, other.controlRadius, t)!,
      pillRadius: lerpDouble(pillRadius, other.pillRadius, t)!,
      cardPadding: lerpDouble(cardPadding, other.cardPadding, t)!,
      sectionGap: lerpDouble(sectionGap, other.sectionGap, t)!,
      elementGap: lerpDouble(elementGap, other.elementGap, t)!,
      densityScale: lerpDouble(densityScale, other.densityScale, t)!,
      borderWidth: lerpDouble(borderWidth, other.borderWidth, t)!,
      borderColor: Color.lerp(borderColor, other.borderColor, t)!,
      highlightBorderColor: Color.lerp(
        highlightBorderColor,
        other.highlightBorderColor,
        t,
      )!,
      surfaceCanvas: Color.lerp(surfaceCanvas, other.surfaceCanvas, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceOverlay: Color.lerp(surfaceOverlay, other.surfaceOverlay, t)!,
      blurSigma: lerpDouble(blurSigma, other.blurSigma, t)!,
      surfaceGradient: Gradient.lerp(surfaceGradient, other.surfaceGradient, t),
      lightDirection: Offset.lerp(lightDirection, other.lightDirection, t)!,
      cardShadows: BoxShadow.lerpList(cardShadows, other.cardShadows, t) ?? [],
      controlShadows:
          BoxShadow.lerpList(controlShadows, other.controlShadows, t) ?? [],
      pressedShadows:
          BoxShadow.lerpList(pressedShadows, other.pressedShadows, t) ?? [],
      floatingShadows:
          BoxShadow.lerpList(floatingShadows, other.floatingShadows, t) ?? [],
      innerHighlightColor: Color.lerp(
        innerHighlightColor,
        other.innerHighlightColor,
        t,
      )!,
      innerShadeColor: Color.lerp(innerShadeColor, other.innerShadeColor, t)!,
      displayTracking: lerpDouble(displayTracking, other.displayTracking, t)!,
      monoLabels: useOther ? other.monoLabels : monoLabels,
      numericFeatures: useOther ? other.numericFeatures : numericFeatures,
      headingWeight: FontWeight.lerp(headingWeight, other.headingWeight, t)!,
      pressSpring: useOther ? other.pressSpring : pressSpring,
      layoutSpring: useOther ? other.layoutSpring : layoutSpring,
      pressedScale: lerpDouble(pressedScale, other.pressedScale, t)!,
      pressedOffset: Offset.lerp(pressedOffset, other.pressedOffset, t)!,
      invertOnPress: useOther ? other.invertOnPress : invertOnPress,
      showGridHairlines: useOther ? other.showGridHairlines : showGridHairlines,
      accentDotColor: Color.lerp(accentDotColor, other.accentDotColor, t)!,
    );
  }
}
