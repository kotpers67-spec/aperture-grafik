import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../application/app_controller.dart';
import '../../../core/formatting/currency_formatter.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/models.dart';
import '../../../shared/widgets/craft_surface.dart';

class LiveShiftTimerCard extends ConsumerStatefulWidget {
  const LiveShiftTimerCard({
    super.key,
    required this.data,
    required this.payment,
    required this.onFinishTimer,
  });

  final AppState data;
  final PaymentSettings payment;
  final Future<void> Function(
    DateTime start,
    DateTime end,
    int breakMinutes,
    String? workplaceId,
  )
  onFinishTimer;

  @override
  ConsumerState<LiveShiftTimerCard> createState() => _LiveShiftTimerCardState();
}

class _LiveShiftTimerCardState extends ConsumerState<LiveShiftTimerCard> {
  Timer? _ticker;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant LiveShiftTimerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  void _syncTicker() {
    final timer = widget.data.settings.activeShiftTimer;
    if (timer != null) {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _now = DateTime.now());
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _formatDuration(int totalSeconds) {
    final safe = totalSeconds < 0 ? 0 : totalSeconds;
    final h = (safe ~/ 3600).toString().padLeft(2, '0');
    final m = ((safe % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (safe % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final timer = widget.data.settings.activeShiftTimer;
    final strings = Strings(widget.data.settings.language);
    final controller = ref.read(appControllerProvider.notifier);
    final style = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final currency = widget.data.settings.currency;
    final hidden = widget.data.settings.privacyHidden;

    if (timer == null) {
      return CraftCard(
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(style.innerRadius(8)),
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.play_arrow_rounded,
                color: scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.startShift,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: style.headingWeight,
                    ),
                  ),
                  Text(
                    strings.isRu
                        ? 'Считает часы, паузы и текущий заработок'
                        : 'Tracks hours, breaks and live earnings',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            CraftButton(
              label: strings.isRu ? 'Старт' : 'Start',
              icon: Icons.timer_outlined,
                onPressed: () => controller.startShiftTimer(
                  workplaceId:
                      widget.data.settings.featureModules.multiWorkplaceEnabled
                      ? widget.data.settings.activeWorkplaceId
                      : null,
                ),
            ),
          ],
        ),
      );
    }

    final workedSeconds = timer.workedSecondsAt(_now);
    final workedHours = workedSeconds / 3600.0;
    const finance = FinanceService();
    final timerPayment = timer.workplaceId != null
        ? finance.paymentForWorkplace(widget.data, timer.workplaceId)
        : widget.payment;
    final liveMinor = finance.earnings(
      revenueMinor: 0,
      payment: timerPayment,
      workedHours: workedHours,
    );
    final pauseSeconds = timer.accumulatedPauseSeconds +
        (timer.isPaused && timer.pausedAt != null
            ? _now.difference(timer.pausedAt!).inSeconds.clamp(0, 86400 * 7)
            : 0);

    return CraftCard(
      elevated: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                timer.isPaused
                    ? Icons.pause_circle_outline_rounded
                    : Icons.fiber_manual_record_rounded,
                size: 16,
                color: timer.isPaused ? scheme.secondary : scheme.error,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  timer.isPaused ? strings.timerPausedLabel : strings.timerRunningLabel,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: timer.isPaused ? scheme.secondary : scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              CraftMoneyText(
                formatMoneyMinor(
                  liveMinor,
                  currency: currency,
                  isRussian: strings.isRu,
                ),
                hidden: hidden,
                mask: '•••• ${currency.symbol}',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: scheme.primary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: strings.timerDiscardLabel,
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (dCtx) => AlertDialog(
                      title: Text(strings.timerDiscardLabel),
                      content: Text(
                        strings.isRu
                            ? 'Вы уверены, что хотите сбросить текущий таймер смены без сохранения?'
                            : 'Are you sure you want to discard the active shift timer without saving?',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dCtx, false),
                          child: Text(strings.cancel),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(dCtx, true),
                          child: Text(strings.isRu ? 'Сбросить' : 'Discard'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed == true && mounted) {
                    await controller.stopAndClearShiftTimer();
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  _formatDuration(workedSeconds),
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (pauseSeconds >= 60)
                Text(
                  strings.isRu
                      ? 'Пауза: ${pauseSeconds ~/ 60} мин'
                      : 'Break: ${pauseSeconds ~/ 60}m',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: CraftButton(
                  secondary: true,
                  expand: true,
                  icon: timer.isPaused
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded,
                  label: timer.isPaused
                      ? strings.resumeShift
                      : strings.pauseShift,
                  onPressed: controller.togglePauseShiftTimer,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: CraftButton(
                  expand: true,
                  icon: Icons.stop_circle_outlined,
                  label: strings.finishShift,
                  onPressed: () async {
                    final endNow = DateTime.now();
                    final breakMins = (pauseSeconds / 60).round().clamp(0, 720);
                    await widget.onFinishTimer(
                      timer.startedAt,
                      endNow,
                      breakMins,
                      timer.workplaceId,
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
