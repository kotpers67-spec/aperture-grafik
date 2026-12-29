import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/motion/tactile_physics.dart';
import '../../../core/security/app_lock_service.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/models.dart';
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
  int _lockoutSeconds = 0;
  Timer? _lockoutTimer;
  late final AnimationController _shakeController;

  Strings get _strings =>
      Strings(widget.isRussian ? AppLanguage.russian : AppLanguage.english);

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _syncLockoutState();
    _initBiometrics();
  }

  Future<void> _syncLockoutState() async {
    final remaining = await widget.lockService.lockoutRemaining();
    if (!mounted) return;
    if (remaining > Duration.zero) {
      _startLockoutTimer(remaining);
    }
  }

  void _startLockoutTimer(Duration remaining) {
    _lockoutTimer?.cancel();
    final initialSeconds = (remaining.inMilliseconds / 1000).ceil();
    if (initialSeconds <= 0) {
      setState(() => _lockoutSeconds = 0);
      return;
    }
    setState(() {
      _lockoutSeconds = initialSeconds;
      _errorText = _strings.pinLockoutCountdown(initialSeconds);
    });
    _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final nextRemaining = await widget.lockService.lockoutRemaining();
      if (!mounted) {
        timer.cancel();
        return;
      }
      final secs = (nextRemaining.inMilliseconds / 1000).ceil();
      if (secs <= 0) {
        timer.cancel();
        setState(() {
          _lockoutSeconds = 0;
          _errorText = null;
        });
      } else {
        setState(() {
          _lockoutSeconds = secs;
          _errorText = _strings.pinLockoutCountdown(secs);
        });
      }
    });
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
      _lockoutTimer?.cancel();
      widget.onUnlocked();
    }
  }

  Future<void> _onDigit(String digit) async {
    if (_checking || _lockoutSeconds > 0 || _pin.length >= 4) return;
    setState(() {
      _errorText = null;
      _pin += digit;
    });
    if (_pin.length == 4) {
      setState(() => _checking = true);
      final ok = await widget.lockService.verifyPin(_pin);
      if (!mounted) return;
      if (ok) {
        _lockoutTimer?.cancel();
        widget.onUnlocked();
      } else {
        HapticFeedback.heavyImpact();
        final lockout = await widget.lockService.lockoutRemaining();
        if (!mounted) return;
        setState(() {
          _checking = false;
          _pin = '';
          _errorText = lockout > Duration.zero
              ? _strings.pinLockoutCountdown(
                  (lockout.inMilliseconds / 1000).ceil(),
                )
              : _strings.wrongPinError;
        });
        if (lockout > Duration.zero) {
          _startLockoutTimer(lockout);
        }
        final disableAnimations =
            MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        if (!disableAnimations) {
          _shakeController.forward(from: 0);
        }
      }
    }
  }

  void _onBackspace() {
    if (_checking || _lockoutSeconds > 0 || _pin.isEmpty) return;
    setState(() {
      _errorText = null;
      _pin = _pin.substring(0, _pin.length - 1);
    });
  }

  @override
  void dispose() {
    _lockoutTimer?.cancel();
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
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: EdgeInsets.all(style.sectionGap),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(
                    0.0,
                    constraints.maxHeight - style.sectionGap * 2,
                  ),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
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
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: style.headingWeight,
                            letterSpacing: style.displayTracking,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 22),
                          child: Text(
                            _errorText ??
                                (widget.isRussian
                                    ? 'Доступ к данным защищён'
                                    : 'Your data is protected'),
                            maxLines: 3,
                            textAlign: TextAlign.center,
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
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _PinPad(
                            isRussian: widget.isRussian,
                            digitsEnabled: _lockoutSeconds <= 0 && !_checking,
                            onDigit: _onDigit,
                            onBackspace: _onBackspace,
                            showBiometrics:
                                widget.biometricsEnabled &&
                                _biometricsAvailable,
                            onBiometric: _tryBiometric,
                          ),
                        ),
                      ],
                    ),
                  ),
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
        child: SingleChildScrollView(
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
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 22),
                child: Text(
                  _error ??
                      (_confirmStep
                          ? (widget.isRussian
                                ? 'Введите 4 цифры ещё раз'
                                : 'Re-enter 4 digits')
                          : (widget.isRussian
                                ? 'Придумайте 4-значный PIN'
                                : 'Choose a 4-digit PIN')),
                  maxLines: 2,
                  textAlign: TextAlign.center,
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
              FittedBox(
                fit: BoxFit.scaleDown,
                child: _PinPad(
                  isRussian: widget.isRussian,
                  onDigit: _onDigit,
                  onBackspace: _onBackspace,
                  showBiometrics: false,
                ),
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
    required this.isRussian,
    required this.onDigit,
    required this.onBackspace,
    required this.showBiometrics,
    this.digitsEnabled = true,
    this.onBiometric,
  });

  final bool isRussian;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final bool showBiometrics;
  final bool digitsEnabled;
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
            _PadDigitButton(
              digit: '1',
              enabled: digitsEnabled,
              onTap: () => onDigit('1'),
            ),
            const SizedBox(width: gap),
            _PadDigitButton(
              digit: '2',
              enabled: digitsEnabled,
              onTap: () => onDigit('2'),
            ),
            const SizedBox(width: gap),
            _PadDigitButton(
              digit: '3',
              enabled: digitsEnabled,
              onTap: () => onDigit('3'),
            ),
          ],
        ),
        const SizedBox(height: gap),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _PadDigitButton(
              digit: '4',
              enabled: digitsEnabled,
              onTap: () => onDigit('4'),
            ),
            const SizedBox(width: gap),
            _PadDigitButton(
              digit: '5',
              enabled: digitsEnabled,
              onTap: () => onDigit('5'),
            ),
            const SizedBox(width: gap),
            _PadDigitButton(
              digit: '6',
              enabled: digitsEnabled,
              onTap: () => onDigit('6'),
            ),
          ],
        ),
        const SizedBox(height: gap),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _PadDigitButton(
              digit: '7',
              enabled: digitsEnabled,
              onTap: () => onDigit('7'),
            ),
            const SizedBox(width: gap),
            _PadDigitButton(
              digit: '8',
              enabled: digitsEnabled,
              onTap: () => onDigit('8'),
            ),
            const SizedBox(width: gap),
            _PadDigitButton(
              digit: '9',
              enabled: digitsEnabled,
              onTap: () => onDigit('9'),
            ),
          ],
        ),
        const SizedBox(height: gap),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (showBiometrics)
              _PadActionButton(
                icon: Icons.fingerprint_rounded,
                semanticLabel: isRussian ? 'Биометрия' : 'Biometrics',
                onTap: onBiometric,
              )
            else
              const SizedBox(width: 72, height: 60),
            const SizedBox(width: gap),
            _PadDigitButton(
              digit: '0',
              enabled: digitsEnabled,
              onTap: () => onDigit('0'),
            ),
            const SizedBox(width: gap),
            _PadActionButton(
              icon: Icons.backspace_outlined,
              semanticLabel: isRussian ? 'Удалить' : 'Backspace',
              onTap: digitsEnabled ? onBackspace : null,
            ),
          ],
        ),
      ],
    );
  }
}

class _PadDigitButton extends StatelessWidget {
  const _PadDigitButton({
    required this.digit,
    required this.onTap,
    this.enabled = true,
  });

  final String digit;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final style = StyleSpec.of(context);
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      enabled: enabled,
      label: digit,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.45,
        child: SizedBox(
          width: 72,
          height: 60,
          child: TactilePressable(
            enabled: enabled,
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
        ),
      ),
    );
  }
}

class _PadActionButton extends StatelessWidget {
  const _PadActionButton({
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel,
      child: SizedBox(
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
      ),
    );
  }
}
