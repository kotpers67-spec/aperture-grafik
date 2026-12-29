import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/formatting/currency_formatter.dart';
import '../../core/motion/tactile_physics.dart';
import '../../core/theme/style_spec.dart';
import '../../domain/models.dart';

/// Full-screen material canvas reacting to the active [StyleSpec].
class CraftBackdrop extends StatelessWidget {
  const CraftBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget background;
    if (spec.physics == MaterialPhysics.liquidGlass &&
        spec.surfaceGradient != null) {
      background = DecoratedBox(
        decoration: BoxDecoration(gradient: spec.surfaceGradient),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              top: -90,
              left: -60,
              child: _AmbientBlob(
                size: 260,
                color: scheme.primary.withValues(alpha: isDark ? 0.24 : 0.16),
              ),
            ),
            Positioned(
              bottom: -110,
              right: -70,
              child: _AmbientBlob(
                size: 300,
                color: scheme.secondary.withValues(alpha: isDark ? 0.20 : 0.14),
              ),
            ),
          ],
        ),
      );
    } else if (spec.showGridHairlines) {
      background = ColoredBox(
        color: spec.surfaceCanvas,
        child: CustomPaint(
          painter: _SwissGridPainter(
            color: spec.borderColor.withValues(alpha: isDark ? 0.08 : 0.16),
          ),
        ),
      );
    } else if (spec.surfaceGradient != null) {
      background = DecoratedBox(
        decoration: BoxDecoration(gradient: spec.surfaceGradient),
      );
    } else {
      background = ColoredBox(color: spec.surfaceCanvas);
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(child: background),
        child,
      ],
    );
  }
}

class _AmbientBlob extends StatelessWidget {
  const _AmbientBlob({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ),
      ),
    );
  }
}

class _SwissGridPainter extends CustomPainter {
  const _SwissGridPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 24.0;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 0.75;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SwissGridPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Physically styled card honoring concentric radii, multi-layer shadows,
/// blur refraction (Liquid Glass), beveled rims (Skeuomorphism), dual shadows
/// (Neumorphism), hard ink drop (Neobrutalism), and clay sheen (Claymorphism).
class CraftCard extends StatelessWidget {
  const CraftCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.onTap,
    this.onLongPress,
    this.elevated = false,
    this.borderColorOverride,
    this.backgroundColorOverride,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool elevated;
  final Color? borderColorOverride;
  final Color? backgroundColorOverride;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final radius = BorderRadius.circular(spec.outerRadius);
    final effectivePadding = padding ?? EdgeInsets.all(spec.cardPadding);
    final effectiveBg =
        backgroundColorOverride ??
        (elevated ? spec.surfaceElevated : spec.surfaceCard);
    final effectiveBorderColor = borderColorOverride ?? spec.borderColor;

    Widget buildSurface({double pressProgress = 0.0}) {
      final pressed = pressProgress > 0.35;
      final shadows = pressed
          ? spec.pressedShadows
          : (elevated ? spec.floatingShadows : spec.cardShadows);

      final BoxBorder? border = spec.borderWidth > 0
          ? Border.all(
              color: effectiveBorderColor,
              width: spec.borderWidth,
            )
          : null;

      Widget inner = Padding(padding: effectivePadding, child: child);

      // Material-specific inner bevel / specular highlight
      if (spec.physics == MaterialPhysics.skeuomorphism ||
          spec.physics == MaterialPhysics.claymorphism) {
        inner = DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                spec.innerHighlightColor.withValues(alpha: 0.28),
                Colors.transparent,
                spec.innerShadeColor.withValues(alpha: 0.14),
              ],
              stops: const [0.0, 0.45, 1.0],
            ),
          ),
          child: inner,
        );
      } else if (spec.physics == MaterialPhysics.liquidGlass) {
        inner = DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                spec.innerHighlightColor.withValues(alpha: 0.32),
                Colors.transparent,
              ],
            ),
          ),
          child: inner,
        );
      }

      if (spec.blurSigma > 0 && effectiveBg.a < 0.99) {
        final glassBody = ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: spec.blurSigma,
              sigmaY: spec.blurSigma,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: effectiveBg,
                borderRadius: radius,
                border: border,
              ),
              child: inner,
            ),
          ),
        );
        final shadowed = shadows.isEmpty
            ? glassBody
            : CustomPaint(
                painter: _OuterShadowPainter(shadows: shadows, radius: radius),
                child: glassBody,
              );
        return margin == null ? shadowed : Padding(padding: margin!, child: shadowed);
      }

      return Container(
        margin: margin,
        decoration: BoxDecoration(
          color: effectiveBg,
          borderRadius: radius,
          border: border,
          boxShadow: shadows,
        ),
        child: ClipRRect(borderRadius: radius, child: inner),
      );
    }

    if (onTap == null && onLongPress == null) {
      return buildSurface();
    }

    return Semantics(
      button: true,
      child: TactilePressable(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: radius,
        builder: (context, progress, _) => buildSurface(pressProgress: progress),
        child: const SizedBox.shrink(),
      ),
    );
  }
}

class _OuterShadowPainter extends CustomPainter {
  const _OuterShadowPainter({required this.shadows, required this.radius});

  final List<BoxShadow> shadows;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (shadows.isEmpty || size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = radius.toRRect(rect);
    var maxExtent = 32.0;
    for (final s in shadows) {
      final extent =
          s.blurRadius * 2 +
          s.spreadRadius.abs() +
          math.max(s.offset.dx.abs(), s.offset.dy.abs());
      if (extent > maxExtent) maxExtent = extent;
    }
    // Clip out the translucent card interior so BackdropFilter never blurs
    // the card's own drop shadow into muddy gray glass.
    final outsideClip = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(rect.inflate(maxExtent))
      ..addRRect(rrect);
    canvas.save();
    canvas.clipPath(outsideClip);
    for (final s in shadows) {
      final shadowRRect = radius.toRRect(
        rect.shift(s.offset).inflate(s.spreadRadius),
      );
      canvas.drawRRect(shadowRRect, s.toPaint());
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OuterShadowPainter oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.shadows != shadows;
}

/// Tactile primary/secondary button adapting to [StyleSpec] press physics.
class CraftButton extends StatelessWidget {
  const CraftButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.secondary = false,
    this.expand = false,
    this.maxLines = 1,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool secondary;
  final bool expand;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(spec.controlRadius);
    final enabled = onPressed != null;

    final bg = secondary ? spec.surfaceElevated : scheme.primary;
    final fg = secondary ? scheme.onSurface : scheme.onPrimary;
    final border = switch (spec.physics) {
      MaterialPhysics.neobrutalism => Border.all(
        color: spec.borderColor,
        width: spec.borderWidth,
      ),
      MaterialPhysics.swiss || MaterialPhysics.skeuomorphism => Border.all(
        color: secondary ? spec.borderColor : scheme.primary,
        width: spec.borderWidth > 0 ? spec.borderWidth : 1,
      ),
      MaterialPhysics.liquidGlass => Border.all(
        color: spec.borderColor,
        width: 1,
      ),
      _ => null,
    };

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: TactilePressable(
        enabled: enabled,
        onTap: onPressed,
        enableHaptics: true,
        borderRadius: radius,
        builder: (context, progress, child) {
          final pressed = progress > 0.35;
          return Opacity(
            opacity: enabled ? 1.0 : 0.45,
            child: Container(
              width: expand ? double.infinity : null,
              constraints: const BoxConstraints(minHeight: 50),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: radius,
                border: border,
                boxShadow: pressed ? spec.pressedShadows : spec.controlShadows,
              ),
              child: child,
            ),
          );
        },
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 19, color: fg),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: fg,
                  fontFeatures: spec.numericFeatures,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact pill badge with concentric radius derived from [StyleSpec].
class CraftPill extends StatelessWidget {
  const CraftPill({
    super.key,
    required this.label,
    this.icon,
    this.color,
    this.foregroundColor,
  });

  final String label;
  final IconData? icon;
  final Color? color;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final bg = color ?? scheme.primaryContainer;
    final fg = foregroundColor ?? scheme.onPrimaryContainer;
    final radius = BorderRadius.circular(spec.pillRadius);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: spec.physics == MaterialPhysics.neobrutalism
            ? Border.all(color: spec.borderColor, width: 1.5)
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: fg,
                fontWeight: FontWeight.w700,
                fontFeatures: spec.numericFeatures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tabular-figure money label that smoothly masks itself when privacy mode is on.
class CraftMoneyText extends StatelessWidget {
  const CraftMoneyText(
    this.formattedAmount, {
    super.key,
    this.hidden = false,
    this.mask,
    this.currency,
    this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign,
  });

  final String formattedAmount;
  final bool hidden;
  final String? mask;
  final Currency? currency;
  final TextStyle? style;
  final int maxLines;
  final TextOverflow overflow;
  final TextAlign? textAlign;

  String _resolvedMask() {
    if (mask != null) return mask!;
    if (currency != null) return '•••• ${currency!.symbol}';
    for (final c in Currency.values) {
      if (formattedAmount.contains(c.symbol)) {
        return '•••• ${c.symbol}';
      }
    }
    return '••••';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedAmountText(
      hidden ? _resolvedMask() : formattedAmount,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
    );
  }
}

/// Live mini-preview tile for selecting one of the 6 [AppDesignStyle]s.
/// Shows real border, shadow, radius and responds to press with spring physics.
class StylePreviewTile extends StatelessWidget {
  const StylePreviewTile({
    super.key,
    required this.style,
    required this.scheme,
    required this.brightness,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.currency = Currency.rub,
    this.sampleAmountMinor = 1245000,
  });

  final AppDesignStyle style;
  final ColorScheme scheme;
  final Brightness brightness;
  final bool selected;
  final VoidCallback onTap;
  final String? subtitle;
  final Currency currency;
  final int sampleAmountMinor;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.fromDesignStyle(style, scheme, brightness);
    final isRu = Localizations.localeOf(context).languageCode == 'ru';
    final title = isRu ? spec.displayNameRu : spec.displayNameEn;
    final outerRadius = BorderRadius.circular(spec.outerRadius);
    final innerRadius = BorderRadius.circular(spec.innerRadius(10));
    final sampleAmount = formatMoneyMinor(
      sampleAmountMinor,
      currency: currency,
      isRussian: isRu,
    );
    final unselectedBorder = spec.borderColor.a > 0
        ? spec.borderColor
        : scheme.outlineVariant;

    return Theme(
      data: Theme.of(context).copyWith(extensions: [spec]),
      child: Semantics(
        button: true,
        selected: selected,
        label: subtitle != null ? '$title, $subtitle' : title,
        child: TactilePressable(
          onTap: onTap,
          borderRadius: outerRadius,
          enableHaptics: true,
          builder: (context, progress, child) {
            final pressed = progress > 0.35;
            return Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: spec.surfaceCanvas,
                borderRadius: outerRadius,
                border: Border.all(
                  color: selected ? scheme.primary : unselectedBorder,
                  width: selected
                      ? (spec.borderWidth > 2 ? spec.borderWidth : 2)
                      : (spec.borderWidth > 0 ? spec.borderWidth : 1),
                ),
                boxShadow: pressed ? spec.pressedShadows : spec.cardShadows,
              ),
              child: child,
            );
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: spec.surfaceCard,
                  borderRadius: innerRadius,
                  border: spec.borderWidth > 0
                      ? Border.all(
                          color: spec.borderColor,
                          width: spec.borderWidth,
                        )
                      : null,
                  boxShadow: spec.controlShadows,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(
                          spec.physics == MaterialPhysics.swiss ||
                                  spec.physics == MaterialPhysics.neobrutalism
                              ? 3
                              : 99,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        sampleAmount,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: spec.headingWeight,
                          color: scheme.onSurface,
                          fontFeatures: spec.numericFeatures,
                        ),
                      ),
                    ),
                    if (selected)
                      Icon(
                        Icons.check_circle_rounded,
                        size: 16,
                        color: scheme.primary,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
