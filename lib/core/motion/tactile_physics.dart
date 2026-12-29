import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../theme/style_spec.dart';

/// Interruptible spring-driven pressable container that adapts its physical
/// response (scale, translation, shadow collapse, specular flash, or inversion)
/// to the active [MaterialPhysics] in [StyleSpec].
class TactilePressable extends StatefulWidget {
  const TactilePressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius,
    this.enabled = true,
    this.enableHaptics = false,
    this.builder,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius? borderRadius;
  final bool enabled;
  final bool enableHaptics;

  /// Optional builder receiving normalized press progress [0..1] (may briefly
  /// overshoot on underdamped claymorphism springs).
  final Widget Function(BuildContext context, double pressProgress, Widget child)?
  builder;

  @override
  State<TactilePressable> createState() => _TactilePressableState();
}

class _TactilePressableState extends State<TactilePressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void didUpdateWidget(covariant TactilePressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasInteractive =
        oldWidget.enabled &&
        (oldWidget.onTap != null || oldWidget.onLongPress != null);
    final isInteractive =
        widget.enabled && (widget.onTap != null || widget.onLongPress != null);
    if (wasInteractive && !isInteractive && _controller.value != 0.0) {
      _animateTo(0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      _controller.value = target;
      return;
    }
    final spec = StyleSpec.of(context);
    final sim = SpringSimulation(
      spec.pressSpring,
      _controller.value,
      target,
      _controller.velocity,
    );
    _controller.animateWith(sim);
  }

  void _handleTapDown(TapDownDetails _) {
    if (!widget.enabled || (widget.onTap == null && widget.onLongPress == null)) {
      return;
    }
    _animateTo(1.0);
  }

  void _handleTapUp(TapUpDetails _) {
    _animateTo(0.0);
  }

  void _handleTapCancel() {
    _animateTo(0.0);
  }

  void _handleTap() {
    if (!widget.enabled || widget.onTap == null) return;
    if (widget.enableHaptics) {
      HapticFeedback.selectionClick();
    }
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final interactive =
        widget.enabled && (widget.onTap != null || widget.onLongPress != null);
    final radius =
        widget.borderRadius ?? BorderRadius.circular(spec.controlRadius);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: interactive ? _handleTapDown : null,
      onTapUp: interactive ? _handleTapUp : null,
      onTapCancel: interactive ? _handleTapCancel : null,
      onTap: interactive ? _handleTap : null,
      onLongPress: interactive ? widget.onLongPress : null,
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) {
          final p = _controller.value;
          final clamped = p.clamp(0.0, 1.0);
          final scale = 1.0 + (spec.pressedScale - 1.0) * p;
          final dx = spec.pressedOffset.dx * clamped;
          final dy = spec.pressedOffset.dy * clamped;

          Widget content = child!;
          if (widget.builder != null) {
            content = widget.builder!(context, p, content);
          }

          // Specular flash for Liquid Glass & inversion tint for Swiss
          if (spec.physics == MaterialPhysics.liquidGlass && clamped > 0.01) {
            content = Stack(
              fit: StackFit.passthrough,
              children: [
                content,
                Positioned.fill(
                  child: IgnorePointer(
                    child: ClipRRect(
                      borderRadius: radius,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Colors.white.withValues(alpha: 0.22 * clamped),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          } else if (spec.invertOnPress && clamped > 0.01) {
            final scheme = Theme.of(context).colorScheme;
            content = Stack(
              fit: StackFit.passthrough,
              children: [
                content,
                Positioned.fill(
                  child: IgnorePointer(
                    child: ClipRRect(
                      borderRadius: radius,
                      child: ColoredBox(
                        color: scheme.onSurface.withValues(
                          alpha: 0.08 * clamped,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          }

          return Transform.translate(
            offset: Offset(dx, dy),
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.center,
              child: content,
            ),
          );
        },
      ),
    );
  }
}

/// Staggered entrance animation using only Transform + Opacity, capped at 280ms
/// and automatically bypassed when reduced motion is enabled.
class StaggeredEntrance extends StatefulWidget {
  const StaggeredEntrance({
    super.key,
    required this.child,
    this.index = 0,
    this.stepDelayMs = 36,
    this.maxDelayMs = 280,
    this.offsetY = 10,
  });

  final Widget child;
  final int index;
  final int stepDelayMs;
  final int maxDelayMs;
  final double offsetY;

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _progress;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _progress = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      _controller.value = 1.0;
      return;
    }
    final delayMs = math.min(
      widget.index * widget.stepDelayMs,
      widget.maxDelayMs,
    );
    if (delayMs == 0) {
      _controller.forward();
    } else {
      Future<void>.delayed(Duration(milliseconds: delayMs), () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _progress,
      child: widget.child,
      builder: (context, child) {
        final v = _progress.value;
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, widget.offsetY * (1.0 - v)),
            child: child,
          ),
        );
      },
    );
  }
}

/// Smoothly swaps formatted numeric/money text with tabular figures so digits
/// never jitter horizontally during updates.
class AnimatedAmountText extends StatelessWidget {
  const AnimatedAmountText(
    this.text, {
    super.key,
    this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign,
  });

  final String text;
  final TextStyle? style;
  final int maxLines;
  final TextOverflow overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final spec = StyleSpec.of(context);
    final effectiveStyle = (style ?? Theme.of(context).textTheme.titleLarge)
        ?.copyWith(fontFeatures: spec.numericFeatures);

    if (disableAnimations) {
      return Text(
        text,
        style: effectiveStyle,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
      );
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.12),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: Text(
        text,
        key: ValueKey<String>(text),
        style: effectiveStyle,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
      ),
    );
  }
}
