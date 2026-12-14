import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/motion/tactile_physics.dart';
import '../../../core/security/app_lock_service.dart';
import '../../../core/theme/style_spec.dart';
import '../../../shared/widgets/craft_surface.dart';

class AppLockScreen extends StatefulWidget {
  const AppLockScreen({
    super.key,
    required this.isRussian,
    required this.biometricsEnabled,
    required this.lockService,
    required this.onUnlocked,
  });

  final bool isRussian;
  final bool biometricsEnabled;
  final AppLockService lockService;
  final VoidCallback onUnlocked;

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen>
    with SingleTickerProviderStateMixin {
  String _pin = '';
  bool _checking = false;
  bool _biometricsAvailable = false;
  String? _errorText;
  late final AnimationController _shakeController;

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _initBiometrics();
  }

  Future<void> _initBiometrics() async {
    if (!widget.biometricsEnabled) return;
    final available = await widget.lockService.canUseBiometrics();
    if (!mounted) return;
    setState(() => _biometricsAvailable = available);
    if (available) {
      await _tryBiometric();
    }
  }

  Future<void> _tryBiometric() async {
    if (_checking) return;
    setState(() => _checking = true);
    final ok = await widget.lockService.authenticateBiometric(
      reason: widget.isRussian
          ? 'Подтвердите личность для входа в приложение'
          : 'Authenticate to unlock the app',
    );
    if (!mounted) return;
    setState(() => _checking = false);
    if (ok) {
      widget.onUnlocked();
    }
  }

  Future<void> _onDigit(String digit) async {
    if (_checking || _pin.length >= 4) return;
    setState(() {
      _errorText = null;
      _pin += digit;
    });
    if (_pin.length == 4) {
      setState(() => _checking = true);
      final ok = await widget.lockService.verifyPin(_pin);
      if (!mounted) return;
      if (ok) {
        widget.onUnlocked();
      } else {
        HapticFeedback.heavyImpact();
        setState(() {
          _checking = false;
          _pin = '';
          _errorText = widget.isRussian ? 'Неверный PIN-код' : 'Incorrect PIN';
        });
        final disableAnimations =
            MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        if (!disableAnimations) {
          _shakeController.forward(from: 0);
        }
      }
    }
  }

  void _onBackspace() {
    if (_checking || _pin.isEmpty) return;
    setState(() {
      _errorText = null;
      _pin = _pin.substring(0, _pin.length - 1);
    });
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return CraftBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Padding(
                padding: EdgeInsets.all(style.sectionGap),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CraftCard(
                      elevated: true,
                      padding: const EdgeInsets.all(16),
                      child: Icon(
                        Icons.lock_outline_rounded,
                        size: 32,
                        color: scheme.primary,
                      ),
                    ),
                    SizedBox(height: style.sectionGap),
                    Text(
                      widget.isRussian ? 'Введите PIN-код' : 'Enter PIN',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: style.headingWeight,
                        letterSpacing: style.displayTracking,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 20,
                      child: Text(
                        _errorText ??
                            (widget.isRussian
                                ? 'Доступ к данным защищён'
                                : 'Your data is protected'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: _errorText != null
                              ? scheme.error
                              : scheme.onSurfaceVariant,
                          fontWeight: _errorText != null
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                    SizedBox(height: style.sectionGap),
                    AnimatedBuilder(
                      animation: _shakeController,
                      builder: (context, child) {
                        final offset =
                            math.sin(_shakeController.value * math.pi * 4) *
                            10 *
                            (1.0 - _shakeController.value);
                        return Transform.translate(
                          offset: Offset(offset, 0),
                          child: child,
                        );
                      },
                      child: _PinDotsRow(
                        length: _pin.length,
                        hasError: _errorText != null,
                      ),
                    ),
                    SizedBox(height: style.sectionGap * 1.25),
                    _PinPad(
                      onDigit: _onDigit,
                      onBackspace: _onBackspace,
                      showBiometrics:
                          widget.biometricsEnabled && _biometricsAvailable,
                      onBiometric: _tryBiometric,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool> showPinSetupDialog(
  BuildContext context, {
  required bool isRussian,
  required AppLockService lockService,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (_) =>
        _PinSetupDialog(isRussian: isRussian, lockService: lockService),
  );
  return result == true;
}

class _PinSetupDialog extends StatefulWidget {
  const _PinSetupDialog({required this.isRussian, required this.lockService});

  final bool isRussian;
  final AppLockService lockService;

  @override
  State<_PinSetupDialog> createState() => _PinSetupDialogState();
}

class _PinSetupDialogState extends State<_PinSetupDialog> {
  String _firstPin = '';
  String _current = '';
  bool _confirmStep = false;
  bool _saving = false;
  String? _error;

  Future<void> _onDigit(String d) async {
    if (_saving || _current.length >= 4) return;
    setState(() {
      _error = null;
      _current += d;
    });
    if (_current.length < 4) return;

    if (!_confirmStep) {
      setState(() {
        _firstPin = _current;
        _current = '';
        _confirmStep = true;
      });
      return;
    }

    if (_current != _firstPin) {
      HapticFeedback.heavyImpact();
      setState(() {
        _current = '';
        _firstPin = '';
        _confirmStep = false;
        _error = widget.isRussian
            ? 'PIN-коды не совпадают, попробуйте снова'
            : 'PINs do not match, try again';
      });
      return;
    }

    setState(() => _saving = true);
    try {
      await widget.lockService.setPin(_current);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _current = '';
          _error = widget.isRussian
              ? 'Не удалось сохранить PIN'
              : 'Failed to save PIN';
        });
      }
    }
  }

  void _onBackspace() {
    if (_saving || _current.isEmpty) return;
    setState(() {
      _error = null;
      _current = _current.substring(0, _current.length - 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final style = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return Dialog(
      backgroundColor: style.surfaceOverlay,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(style.outerRadius),
        side: style.borderWidth > 0
            ? BorderSide(color: style.borderColor, width: style.borderWidth)
            : BorderSide.none,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Padding(
          padding: EdgeInsets.all(style.cardPadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _confirmStep
                          ? (widget.isRussian
                                ? 'Повторите PIN-код'
                                : 'Confirm PIN')
                          : (widget.isRussian
                                ? 'Новый PIN-код'
                                : 'Create PIN'),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: style.headingWeight,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: widget.isRussian ? 'Отмена' : 'Cancel',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context, false),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 20,
                child: Text(
                  _error ??
                      (_confirmStep
                          ? (widget.isRussian
                                ? 'Введите 4 цифры ещё раз'
                                : 'Re-enter 4 digits')
                          : (widget.isRussian
                                ? 'Придумайте 4-значный PIN'
                                : 'Choose a 4-digit PIN')),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: _error != null
                        ? scheme.error
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
              SizedBox(height: style.elementGap),
              _PinDotsRow(length: _current.length, hasError: _error != null),
              SizedBox(height: style.sectionGap),
              _PinPad(
                onDigit: _onDigit,
                onBackspace: _onBackspace,
                showBiometrics: false,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PinDotsRow extends StatelessWidget {
  const _PinDotsRow({required this.length, required this.hasError});

  final int length;
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final activeColor = hasError ? scheme.error : scheme.primary;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < 4; i++) ...[
          if (i > 0) const SizedBox(width: 18),
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < length
                  ? activeColor
                  : scheme.onSurface.withValues(alpha: 0.14),
              border: Border.all(
                color: i < length ? activeColor : scheme.outlineVariant,
                width: 1.5,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _PinPad extends StatelessWidget {
  const _PinPad({
    required this.onDigit,
    required this.onBackspace,
    required this.showBiometrics,
    this.onBiometric,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final bool showBiometrics;
  final VoidCallback? onBiometric;

  @override
  Widget build(BuildContext context) {
    const gap = 12.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _PadDigitButton(digit: '1', onTap: () => onDigit('1')),
            const SizedBox(width: gap),
            _PadDigitButton(digit: '2', onTap: () => onDigit('2')),
            const SizedBox(width: gap),
            _PadDigitButton(digit: '3', onTap: () => onDigit('3')),
          ],
        ),
        const SizedBox(height: gap),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _PadDigitButton(digit: '4', onTap: () => onDigit('4')),
            const SizedBox(width: gap),
            _PadDigitButton(digit: '5', onTap: () => onDigit('5')),
            const SizedBox(width: gap),
            _PadDigitButton(digit: '6', onTap: () => onDigit('6')),
          ],
        ),
        const SizedBox(height: gap),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _PadDigitButton(digit: '7', onTap: () => onDigit('7')),
            const SizedBox(width: gap),
            _PadDigitButton(digit: '8', onTap: () => onDigit('8')),
            const SizedBox(width: gap),
            _PadDigitButton(digit: '9', onTap: () => onDigit('9')),
          ],
        ),
        const SizedBox(height: gap),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (showBiometrics)
              _PadActionButton(
                icon: Icons.fingerprint_rounded,
                onTap: onBiometric,
              )
            else
              const SizedBox(width: 72, height: 60),
            const SizedBox(width: gap),
            _PadDigitButton(digit: '0', onTap: () => onDigit('0')),
            const SizedBox(width: gap),
            _PadActionButton(
              icon: Icons.backspace_outlined,
              onTap: onBackspace,
            ),
          ],
        ),
      ],
    );
  }
}

class _PadDigitButton extends StatelessWidget {
  const _PadDigitButton({required this.digit, required this.onTap});

  final String digit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = StyleSpec.of(context);
    final theme = Theme.of(context);
    return SizedBox(
      width: 72,
      height: 60,
      child: TactilePressable(
        onTap: onTap,
        enableHaptics: true,
        borderRadius: BorderRadius.circular(style.controlRadius),
        child: CraftCard(
          padding: EdgeInsets.zero,
          child: Center(
            child: Text(
              digit,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: style.headingWeight,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PadActionButton extends StatelessWidget {
  const _PadActionButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 72,
      height: 60,
      child: TactilePressable(
        onTap: onTap,
        enableHaptics: true,
        borderRadius: BorderRadius.circular(style.controlRadius),
        child: Center(
          child: Icon(icon, size: 26, color: scheme.onSurface),
        ),
      ),
    );
  }
}
