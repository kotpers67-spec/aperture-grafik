import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../application/app_controller.dart';
import '../../../core/formatting/currency_formatter.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/motion/tactile_physics.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/models.dart';
import '../../../domain/schedule_service.dart';
import '../../../shared/widgets/craft_surface.dart';

/// Opens the non-mutating What-If shift simulator bottom sheet.
///
/// Users can select hypothetical shifts on a calendar grid, inspect Before/After
/// impact on Advance, Salary, and Month total via [FinanceService.simulatePayouts],
/// and optionally commit those shifts via [AppController.bulkSaveShifts].
Future<void> showWhatIfSimulatorSheet(
  BuildContext context,
  WidgetRef ref, {
  DateTime? initialMonth,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _WhatIfSimulatorSheet(initialMonth: initialMonth),
  );
}

class _WhatIfSimulatorSheet extends ConsumerStatefulWidget {
  const _WhatIfSimulatorSheet({this.initialMonth});

  final DateTime? initialMonth;

  @override
  ConsumerState<_WhatIfSimulatorSheet> createState() =>
      _WhatIfSimulatorSheetState();
}

class _WhatIfSimulatorSheetState extends ConsumerState<_WhatIfSimulatorSheet> {
  static const FinanceService _finance = FinanceService();
  static const ScheduleService _scheduleService = ScheduleService();
  static const List<ShiftKind> _selectableKinds = [
    ShiftKind.extra,
    ShiftKind.scheduled,
    ShiftKind.dayOff,
    ShiftKind.sickLeave,
    ShiftKind.vacation,
  ];

  late DateTime _month;
  final Set<DateTime> _selectedDays = <DateTime>{};
  ShiftKind _selectedKind = ShiftKind.extra;
  double _expectedHours = 12.0;
  bool _hoursInitialized = false;
  late final TextEditingController _revenueCtrl;
  bool _committing = false;

  @override
  void initState() {
    super.initState();
    final now = widget.initialMonth ?? DateTime.now();
    _month = DateTime(now.year, now.month, 1);
    _revenueCtrl = TextEditingController(text: '0');
  }

  @override
  void dispose() {
    _revenueCtrl.dispose();
    super.dispose();
  }

  DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  double _parseDouble(String raw) {
    final normalized = raw.trim().replaceAll(',', '.').replaceAll(' ', '');
    final parsed = double.tryParse(normalized);
    if (parsed == null || !parsed.isFinite || parsed < 0) return 0.0;
    return parsed;
  }

  int _parseMinor(String raw) => (_parseDouble(raw) * 100.0).round();

  void _initHoursFromSchedule(Schedule schedule) {
    if (_hoursInitialized) return;
    _hoursInitialized = true;
    final startMin = schedule.start.minutesSinceMidnight;
    var endMin = schedule.end.minutesSinceMidnight;
    if (endMin <= startMin) {
      endMin += 24 * 60;
    }
    final hours = ((endMin - startMin) / 60.0).clamp(1.0, 24.0);
    _expectedHours = (hours * 2).round() / 2.0;
  }

  void _toggleDay(DateTime day) {
    final normalized = _dayOnly(day);
    setState(() {
      if (_selectedDays.contains(normalized)) {
        _selectedDays.remove(normalized);
      } else {
        _selectedDays.add(normalized);
      }
    });
  }

  ({List<Shift> shifts, List<String> deletedIds}) _buildHypotheticalPlan({
    required AppState state,
    required Schedule schedule,
    required PaymentSettings payment,
    required String? workplaceId,
    required bool forCommit,
  }) {
    final now = DateTime.now();
    final revenueMinor =
        _selectedKind.isWorking && payment.trackRevenue
        ? _parseMinor(_revenueCtrl.text)
        : 0;

    final sortedDays = _selectedDays.toList()..sort();
    final result = <Shift>[];
    final deletedIds = <String>[];
    for (final d in sortedDays) {
      final dayExisting = state.shifts.where((s) {
        if (workplaceId != null && s.workplaceId != workplaceId) return false;
        return _sameDay(s.date, d);
      }).toList();

      if (!_selectedKind.isWorking && dayExisting.isNotEmpty) {
        for (var i = 0; i < dayExisting.length; i++) {
          final existing = dayExisting[i];
          final targetWpId = existing.workplaceId ?? workplaceId;
          final wpSchedule = _finance.scheduleForWorkplace(state, targetWpId);
          final wpPayment = _finance.paymentForWorkplace(state, targetWpId);
          final start = _scheduleService.startAt(wpSchedule, d);
          final end = start.add(
            Duration(minutes: (_expectedHours * 60).round()),
          );
          final perShiftEarnings = _finance.earnings(
            revenueMinor: 0,
            payment: wpPayment,
            kind: _selectedKind,
            workedHours: _expectedHours,
          );
          if (i == 0 || !forCommit) {
            result.add(
              Shift(
                id: existing.id,
                date: d,
                kind: _selectedKind,
                actualStart: start,
                actualEnd: end,
                colleagueIds: existing.colleagueIds,
                revenueMinor: 0,
                earningsMinor: i == 0 ? perShiftEarnings : 0,
                comment: existing.comment,
                workplaceId: targetWpId,
                createdAt: existing.createdAt,
                updatedAt: now,
              ),
            );
          } else {
            deletedIds.add(existing.id);
          }
        }
        continue;
      }

      if (_selectedKind.isWorking &&
          dayExisting.isNotEmpty &&
          dayExisting.every((s) => !s.kind.isWorking)) {
        for (var i = 0; i < dayExisting.length; i++) {
          final existing = dayExisting[i];
          final targetWpId = existing.workplaceId ?? workplaceId;
          final wpSchedule = _finance.scheduleForWorkplace(state, targetWpId);
          final wpPayment = _finance.paymentForWorkplace(state, targetWpId);
          final start = _scheduleService.startAt(wpSchedule, d);
          final end = start.add(
            Duration(minutes: (_expectedHours * 60).round()),
          );
          final wpRevMinor = wpPayment.trackRevenue
              ? _parseMinor(_revenueCtrl.text)
              : 0;
          final perShiftEarnings = _finance.earnings(
            revenueMinor: wpRevMinor,
            payment: wpPayment,
            kind: _selectedKind,
            workedHours: _expectedHours,
          );
          if (i == 0) {
            result.add(
              Shift(
                id: existing.id,
                date: d,
                kind: _selectedKind,
                actualStart: start,
                actualEnd: end,
                colleagueIds: existing.colleagueIds,
                revenueMinor: wpRevMinor,
                earningsMinor: i == 0 ? perShiftEarnings : 0,
                comment: existing.comment,
                workplaceId: targetWpId,
                createdAt: existing.createdAt,
                updatedAt: now,
              ),
            );
          } else if (forCommit) {
            deletedIds.add(existing.id);
          } else {
            // Neutralize duplicate non-working split records in preview.
            result.add(
              existing.copyWith(
                revenueMinor: 0,
                earningsMinor: 0,
                updatedAt: now,
              ),
            );
          }
        }
        continue;
      }

      final start = _scheduleService.startAt(schedule, d);
      final end = start.add(Duration(minutes: (_expectedHours * 60).round()));
      final perShiftEarnings = _finance.earnings(
        revenueMinor: revenueMinor,
        payment: payment,
        kind: _selectedKind,
        workedHours: _expectedHours,
      );
      result.add(
        Shift(
          id: forCommit ? '' : 'sim_${d.year}_${d.month}_${d.day}',
          date: d,
          kind: _selectedKind,
          actualStart: start,
          actualEnd: end,
          colleagueIds: const [],
          revenueMinor: revenueMinor,
          earningsMinor: perShiftEarnings,
          comment: '',
          workplaceId: workplaceId,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    return (shifts: result, deletedIds: deletedIds);
  }

  ({int advanceMinor, int salaryMinor}) _computeMonthSplit({
    required List<Shift> shifts,
    required List<Payout> payouts,
    required PaymentSettings payment,
    required DateTime month,
    required String? workplaceId,
    required int monthTotalMinor,
  }) {
    if (payment.payoutCycle != PayoutCycle.twiceMonthly) {
      return (advanceMinor: 0, salaryMinor: monthTotalMinor);
    }

    final monthShifts = shifts.where((s) {
      if (workplaceId != null && s.workplaceId != workplaceId) return false;
      return s.date.year == month.year && s.date.month == month.month;
    }).toList();

    final recordedAdvances = payouts
        .where((p) {
          if (p.kind != PayoutKind.advance) return false;
          if (workplaceId != null && p.workplaceId != workplaceId) return false;
          if (p.periodMonthIso != null && p.periodMonthIso!.length >= 7) {
            final parts = p.periodMonthIso!.split('-');
            final y = int.tryParse(parts[0]);
            final m = parts.length > 1 ? int.tryParse(parts[1]) : null;
            if (y != null && m != null) {
              return y == month.year && m == month.month;
            }
          }
          final accrual = _finance.advanceAccrualMonth(
            p.date,
            advanceDay: payment.advanceDay,
            salaryDay: payment.salaryDay,
          );
          return accrual.year == month.year && accrual.month == month.month;
        })
        .fold<int>(0, (sum, p) => sum + p.amountMinor);

    if (recordedAdvances > 0) {
      return (
        advanceMinor: recordedAdvances,
        salaryMinor: math.max(0, monthTotalMinor - recordedAdvances),
      );
    }

    final int advanceMinor;
    switch (payment.advanceMode) {
      case AdvanceCalculationMode.percent:
        final share = payment.advancePercent.clamp(0, 100) / 100.0;
        advanceMinor = (monthTotalMinor * share).round();
      case AdvanceCalculationMode.shiftsWorked:
      case AdvanceCalculationMode.hourly:
        advanceMinor = monthShifts
            .where((s) => s.date.day <= payment.advanceDay)
            .fold<int>(0, (sum, s) => sum + s.earningsMinor);
      case AdvanceCalculationMode.fixedAmount:
        advanceMinor = monthTotalMinor > 0 ? payment.fixedAdvanceMinor : 0;
    }

    return (
      advanceMinor: advanceMinor,
      salaryMinor: math.max(0, monthTotalMinor - advanceMinor),
    );
  }

  Future<void> _commitToCalendar({
    required AppState state,
    required Schedule schedule,
    required PaymentSettings payment,
    required String? workplaceId,
    required bool isRu,
    required Strings strings,
  }) async {
    if (_selectedDays.isEmpty || _committing) return;
    final count = _selectedDays.length;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.simulatorApplyShifts),
        content: Text(
          isRu
              ? 'Добавить выбранные смены ($count) в реальный график? Вы всегда сможете отредактировать их в календаре.'
              : 'Add selected shifts ($count) to your real schedule? You can always edit them later in the calendar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(strings.save),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _committing = true);
    try {
      final plan = _buildHypotheticalPlan(
        state: state,
        schedule: schedule,
        payment: payment,
        workplaceId: workplaceId,
        forCommit: true,
      );
      if (plan.shifts.isEmpty && plan.deletedIds.isEmpty) {
        return;
      }
      final controller = ref.read(appControllerProvider.notifier);
      var allDeleted = true;
      for (final delId in plan.deletedIds) {
        final deleted = await controller.deleteShift(delId);
        if (!deleted) allDeleted = false;
      }
      final saved = plan.shifts.isEmpty
          ? true
          : await controller.bulkSaveShifts(plan.shifts);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (!allDeleted || !saved) {
        messenger?.showSnackBar(
          SnackBar(content: Text(strings.saveFailedError)),
        );
        return;
      }
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            isRu
                ? 'Сохранено смен в график: ${plan.shifts.length}'
                : 'Added shifts to schedule: ${plan.shifts.length}',
          ),
        ),
      );
      setState(() => _selectedDays.clear());
    } finally {
      if (mounted) setState(() => _committing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(appControllerProvider);
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final topRadius = Radius.circular(spec.outerRadius);
    final sheetRadius = BorderRadius.vertical(top: topRadius);
    final borderW = spec.borderWidth > 0 ? spec.borderWidth : 1.0;

    return asyncState.when(
      loading: () => Container(
        height: 240,
        decoration: BoxDecoration(
          color: spec.surfaceOverlay,
          borderRadius: sheetRadius,
        ),
        child: const Center(child: CircularProgressIndicator()),
      ),
      error: (err, _) => Container(
        height: 240,
        padding: EdgeInsets.all(spec.cardPadding),
        decoration: BoxDecoration(
          color: spec.surfaceOverlay,
          borderRadius: sheetRadius,
        ),
        child: Center(child: Text(err.toString())),
      ),
      data: (state) {
        final isRu = state.settings.language == AppLanguage.russian;
        final strings = Strings(state.settings.language);
        final currency = state.settings.currency;
        final hidden = state.settings.privacyHidden;
        final activeWorkplaceId =
            state.settings.featureModules.multiWorkplaceEnabled
            ? state.settings.activeWorkplaceId
            : null;
        final activeSchedule = _finance.scheduleForWorkplace(
          state,
          activeWorkplaceId,
        );
        final activePayment = _finance.paymentForWorkplace(
          state,
          activeWorkplaceId,
        );
        _initHoursFromSchedule(activeSchedule);

        final now = DateTime.now();
        final hypotheticalShifts = _buildHypotheticalPlan(
          state: state,
          schedule: activeSchedule,
          payment: activePayment,
          workplaceId: activeWorkplaceId,
          forCommit: false,
        ).shifts;

        final liveSim = _finance.simulatePayouts(
          state: state,
          hypotheticalShifts: hypotheticalShifts,
          now: now,
          workplaceId: activeWorkplaceId,
        );
        final monthSim =
            (_month.year == now.year && _month.month == now.month)
            ? liveSim
            : _finance.simulatePayouts(
                state: state,
                hypotheticalShifts: hypotheticalShifts,
                now: DateTime(_month.year, _month.month, 1),
                workplaceId: activeWorkplaceId,
              );

        final overrideIds = hypotheticalShifts.map((s) => s.id).toSet();
        final mergedShifts = <Shift>[
          ...state.shifts.where((s) => !overrideIds.contains(s.id)),
          ...hypotheticalShifts,
        ];

        final baselineSplit = _computeMonthSplit(
          shifts: state.shifts,
          payouts: state.payouts,
          payment: activePayment,
          month: _month,
          workplaceId: activeWorkplaceId,
          monthTotalMinor: monthSim.baselineMonthEarningsMinor,
        );
        final simulatedSplit = _computeMonthSplit(
          shifts: mergedShifts,
          payouts: state.payouts,
          payment: activePayment,
          month: _month,
          workplaceId: activeWorkplaceId,
          monthTotalMinor: monthSim.simulatedMonthEarningsMinor,
        );

        final perShiftEarnings = _finance.earnings(
          revenueMinor: _selectedKind.isWorking && activePayment.trackRevenue
              ? _parseMinor(_revenueCtrl.text)
              : 0,
          payment: activePayment,
          kind: _selectedKind,
          workedHours: _expectedHours,
        );

        final rawMonthTitle = DateFormat(
          'LLLL yyyy',
          isRu ? 'ru_RU' : 'en_US',
        ).format(_month);
        final monthTitle = rawMonthTitle.isEmpty
            ? rawMonthTitle
            : '${rawMonthTitle[0].toUpperCase()}${rawMonthTitle.substring(1)}';

        final hasVisibleBorder = spec.borderWidth > 0 && spec.borderColor.a > 0;
        final safeBorderColor = hasVisibleBorder
            ? spec.borderColor
            : scheme.outlineVariant.withValues(alpha: 0.45);

        Widget sheet = Container(
          constraints: BoxConstraints(maxHeight: screenHeight * 0.92),
          decoration: BoxDecoration(
            color: spec.surfaceOverlay,
            borderRadius: sheetRadius,
            border: hasVisibleBorder
                ? Border(
                    top: BorderSide(color: spec.borderColor, width: borderW),
                    left: BorderSide(color: spec.borderColor, width: borderW),
                    right: BorderSide(color: spec.borderColor, width: borderW),
                  )
                : null,
            boxShadow: spec.floatingShadows,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 10),
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(spec.pillRadius),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    spec.cardPadding,
                    10,
                    spec.cardPadding - 8,
                    spec.elementGap * 0.75,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(
                            spec.innerRadius(10).clamp(4.0, 14.0),
                          ),
                        ),
                        child: Icon(
                          Icons.auto_graph_rounded,
                          color: scheme.primary,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              strings.simulatorTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(fontWeight: spec.headingWeight),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              strings.simulatorSubtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 48,
                        height: 48,
                        child: IconButton(
                          tooltip: strings.cancel,
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      spec.cardPadding,
                      0,
                      spec.cardPadding,
                      spec.cardPadding,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        CraftCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 48,
                                height: 48,
                                child: IconButton(
                                  tooltip: isRu
                                      ? 'Предыдущий месяц'
                                      : 'Previous month',
                                  icon: const Icon(Icons.chevron_left_rounded),
                                  onPressed: () => setState(() {
                                    _month = DateTime(
                                      _month.year,
                                      _month.month - 1,
                                      1,
                                    );
                                  }),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  monthTitle,
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        fontFeatures: spec.numericFeatures,
                                      ),
                                ),
                              ),
                              SizedBox(
                                width: 48,
                                height: 48,
                                child: IconButton(
                                  tooltip: isRu
                                      ? 'Следующий месяц'
                                      : 'Next month',
                                  icon: const Icon(Icons.chevron_right_rounded),
                                  onPressed: () => setState(() {
                                    _month = DateTime(
                                      _month.year,
                                      _month.month + 1,
                                      1,
                                    );
                                  }),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: spec.elementGap),
                        _buildCalendarCard(
                          context: context,
                          spec: spec,
                          scheme: scheme,
                          strings: strings,
                          isRu: isRu,
                          state: state,
                          schedule: activeSchedule,
                          workplaceId: activeWorkplaceId,
                        ),
                        SizedBox(height: spec.elementGap),
                        _buildParametersCard(
                          context: context,
                          spec: spec,
                          scheme: scheme,
                          strings: strings,
                          isRu: isRu,
                          currency: currency,
                          payment: activePayment,
                          perShiftEarnings: perShiftEarnings,
                          hidden: hidden,
                        ),
                        SizedBox(height: spec.elementGap),
                        _buildComparisonSection(
                          context: context,
                          spec: spec,
                          scheme: scheme,
                          strings: strings,
                          isRu: isRu,
                          currency: currency,
                          hidden: hidden,
                          payoutCycle: activePayment.payoutCycle,
                          baselineAdvance: baselineSplit.advanceMinor,
                          simulatedAdvance: simulatedSplit.advanceMinor,
                          baselineSalary: baselineSplit.salaryMinor,
                          simulatedSalary: simulatedSplit.salaryMinor,
                          baselineMonth: monthSim.baselineMonthEarningsMinor,
                          simulatedMonth: monthSim.simulatedMonthEarningsMinor,
                          deltaMonth: monthSim.deltaEarningsMinor,
                          liveSim: liveSim,
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: EdgeInsets.fromLTRB(
                    spec.cardPadding,
                    spec.elementGap * 0.75,
                    spec.cardPadding,
                    spec.cardPadding,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: safeBorderColor.withValues(alpha: 0.7),
                        width: borderW,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: CraftButton(
                          label: strings.simulatorClear,
                          icon: Icons.refresh_rounded,
                          secondary: true,
                          expand: true,
                          onPressed: _selectedDays.isEmpty || _committing
                              ? null
                              : () => setState(() => _selectedDays.clear()),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: CraftButton(
                          label: strings.simulatorApplyShifts,
                          icon: Icons.event_available_rounded,
                          expand: true,
                          onPressed: _selectedDays.isEmpty || _committing
                              ? null
                              : () => _commitToCalendar(
                                  state: state,
                                  schedule: activeSchedule,
                                  payment: activePayment,
                                  workplaceId: activeWorkplaceId,
                                  isRu: isRu,
                                  strings: strings,
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );

        if (spec.blurSigma > 0) {
          sheet = ClipRRect(
            borderRadius: sheetRadius,
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: spec.blurSigma,
                sigmaY: spec.blurSigma,
              ),
              child: sheet,
            ),
          );
        }

        return Padding(
          padding: EdgeInsets.only(bottom: viewInsets.bottom),
          child: sheet,
        );
      },
    );
  }

  Widget _buildCalendarCard({
    required BuildContext context,
    required StyleSpec spec,
    required ColorScheme scheme,
    required Strings strings,
    required bool isRu,
    required AppState state,
    required Schedule schedule,
    required String? workplaceId,
  }) {
    final weekdays = isRu
        ? const ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс']
        : const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final first = DateTime(_month.year, _month.month, 1);
    final leading = first.weekday - 1;
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final totalCells = ((leading + daysInMonth) / 7).ceil() * 7;
    final weeks = totalCells ~/ 7;
    final today = _dayOnly(DateTime.now());

    return CraftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.simulatorDesiredDays,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              CraftPill(
                label: '${_selectedDays.length}',
                color: _selectedDays.isNotEmpty
                    ? scheme.primaryContainer
                    : spec.surfaceElevated,
                foregroundColor: _selectedDays.isNotEmpty
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant,
              ),
            ],
          ),
          SizedBox(height: spec.elementGap * 0.75),
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Center(
                    child: Text(
                      weekdays[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: i >= 5
                            ? scheme.tertiary
                            : scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                        fontFeatures: spec.numericFeatures,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var week = 0; week < weeks; week++) ...[
            if (week > 0) const SizedBox(height: 5),
            Row(
              children: [
                for (var col = 0; col < 7; col++) ...[
                  if (col > 0) const SizedBox(width: 5),
                  Expanded(
                    child: _buildDayCell(
                      context: context,
                      spec: spec,
                      scheme: scheme,
                      cellIndex: week * 7 + col,
                      leading: leading,
                      daysInMonth: daysInMonth,
                      today: today,
                      state: state,
                      schedule: schedule,
                      workplaceId: workplaceId,
                    ),
                  ),
                ],
              ],
            ),
          ],
          SizedBox(height: spec.elementGap * 0.75),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _LegendItem(
                color: scheme.primary,
                label: isRu ? 'What-If смена' : 'What-If shift',
              ),
              _LegendItem(
                color: scheme.secondaryContainer,
                label: isRu ? 'Уже в графике' : 'Existing shift',
              ),
              _LegendItem(
                color: spec.surfaceElevated,
                borderColor: spec.borderWidth > 0 && spec.borderColor.a > 0
                    ? spec.borderColor
                    : scheme.outlineVariant.withValues(alpha: 0.55),
                label: isRu ? 'По шаблону' : 'Template day',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDayCell({
    required BuildContext context,
    required StyleSpec spec,
    required ColorScheme scheme,
    required int cellIndex,
    required int leading,
    required int daysInMonth,
    required DateTime today,
    required AppState state,
    required Schedule schedule,
    required String? workplaceId,
  }) {
    final dayNum = cellIndex - leading + 1;
    if (dayNum < 1 || dayNum > daysInMonth) {
      return const SizedBox(height: 44);
    }

    final date = DateTime(_month.year, _month.month, dayNum);
    final existingCount = state.shifts.where((s) {
      if (workplaceId != null && s.workplaceId != workplaceId) return false;
      return _sameDay(s.date, date);
    }).length;
    final planned = _scheduleService.isWorkDay(schedule, date);
    final isSelected = _selectedDays.contains(date);
    final isToday = _sameDay(date, today);
    final radius = BorderRadius.circular(spec.controlRadius);

    final hasVisibleBorder = spec.borderWidth > 0 && spec.borderColor.a > 0;
    final baseBorder = hasVisibleBorder
        ? spec.borderColor
        : scheme.outlineVariant;
    final Color bg;
    final Color fg;
    final Color borderColor;
    if (isSelected) {
      bg = scheme.primary;
      fg = scheme.onPrimary;
      borderColor = scheme.primary;
    } else if (existingCount > 0) {
      bg = scheme.secondaryContainer.withValues(alpha: 0.55);
      fg = scheme.onSecondaryContainer.withValues(alpha: 0.85);
      borderColor = scheme.secondary.withValues(alpha: 0.35);
    } else if (planned) {
      bg = spec.surfaceElevated;
      fg = scheme.onSurfaceVariant;
      borderColor = baseBorder;
    } else {
      bg = spec.surfaceCard;
      fg = scheme.onSurface;
      borderColor = baseBorder.withValues(alpha: 0.65);
    }

    return TactilePressable(
      onTap: () => _toggleDay(date),
      enableHaptics: true,
      borderRadius: radius,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: radius,
          border: Border.all(
            color: isToday && !isSelected ? scheme.primary : borderColor,
            width: isSelected || isToday ? 1.8 : 1.0,
          ),
          boxShadow: isSelected ? spec.controlShadows : const [],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$dayNum',
                maxLines: 1,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: isSelected || isToday
                      ? FontWeight.w800
                      : FontWeight.w600,
                  fontFeatures: spec.numericFeatures,
                ),
              ),
            ),
            const SizedBox(height: 2),
            if (isSelected)
              Icon(
                _selectedKind.isWorking
                    ? Icons.add_circle_outline_rounded
                    : Icons.event_busy_rounded,
                size: 11,
                color: fg,
              )
            else if (existingCount > 0 || planned)
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: existingCount > 0
                      ? scheme.secondary
                      : scheme.onSurfaceVariant.withValues(alpha: 0.55),
                ),
              )
            else
              const SizedBox(height: 5),
          ],
        ),
      ),
    );
  }

  Widget _buildParametersCard({
    required BuildContext context,
    required StyleSpec spec,
    required ColorScheme scheme,
    required Strings strings,
    required bool isRu,
    required Currency currency,
    required PaymentSettings payment,
    required int perShiftEarnings,
    required bool hidden,
  }) {
    return CraftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isRu ? 'Параметры смены' : 'Hypothetical shift setup',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              CraftMoneyText(
                formatMoneyMinor(
                  perShiftEarnings,
                  currency: currency,
                  isRussian: isRu,
                ),
                hidden: hidden,
                mask: '•••• ${currency.symbol}',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          SizedBox(height: spec.elementGap * 0.75),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final kind in _selectableKinds)
                ChoiceChip(
                  label: Text(strings.shiftKindName(kind)),
                  selected: _selectedKind == kind,
                  onSelected: (_) => setState(() => _selectedKind = kind),
                ),
            ],
          ),
          if (_selectedKind.isWorking) ...[
            SizedBox(height: spec.elementGap),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${strings.workedHours}: ${strings.hoursLabel(_expectedHours)}',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: spec.numericFeatures,
                    ),
                  ),
                ),
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    tooltip: '-0.5',
                    icon: const Icon(Icons.remove_circle_outline_rounded),
                    onPressed: _expectedHours > 1.0
                        ? () => setState(() {
                            _expectedHours = math.max(
                              1.0,
                              _expectedHours - 0.5,
                            );
                          })
                        : null,
                  ),
                ),
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    tooltip: '+0.5',
                    icon: const Icon(Icons.add_circle_outline_rounded),
                    onPressed: _expectedHours < 24.0
                        ? () => setState(() {
                            _expectedHours = math.min(
                              24.0,
                              _expectedHours + 0.5,
                            );
                          })
                        : null,
                  ),
                ),
              ],
            ),
            Slider(
              value: _expectedHours.clamp(1.0, 24.0),
              min: 1.0,
              max: 24.0,
              divisions: 46,
              label: strings.hoursLabel(_expectedHours),
              onChanged: (v) => setState(() {
                _expectedHours = (v * 2).round() / 2.0;
              }),
            ),
            if (payment.trackRevenue) ...[
              const SizedBox(height: 6),
              TextField(
                controller: _revenueCtrl,
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s]')),
                ],
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontFeatures: spec.numericFeatures,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  labelText: strings.simulatorExpectedRevenueFor(currency),
                  suffixText: currency.symbol,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(spec.controlRadius),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildComparisonSection({
    required BuildContext context,
    required StyleSpec spec,
    required ColorScheme scheme,
    required Strings strings,
    required bool isRu,
    required Currency currency,
    required bool hidden,
    required PayoutCycle payoutCycle,
    required int baselineAdvance,
    required int simulatedAdvance,
    required int baselineSalary,
    required int simulatedSalary,
    required int baselineMonth,
    required int simulatedMonth,
    required int deltaMonth,
    required SimulationResult liveSim,
  }) {
    final nextPayoutDateStr = DateFormat(
      'dd.MM.yyyy',
    ).format(liveSim.simulatedStatus.nextDate);
    final nextPayoutLabel =
        liveSim.simulatedStatus.nextKind == PayoutKind.advance
        ? strings.advance
        : strings.salary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${strings.simulatorBeforeLabel} / ${strings.simulatorAfterLabel}',
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            CraftPill(
              icon: Icons.event_outlined,
              label: '$nextPayoutLabel: $nextPayoutDateStr',
              color: spec.surfaceElevated,
              foregroundColor: scheme.onSurfaceVariant,
            ),
          ],
        ),
        SizedBox(height: spec.elementGap * 0.75),
        if (payoutCycle == PayoutCycle.twiceMonthly) ...[
          _ComparisonCard(
            title: strings.advance,
            icon: Icons.payments_outlined,
            baselineMinor: baselineAdvance,
            simulatedMinor: simulatedAdvance,
            deltaMinor: simulatedAdvance - baselineAdvance,
            currency: currency,
            isRu: isRu,
            hidden: hidden,
            strings: strings,
          ),
          SizedBox(height: spec.elementGap * 0.65),
        ] else ...[
          CraftCard(
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isRu
                        ? 'Для цикла «${strings.payoutCycleName(payoutCycle)}» аванс не выделяется — всё входит в расчёт выплаты.'
                        : 'Advance split is disabled for the "${strings.payoutCycleName(payoutCycle)}" cycle.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: spec.elementGap * 0.65),
        ],
        _ComparisonCard(
          title: strings.salary,
          icon: Icons.account_balance_wallet_outlined,
          baselineMinor: baselineSalary,
          simulatedMinor: simulatedSalary,
          deltaMinor: simulatedSalary - baselineSalary,
          currency: currency,
          isRu: isRu,
          hidden: hidden,
          strings: strings,
        ),
        SizedBox(height: spec.elementGap * 0.65),
        _ComparisonCard(
          title: isRu ? 'За месяц' : 'Month total',
          icon: Icons.summarize_outlined,
          baselineMinor: baselineMonth,
          simulatedMinor: simulatedMonth,
          deltaMinor: deltaMonth,
          currency: currency,
          isRu: isRu,
          hidden: hidden,
          strings: strings,
          elevated: true,
        ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.label,
    this.borderColor,
  });

  final Color color;
  final Color? borderColor;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
            border: borderColor != null
                ? Border.all(color: borderColor!, width: 1)
                : null,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _ComparisonCard extends StatelessWidget {
  const _ComparisonCard({
    required this.title,
    required this.icon,
    required this.baselineMinor,
    required this.simulatedMinor,
    required this.deltaMinor,
    required this.currency,
    required this.isRu,
    required this.hidden,
    required this.strings,
    this.elevated = false,
  });

  final String title;
  final IconData icon;
  final int baselineMinor;
  final int simulatedMinor;
  final int deltaMinor;
  final Currency currency;
  final bool isRu;
  final bool hidden;
  final Strings strings;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final mask = '•••• ${currency.symbol}';

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final String deltaText;
    final Color deltaBg;
    final Color deltaFg;
    if (hidden) {
      deltaText = mask;
      deltaBg = spec.surfaceElevated;
      deltaFg = scheme.onSurfaceVariant;
    } else if (deltaMinor > 0) {
      deltaText =
          '+${formatMoneyMinor(deltaMinor, currency: currency, isRussian: isRu)}';
      deltaBg = (isDark ? Colors.green.shade400 : Colors.green).withValues(
        alpha: isDark ? 0.20 : 0.14,
      );
      deltaFg = isDark ? Colors.green.shade300 : Colors.green.shade800;
    } else if (deltaMinor < 0) {
      deltaText =
          '-${formatMoneyMinor(deltaMinor.abs(), currency: currency, isRussian: isRu)}';
      deltaBg = scheme.errorContainer;
      deltaFg = scheme.onErrorContainer;
    } else {
      deltaText = formatMoneyMinor(0, currency: currency, isRussian: isRu);
      deltaBg = spec.surfaceElevated;
      deltaFg = scheme.onSurfaceVariant;
    }

    return CraftCard(
      elevated: elevated,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 8),
              CraftPill(
                label: deltaText,
                color: deltaBg,
                foregroundColor: deltaFg,
              ),
            ],
          ),
          SizedBox(height: spec.elementGap * 0.6),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.simulatorBeforeLabel,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: CraftMoneyText(
                        formatMoneyMinor(
                          baselineMinor,
                          currency: currency,
                          isRussian: isRu,
                        ),
                        hidden: hidden,
                        mask: mask,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      strings.simulatorAfterLabel,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: CraftMoneyText(
                        formatMoneyMinor(
                          simulatedMinor,
                          currency: currency,
                          isRussian: isRu,
                        ),
                        hidden: hidden,
                        mask: mask,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: deltaMinor != 0
                                  ? scheme.primary
                                  : scheme.onSurface,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
