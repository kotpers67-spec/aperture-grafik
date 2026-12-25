import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:uuid/uuid.dart';

import '../core/platform/home_widget_bridge.dart';
import '../data/app_repository.dart';
import '../data/sqlite_app_repository.dart';
import '../domain/finance_service.dart';
import '../domain/models.dart';
import '../domain/shift_reminder_target.dart';

final appRepositoryProvider = Provider<AppRepository>(
  (ref) => SqliteAppRepository(),
);

final appSaveErrorProvider = NotifierProvider<AppSaveErrorNotifier, Object?>(
  AppSaveErrorNotifier.new,
);

class AppSaveErrorNotifier extends Notifier<Object?> {
  @override
  Object? build() => null;

  void report(Object? error) => state = error;
}

final appControllerProvider =
    StateNotifierProvider<AppController, AsyncValue<AppState>>(
      (ref) => AppController(
        ref.read(appRepositoryProvider),
        onSaveError: ref.read(appSaveErrorProvider.notifier).report,
      ),
    );

void _ignoreSaveError(Object? _) {}

class AppController extends StateNotifier<AsyncValue<AppState>> {
  AppController(this._repository, {this.onSaveError = _ignoreSaveError})
    : super(const AsyncValue.loading()) {
    initialize();
  }

  final AppRepository _repository;
  final void Function(Object?) onSaveError;
  final _uuid = const Uuid();
  final _finance = const FinanceService();
  Future<void> _saveTail = Future<void>.value();
  AppState? _lastPersistedState;

  Future<void> initialize() async {
    try {
      final loaded = await _repository.load();
      if (!mounted) return;
      _lastPersistedState = loaded;
      state = AsyncValue.data(loaded);
      unawaited(HomeWidgetBridge.updateFromState(loaded));
      if (loaded.settings.featureModules.expensesEnabled &&
          loaded.settings.featureModules.recurringExpensesEnabled &&
          loaded.recurringExpenses.isNotEmpty) {
        unawaited(applyMonthlyRecurringExpenses(DateTime.now()));
      }
    } catch (error, stackTrace) {
      if (!mounted) return;
      state = AsyncValue.error(error, stackTrace);
    }
  }

  AppState get _data => state.requireValue;

  Future<void> _save(AppState value) async {
    if (!mounted) return;
    onSaveError(null);
    state = AsyncValue.data(value);
    _saveTail = _saveTail.then((_) async {
      try {
        await _repository.save(value);
        _lastPersistedState = value;
        unawaited(HomeWidgetBridge.updateFromState(value));
      } catch (error) {
        // A newer optimistic save may already include this change. Roll back
        // and report an error only when this failed value is still current.
        // A newer save persists a complete state snapshot and will report its
        // own failure if it also cannot be written.
        final persisted = _lastPersistedState;
        if (mounted &&
            identical(state.asData?.value, value) &&
            persisted != null) {
          state = AsyncValue.data(persisted);
          onSaveError(error);
        }
      }
    });
    await _saveTail;
  }

  Future<void> completeOnboarding({
    required AppLanguage language,
    required Schedule schedule,
    required PaymentSettings payment,
    required List<String> colleagueNames,
  }) async {
    if (!state.hasValue) return;
    final now = DateTime.now();
    final colors = <int>[
      0xFF2F80ED,
      0xFF9B51E0,
      0xFFF2994A,
      0xFF27AE60,
      0xFFEB5757,
    ];
    final colleagues = colleagueNames
        .where((name) => name.trim().isNotEmpty)
        .toList()
        .asMap()
        .entries
        .map((entry) {
          return Colleague(
            id: _uuid.v4(),
            name: entry.value.trim(),
            colorValue: colors[entry.key % colors.length],
            createdAt: now,
            updatedAt: now,
          );
        })
        .toList();
    await _save(
      _data.copyWith(
        settings: _data.settings.copyWith(
          language: language,
          onboardingComplete: true,
        ),
        schedule: schedule,
        payment: payment,
        colleagues: colleagues,
      ),
    );
  }

  Future<void> updateSettings(AppSettings settings) async {
    if (!state.hasValue) return;
    final restoreAdaptiveEarnings =
        _data.settings.adaptiveSalaryEnabled && !settings.adaptiveSalaryEnabled;
    if (!restoreAdaptiveEarnings) {
      await _save(_data.copyWith(settings: settings));
      return;
    }

    final now = DateTime.now();
    final restoredShifts = _data.shifts.map((shift) {
      if (shift.manualEarningsMinor != null) return shift;
      final payment = _finance.paymentForWorkplace(_data, shift.workplaceId);
      return shift.copyWith(
        earningsMinor: _finance.earnings(
          revenueMinor: payment.trackRevenue ? shift.revenueMinor : 0,
          payment: payment,
          kind: shift.kind,
          customRevenuePercent: shift.customRevenuePercent,
          customDailyRateMinor: shift.customDailyRateMinor,
          customHourlyRateMinor: shift.customHourlyRateMinor,
          workedHours: shift.durationHours,
          tipsMinor: shift.tipsMinor,
          bonusMinor: shift.bonusMinor,
          penaltyMinor: shift.penaltyMinor,
          rateMultiplier: shift.rateMultiplier,
          isNightShift: shift.isNightShift,
          isHoliday: shift.isHoliday,
        ),
        updatedAt: now,
        clearAdaptiveEarningsOriginal: true,
      );
    }).toList();
    await _save(_data.copyWith(settings: settings, shifts: restoredShifts));
  }

  Future<void> updateFeatureModules(FeatureModules modules) async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(
        settings: _data.settings.copyWith(featureModules: modules),
      ),
    );
  }

  Future<void> togglePrivacyHidden() async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(
        settings: _data.settings.copyWith(
          privacyHidden: !_data.settings.privacyHidden,
        ),
      ),
    );
  }

  Future<void> setAppLockEnabled(bool enabled) async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(
        settings: _data.settings.copyWith(appLockEnabled: enabled),
      ),
    );
  }

  Future<void> setBiometricsEnabled(bool enabled) async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(
        settings: _data.settings.copyWith(biometricsEnabled: enabled),
      ),
    );
  }

  Future<void> setActiveWorkplace(String? workplaceId) async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(
        settings: workplaceId == null
            ? _data.settings.copyWith(clearActiveWorkplaceId: true)
            : _data.settings.copyWith(activeWorkplaceId: workplaceId),
      ),
    );
  }

  Future<void> saveWorkplace({
    String? id,
    required String name,
    required int colorValue,
    required Schedule schedule,
    required PaymentSettings payment,
    bool archived = false,
  }) async {
    if (!state.hasValue || name.trim().isEmpty) return;
    final existing = id == null
        ? null
        : _data.workplaces.where((w) => w.id == id).firstOrNull;
    if (id != null && existing == null) return;
    final workplace = Workplace(
      id: id ?? _uuid.v4(),
      name: name.trim(),
      colorValue: colorValue,
      schedule: schedule,
      payment: payment,
      archived: archived,
    );
    final others = _data.workplaces.where((w) => w.id != workplace.id).toList();
    await _save(_data.copyWith(workplaces: [...others, workplace]));
  }

  Future<void> deleteWorkplace(String id) async {
    if (!state.hasValue) return;
    final nextSettings = _data.settings.activeWorkplaceId == id
        ? _data.settings.copyWith(clearActiveWorkplaceId: true)
        : _data.settings;
    await _save(
      _data.copyWith(
        settings: nextSettings,
        workplaces: _data.workplaces.where((w) => w.id != id).toList(),
      ),
    );
  }

  Future<void> saveGoal({
    String? id,
    required String title,
    required int targetMinor,
    required DateTime deadline,
    String? workplaceId,
  }) async {
    if (!state.hasValue || title.trim().isEmpty) return;
    final existing = id == null
        ? null
        : _data.goals.where((g) => g.id == id).firstOrNull;
    if (id != null && existing == null) return;
    final now = DateTime.now();
    final goal = FinancialGoal(
      id: id ?? _uuid.v4(),
      title: title.trim(),
      targetMinor: targetMinor < 0 ? 0 : targetMinor,
      deadline: DateTime(deadline.year, deadline.month, deadline.day),
      workplaceId: workplaceId,
      createdAt: existing?.createdAt ?? now,
    );
    final others = _data.goals.where((g) => g.id != goal.id).toList();
    await _save(_data.copyWith(goals: [...others, goal]));
  }

  Future<void> deleteGoal(String id) async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(goals: _data.goals.where((g) => g.id != id).toList()),
    );
  }

  Future<void> updateSchedule(Schedule schedule) async {
    if (!state.hasValue) return;
    await _save(_data.copyWith(schedule: schedule));
  }

  Future<void> updatePayment(PaymentSettings payment) async {
    if (!state.hasValue) return;
    await _save(_data.copyWith(payment: payment));
  }

  Future<void> addColleague(String name) async {
    if (!state.hasValue || name.trim().isEmpty) return;
    final now = DateTime.now();
    const colors = <int>[
      0xFF2F80ED,
      0xFF9B51E0,
      0xFFF2994A,
      0xFF27AE60,
      0xFFEB5757,
    ];
    final colleague = Colleague(
      id: _uuid.v4(),
      name: name.trim(),
      colorValue: colors[_data.colleagues.length % colors.length],
      createdAt: now,
      updatedAt: now,
    );
    await _save(_data.copyWith(colleagues: [..._data.colleagues, colleague]));
  }

  Future<void> deleteColleague(String id) async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(
        colleagues: _data.colleagues.where((item) => item.id != id).toList(),
        shifts: _data.shifts
            .map(
              (shift) => shift.copyWith(
                colleagueIds: shift.colleagueIds
                    .where((colleagueId) => colleagueId != id)
                    .toList(),
              ),
            )
            .toList(),
      ),
    );
  }

  /// Records a skipped scheduled shift only when the exact notification target
  /// is still pending. Never edits a recorded shift or creates earnings/expenses.
  Future<bool> markReminderDayOff(
    ShiftReminderTarget target, {
    DateTime? now,
  }) async {
    final current = now ?? DateTime.now();
    if (!state.hasValue || !target.canResolve(_data, current)) return false;
    final shift = Shift(
      id: _uuid.v4(),
      date: target.date,
      kind: ShiftKind.dayOff,
      actualStart: target.date,
      actualEnd: target.date,
      colleagueIds: const [],
      revenueMinor: 0,
      earningsMinor: 0,
      comment: '',
      workplaceId: target.workplaceId,
      createdAt: current,
      updatedAt: current,
    );
    await _save(
      _data.copyWith(
        shifts: [..._data.shifts, shift]
          ..sort((a, b) => b.date.compareTo(a.date)),
      ),
    );
    return state.asData?.value.shifts.any((s) => s.id == shift.id) ?? false;
  }

  Future<void> saveShift({
    String? id,
    required DateTime date,
    required ShiftKind kind,
    required DateTime start,
    required DateTime end,
    required List<String> colleagueIds,
    required int revenueMinor,
    required String comment,
    double? customRevenuePercent,
    int? customDailyRateMinor,
    int? customHourlyRateMinor,
    int? manualEarningsMinor,
    String? workplaceId,
    int breakMinutes = 0,
    int tipsMinor = 0,
    int bonusMinor = 0,
    int penaltyMinor = 0,
    double? rateMultiplier,
    bool isNightShift = false,
    bool isHoliday = false,
    ShiftReminderTarget? reminderTarget,
  }) async {
    if (!state.hasValue) return;
    if (reminderTarget != null &&
        (id != null ||
            date != reminderTarget.date ||
            !reminderTarget.canResolve(_data, DateTime.now())))
      return;
    final existing = id == null
        ? null
        : _data.shifts.where((item) => item.id == id).firstOrNull;
    if (id != null && existing == null) return;
    final now = DateTime.now();
    final effectiveWorkplaceId = reminderTarget != null
        ? reminderTarget.workplaceId
        : (workplaceId ??
              existing?.workplaceId ??
              _data.settings.activeWorkplaceId);
    final payment = _finance.paymentForWorkplace(_data, effectiveWorkplaceId);
    final shiftEnd = end.isBefore(start)
        ? end.add(const Duration(days: 1))
        : end;
    final cleanBreak = breakMinutes.clamp(0, 720);
    final durationMinutes = shiftEnd.difference(start).inMinutes - cleanBreak;
    final workedHours = durationMinutes < 0 ? 0.0 : durationMinutes / 60.0;
    final cleanRevenueMinor = payment.trackRevenue ? revenueMinor : 0;
    final shift = Shift(
      id: id ?? _uuid.v4(),
      date: DateTime(date.year, date.month, date.day),
      kind: kind,
      actualStart: start,
      actualEnd: shiftEnd,
      colleagueIds: colleagueIds,
      revenueMinor: cleanRevenueMinor,
      earningsMinor: _finance.earnings(
        revenueMinor: cleanRevenueMinor,
        payment: payment,
        kind: kind,
        customRevenuePercent: customRevenuePercent,
        customDailyRateMinor: customDailyRateMinor,
        customHourlyRateMinor: customHourlyRateMinor,
        manualEarningsMinor: manualEarningsMinor,
        workedHours: workedHours,
        tipsMinor: tipsMinor,
        bonusMinor: bonusMinor,
        penaltyMinor: penaltyMinor,
        rateMultiplier: rateMultiplier,
        isNightShift: isNightShift,
        isHoliday: isHoliday,
      ),
      comment: comment.trim(),
      customRevenuePercent: customRevenuePercent,
      customDailyRateMinor: customDailyRateMinor,
      customHourlyRateMinor: customHourlyRateMinor,
      manualEarningsMinor: manualEarningsMinor,
      workplaceId: effectiveWorkplaceId,
      breakMinutes: cleanBreak,
      tipsMinor: tipsMinor < 0 ? 0 : tipsMinor,
      bonusMinor: bonusMinor < 0 ? 0 : bonusMinor,
      penaltyMinor: penaltyMinor < 0 ? 0 : penaltyMinor,
      rateMultiplier: rateMultiplier,
      isNightShift: isNightShift,
      isHoliday: isHoliday,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    final others = _data.shifts.where((item) => item.id != shift.id).toList();
    final updatedExpenses = id == null
        ? _appendPerShiftRecurringExpenses(shift, _data.expenses, now)
        : _data.expenses;
    await _save(
      _data.copyWith(
        shifts: [...others, shift]..sort((a, b) => b.date.compareTo(a.date)),
        expenses: updatedExpenses,
      ),
    );
  }

  Future<void> bulkSaveShifts(List<Shift> shifts) async {
    if (!state.hasValue || shifts.isEmpty) return;
    final now = DateTime.now();
    final incomingById = <String, Shift>{};
    for (final shift in shifts) {
      final id = shift.id.isEmpty ? _uuid.v4() : shift.id;
      incomingById[id] = shift.id == id
          ? shift
          : Shift(
              id: id,
              date: shift.date,
              kind: shift.kind,
              actualStart: shift.actualStart,
              actualEnd: shift.actualEnd,
              colleagueIds: shift.colleagueIds,
              revenueMinor: shift.revenueMinor,
              earningsMinor: shift.earningsMinor,
              comment: shift.comment,
              createdAt: shift.createdAt,
              updatedAt: shift.updatedAt,
              customRevenuePercent: shift.customRevenuePercent,
              customDailyRateMinor: shift.customDailyRateMinor,
              customHourlyRateMinor: shift.customHourlyRateMinor,
              manualEarningsMinor: shift.manualEarningsMinor,
              adaptiveEarningsOriginalMinor:
                  shift.adaptiveEarningsOriginalMinor,
              workplaceId: shift.workplaceId,
              breakMinutes: shift.breakMinutes,
              tipsMinor: shift.tipsMinor,
              bonusMinor: shift.bonusMinor,
              penaltyMinor: shift.penaltyMinor,
              rateMultiplier: shift.rateMultiplier,
              isNightShift: shift.isNightShift,
              isHoliday: shift.isHoliday,
            );
    }
    final kept = _data.shifts
        .where((item) => !incomingById.containsKey(item.id))
        .toList();
    var nextExpenses = _data.expenses;
    for (final shift in incomingById.values) {
      final existedBefore = _data.shifts.any((s) => s.id == shift.id);
      if (!existedBefore) {
        nextExpenses = _appendPerShiftRecurringExpenses(
          shift,
          nextExpenses,
          now,
        );
      }
    }
    await _save(
      _data.copyWith(
        shifts: [...kept, ...incomingById.values]
          ..sort((a, b) => b.date.compareTo(a.date)),
        expenses: nextExpenses,
      ),
    );
  }

  Future<void> deleteShift(String id) async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(
        shifts: _data.shifts.where((item) => item.id != id).toList(),
      ),
    );
  }

  Future<void> savePayout({
    String? id,
    required DateTime date,
    required PayoutKind kind,
    required int amountMinor,
    required String comment,
    String? workplaceId,
    String? periodMonthIso,
    bool? isNet,
    String? attachmentNote,
  }) async {
    if (!state.hasValue) return;
    final existing = id == null
        ? null
        : _data.payouts.where((item) => item.id == id).firstOrNull;
    if (id != null && existing == null) return;
    final now = DateTime.now();
    final payout = Payout(
      id: id ?? _uuid.v4(),
      date: DateTime(date.year, date.month, date.day),
      kind: kind,
      amountMinor: amountMinor,
      comment: comment.trim(),
      workplaceId:
          workplaceId ??
          existing?.workplaceId ??
          _data.settings.activeWorkplaceId,
      periodMonthIso: periodMonthIso ?? existing?.periodMonthIso,
      isNet: isNet ?? existing?.isNet,
      attachmentNote: attachmentNote ?? existing?.attachmentNote,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    final others = _data.payouts.where((item) => item.id != payout.id).toList();
    await _save(
      _data.copyWith(
        payouts: [...others, payout]..sort((a, b) => b.date.compareTo(a.date)),
      ),
    );
  }

  DateTime? _parsePeriodMonthIso(String? iso) {
    if (iso == null || iso.length < 7) return null;
    final parts = iso.split('-');
    if (parts.length < 2) return null;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    if (year == null || month == null || month < 1 || month > 12) return null;
    return DateTime(year, month, 1);
  }

  /// Reconciles regular shifts in the accrual month of [payout] to the
  /// earnings implied by the actual payout. Repeating the operation is safe:
  /// the target earnings and period membership do not depend on the current
  /// calculated shift amounts.
  /// Returns the new base rate (minor units) written into the shifts.
  Future<int> recalculateShiftsForPayout({
    required Payout payout,
    required int actualAmountMinor,
  }) async {
    if (!state.hasValue) return 0;
    final payment = _finance.paymentForWorkplace(_data, payout.workplaceId);
    final isLateMonthAdvance = payment.advanceDay > payment.salaryDay;
    final explicitPeriodMonth = _parsePeriodMonthIso(payout.periodMonthIso);
    final periodMonth =
        explicitPeriodMonth ??
        (payout.kind == PayoutKind.advance
            ? _finance.advanceAccrualMonth(
                payout.date,
                advanceDay: payment.advanceDay,
                salaryDay: payment.salaryDay,
              )
            : DateTime(
                payout.date.year,
                payout.date.month - (isLateMonthAdvance ? 1 : 0),
                1,
              ));
    final periodStart = DateTime(periodMonth.year, periodMonth.month, 1);
    final periodEnd = DateTime(periodMonth.year, periodMonth.month + 1, 0);

    final periodShifts = _data.shifts.where((s) {
      if (s.workplaceId != payout.workplaceId) return false;
      final shiftDate = DateTime(s.date.year, s.date.month, s.date.day);
      return !shiftDate.isBefore(periodStart) && !shiftDate.isAfter(periodEnd);
    }).toList();
    final excluded = periodShifts
        .where(
          (s) =>
              !s.kind.isWorking ||
              s.manualEarningsMinor != null ||
              s.customDailyRateMinor != null ||
              s.customHourlyRateMinor != null,
        )
        .toList();
    final included = periodShifts
        .where(
          (s) =>
              s.kind.isWorking &&
              s.manualEarningsMinor == null &&
              s.customDailyRateMinor == null &&
              s.customHourlyRateMinor == null,
        )
        .toList();

    if (included.isEmpty) return 0;

    final trackRevenue = payment.trackRevenue;
    int shiftRevenueShare(Shift s) => trackRevenue
        ? (s.revenueMinor *
                  (s.customRevenuePercent ??
                      _finance.effectiveRevenuePercent(
                        s.revenueMinor,
                        payment,
                      )) /
                  100)
              .round()
        : 0;
    final totalRevenue = included.fold<int>(
      0,
      (sum, s) => sum + shiftRevenueShare(s),
    );
    final excludedTotal = excluded.fold<int>(
      0,
      (sum, s) => sum + s.earningsMinor,
    );

    // Implied total period earnings based on payout type
    final int impliedTotalMinor;
    if (payout.kind == PayoutKind.advance) {
      if (payment.advanceMode == AdvanceCalculationMode.percent) {
        final share = payment.advancePercent / 100;
        impliedTotalMinor = share <= 0
            ? 0
            : (actualAmountMinor / share).round();
      } else {
        impliedTotalMinor = actualAmountMinor;
      }
    } else {
      // Salary = total − advances → total = salary + advances for periodMonth
      final advancesInPeriod = _data.payouts
          .where((p) {
            if (p.kind != PayoutKind.advance || p.id == payout.id) return false;
            if (p.workplaceId != payout.workplaceId) return false;
            final accrual =
                _parsePeriodMonthIso(p.periodMonthIso) ??
                _finance.advanceAccrualMonth(
                  p.date,
                  advanceDay: payment.advanceDay,
                  salaryDay: payment.salaryDay,
                );
            return accrual.year == periodMonth.year &&
                accrual.month == periodMonth.month;
          })
          .fold<int>(0, (sum, p) => sum + p.amountMinor);
      impliedTotalMinor = actualAmountMinor + advancesInPeriod;
    }

    final now = DateTime.now();

    if (payment.salaryMode == SalaryCalculationMode.customFormula) {
      final targetIncludedTotal = impliedTotalMinor - excludedTotal;
      if (targetIncludedTotal <= 0) return 0;
      final totalWeight = included.fold<int>(
        0,
        (sum, s) => sum + (s.adaptiveEarningsOriginalMinor ?? s.earningsMinor),
      );
      final updatedIncluded = included.map((s) {
        final weight = s.adaptiveEarningsOriginalMinor ?? s.earningsMinor;
        final scaledEarnings = totalWeight > 0
            ? (targetIncludedTotal * (weight / totalWeight)).round()
            : (targetIncludedTotal / included.length).round();
        return s.copyWith(
          earningsMinor: scaledEarnings < 0 ? 0 : scaledEarnings,
          updatedAt: now,
          adaptiveEarningsOriginalMinor:
              s.adaptiveEarningsOriginalMinor ?? s.earningsMinor,
        );
      }).toList();
      final updatedById = {
        for (final shift in updatedIncluded) shift.id: shift,
      };
      final updatedShifts = _data.shifts
          .map((shift) => updatedById[shift.id] ?? shift)
          .toList();
      await _save(
        _data.copyWith(
          shifts: updatedShifts..sort((a, b) => b.date.compareTo(a.date)),
        ),
      );
      return (targetIncludedTotal / included.length).round();
    }

    int shiftExtrasMinor(Shift s) =>
        (s.tipsMinor < 0 ? 0 : s.tipsMinor) +
        (s.bonusMinor < 0 ? 0 : s.bonusMinor) -
        (s.penaltyMinor < 0 ? 0 : s.penaltyMinor);

    double shiftMultiplier(Shift s) {
      final mult = s.rateMultiplier != null && s.rateMultiplier! > 0
          ? s.rateMultiplier!
          : (s.isHoliday ? payment.holidayMultiplier : 1.0);
      final nightFactor = s.isNightShift && payment.nightBonusPercent > 0
          ? (1.0 + payment.nightBonusPercent / 100.0)
          : 1.0;
      return mult * nightFactor;
    }

    final totalExtras = included.fold<int>(
      0,
      (sum, s) => sum + shiftExtrasMinor(s),
    );
    final adjustedTotal =
        impliedTotalMinor - excludedTotal - totalRevenue - totalExtras;
    if (adjustedTotal <= 0) return 0;

    final totalMultiplierWeight = included.fold<double>(
      0.0,
      (sum, s) => sum + shiftMultiplier(s),
    );
    final reconciledPeriodRate = totalMultiplierWeight > 0
        ? (adjustedTotal / totalMultiplierWeight).round()
        : (adjustedTotal / included.length).round();

    final updatedIncluded = included.map((s) {
      final rev = shiftRevenueShare(s);
      final baseForShift = (reconciledPeriodRate * shiftMultiplier(s)).round();
      final nextEarnings = baseForShift + rev + shiftExtrasMinor(s);
      // The entered payout is the source of truth for the reconciled rate;
      // do not cap it at the ordinary configured daily rate.
      return s.copyWith(
        earningsMinor: nextEarnings < 0 ? 0 : nextEarnings,
        updatedAt: now,
        adaptiveEarningsOriginalMinor:
            s.adaptiveEarningsOriginalMinor ?? s.earningsMinor,
      );
    }).toList();
    final updatedById = {for (final shift in updatedIncluded) shift.id: shift};
    final updatedShifts = _data.shifts
        .map((shift) => updatedById[shift.id] ?? shift)
        .toList();
    await _save(
      _data.copyWith(
        shifts: updatedShifts..sort((a, b) => b.date.compareTo(a.date)),
      ),
    );
    return reconciledPeriodRate;
  }

  Future<void> deletePayout(String id) async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(
        payouts: _data.payouts.where((item) => item.id != id).toList(),
      ),
    );
  }

  Future<void> importBackup(String source) async {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Backup must contain an object.');
    }
    final parsed = AppState.fromJson(decoded);
    final importOp = _saveTail.then((_) async {
      await _repository.replace(parsed);
      _lastPersistedState = parsed;
      if (!mounted) return;
      onSaveError(null);
      state = AsyncValue.data(parsed);
      unawaited(HomeWidgetBridge.updateFromState(parsed));
    });
    _saveTail = importOp.catchError((Object _) {});
    await importOp;
  }

  Future<void> setCurrency(Currency currency) async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(settings: _data.settings.copyWith(currency: currency)),
    );
  }

  Future<void> setWidgetPrivacyMode(WidgetPrivacyMode mode) async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(
        settings: _data.settings.copyWith(widgetPrivacyMode: mode),
      ),
    );
  }

  Future<void> setLauncherIcon(LauncherIconStyle icon) async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(settings: _data.settings.copyWith(launcherIcon: icon)),
    );
  }

  Future<void> setWidgetStyleSync(
    WidgetStyleSync styleSync, {
    bool? darkFollowApp,
  }) async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(
        settings: _data.settings.copyWith(
          widgetStyleSync: styleSync,
          widgetDarkModeFollowApp: darkFollowApp,
        ),
      ),
    );
  }

  Future<void> startShiftTimer({String? workplaceId}) async {
    if (!state.hasValue) return;
    final now = DateTime.now();
    final timer = ActiveShiftTimer(
      id: _uuid.v4(),
      startedAt: now,
      workplaceId: workplaceId ?? _data.settings.activeWorkplaceId,
    );
    await _save(
      _data.copyWith(
        settings: _data.settings.copyWith(activeShiftTimer: timer),
      ),
    );
  }

  Future<void> togglePauseShiftTimer() async {
    if (!state.hasValue) return;
    final timer = _data.settings.activeShiftTimer;
    if (timer == null) return;
    final now = DateTime.now();
    final ActiveShiftTimer updated;
    if (timer.isPaused) {
      final extraPause = timer.pausedAt != null && now.isAfter(timer.pausedAt!)
          ? now.difference(timer.pausedAt!).inSeconds
          : 0;
      updated = timer.copyWith(
        isPaused: false,
        clearPausedAt: true,
        accumulatedPauseSeconds: timer.accumulatedPauseSeconds + extraPause,
      );
    } else {
      updated = timer.copyWith(isPaused: true, pausedAt: now);
    }
    await _save(
      _data.copyWith(
        settings: _data.settings.copyWith(activeShiftTimer: updated),
      ),
    );
  }

  Future<void> stopAndClearShiftTimer() async {
    if (!state.hasValue) return;
    if (_data.settings.activeShiftTimer == null) return;
    await _save(
      _data.copyWith(
        settings: _data.settings.copyWith(clearActiveShiftTimer: true),
      ),
    );
  }

  Future<void> saveRecurringExpense({
    String? id,
    required String title,
    required ExpenseCategory category,
    required int amountMinor,
    required RecurringExpenseFrequency frequency,
    int dayOfMonth = 1,
    String? workplaceId,
    bool enabled = true,
  }) async {
    if (!state.hasValue || title.trim().isEmpty) return;
    final existing = id == null
        ? null
        : _data.recurringExpenses.where((r) => r.id == id).firstOrNull;
    if (id != null && existing == null) return;
    final rule = RecurringExpenseRule(
      id: id ?? _uuid.v4(),
      title: title.trim(),
      category: category,
      amountMinor: amountMinor < 0 ? 0 : amountMinor,
      frequency: frequency,
      dayOfMonth: dayOfMonth.clamp(1, 31),
      workplaceId: workplaceId,
      enabled: enabled,
    );
    final others = _data.recurringExpenses
        .where((r) => r.id != rule.id)
        .toList();
    await _save(_data.copyWith(recurringExpenses: [...others, rule]));
  }

  Future<void> deleteRecurringExpense(String id) async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(
        recurringExpenses: _data.recurringExpenses
            .where((r) => r.id != id)
            .toList(),
      ),
    );
  }

  String _perShiftExpenseId(String ruleId, DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return 'rec_${ruleId}_$y-$m-$d';
  }

  String _monthlyExpenseId(String ruleId, DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    return 'rec_${ruleId}_$y-$m';
  }

  List<Expense> _appendPerShiftRecurringExpenses(
    Shift shift,
    List<Expense> existingExpenses,
    DateTime now,
  ) {
    if (!shift.kind.isWorking ||
        !_data.settings.featureModules.expensesEnabled ||
        !_data.settings.featureModules.recurringExpensesEnabled ||
        _data.recurringExpenses.isEmpty) {
      return existingExpenses;
    }
    final shiftDate = DateTime(
      shift.date.year,
      shift.date.month,
      shift.date.day,
    );
    final added = <Expense>[];
    for (final rule in _data.recurringExpenses) {
      if (!rule.enabled ||
          rule.frequency != RecurringExpenseFrequency.perShift ||
          rule.amountMinor <= 0) {
        continue;
      }
      if (rule.workplaceId != null && rule.workplaceId != shift.workplaceId) {
        continue;
      }
      final expenseId = _perShiftExpenseId(rule.id, shiftDate);
      final exists =
          existingExpenses.any((e) => e.id == expenseId) ||
          added.any((e) => e.id == expenseId);
      if (exists) continue;
      added.add(
        Expense(
          id: expenseId,
          date: shiftDate,
          category: rule.category,
          amountMinor: rule.amountMinor,
          comment: rule.title.trim(),
          workplaceId: shift.workplaceId ?? rule.workplaceId,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    if (added.isEmpty) return existingExpenses;
    return [...existingExpenses, ...added]
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  Future<void> applyRecurringExpensesForShift(Shift shift) async {
    if (!state.hasValue) return;
    final now = DateTime.now();
    final updated = _appendPerShiftRecurringExpenses(
      shift,
      _data.expenses,
      now,
    );
    if (updated.length == _data.expenses.length) return;
    await _save(_data.copyWith(expenses: updated));
  }

  Future<void> applyMonthlyRecurringExpenses(DateTime now) async {
    if (!state.hasValue) return;
    if (!_data.settings.featureModules.expensesEnabled ||
        !_data.settings.featureModules.recurringExpensesEnabled ||
        _data.recurringExpenses.isEmpty) {
      return;
    }
    final today = DateTime(now.year, now.month, now.day);
    final lastDayOfMonth = DateTime(now.year, now.month + 1, 0).day;
    final added = <Expense>[];
    for (final rule in _data.recurringExpenses) {
      if (!rule.enabled ||
          rule.frequency != RecurringExpenseFrequency.monthly ||
          rule.amountMinor <= 0) {
        continue;
      }
      final targetDay = rule.dayOfMonth.clamp(1, lastDayOfMonth);
      final targetDate = DateTime(now.year, now.month, targetDay);
      if (targetDate.isAfter(today)) continue;
      final expenseId = _monthlyExpenseId(rule.id, targetDate);
      final exists =
          _data.expenses.any((e) => e.id == expenseId) ||
          added.any((e) => e.id == expenseId);
      if (exists) continue;
      added.add(
        Expense(
          id: expenseId,
          date: targetDate,
          category: rule.category,
          amountMinor: rule.amountMinor,
          comment: rule.title.trim(),
          workplaceId: rule.workplaceId ?? _data.settings.activeWorkplaceId,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    if (added.isEmpty) return;
    final updated = [..._data.expenses, ...added]
      ..sort((a, b) => b.date.compareTo(a.date));
    await _save(_data.copyWith(expenses: updated));
  }

  Future<void> saveExpense({
    String? id,
    required DateTime date,
    required ExpenseCategory category,
    required int amountMinor,
    required String comment,
    String? workplaceId,
    bool preserveNullWorkplace = false,
  }) async {
    if (!state.hasValue) return;
    final now = DateTime.now();
    final existing = id == null
        ? null
        : _data.expenses.where((e) => e.id == id).firstOrNull;
    if (id != null && existing == null) return;
    final effectiveWorkplaceId = preserveNullWorkplace
        ? workplaceId
        : (workplaceId ??
              existing?.workplaceId ??
              _data.settings.activeWorkplaceId);
    final item = Expense(
      id: id ?? _uuid.v4(),
      date: DateTime(date.year, date.month, date.day),
      category: category,
      amountMinor: amountMinor < 0 ? 0 : amountMinor,
      comment: comment.trim(),
      workplaceId: effectiveWorkplaceId,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    final updated = [..._data.expenses.where((e) => e.id != item.id), item]
      ..sort((a, b) => b.date.compareTo(a.date));
    await _save(_data.copyWith(expenses: updated));
  }

  Future<void> deleteExpense(String id) async {
    if (!state.hasValue) return;
    await _save(
      _data.copyWith(
        expenses: _data.expenses.where((e) => e.id != id).toList(),
      ),
    );
  }

  String exportBackup() => _data.toBackupJson();
}
