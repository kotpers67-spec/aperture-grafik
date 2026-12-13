import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:uuid/uuid.dart';

import '../data/app_repository.dart';
import '../data/sqlite_app_repository.dart';
import '../domain/finance_service.dart';
import '../domain/models.dart';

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
  AppController(
    this._repository, {
    this.onSaveError = _ignoreSaveError,
  }) : super(const AsyncValue.loading()) {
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
      } catch (error) {
        // A newer optimistic save may already include this change. Roll back
        // and report an error only when this failed value is still current.
        // A newer save persists a complete state snapshot and will report its
        // own failure if it also cannot be written.
        final persisted = _lastPersistedState;
        if (mounted && identical(state.asData?.value, value) && persisted != null) {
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
      return shift.copyWith(
        earningsMinor: _finance.earnings(
          revenueMinor: _data.payment.trackRevenue ? shift.revenueMinor : 0,
          payment: _data.payment,
          customRevenuePercent: shift.customRevenuePercent,
          customDailyRateMinor: shift.customDailyRateMinor,
          customHourlyRateMinor: shift.customHourlyRateMinor,
          workedHours: shift.durationHours,
        ),
        updatedAt: now,
        clearAdaptiveEarningsOriginal: true,
      );
    }).toList();
    await _save(_data.copyWith(settings: settings, shifts: restoredShifts));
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
  }) async {
    if (!state.hasValue) return;
    final existing = id == null
        ? null
        : _data.shifts.where((item) => item.id == id).firstOrNull;
    if (id != null && existing == null) return;
    final now = DateTime.now();
    final shiftEnd = end.isBefore(start) ? end.add(const Duration(days: 1)) : end;
    final durationMinutes = shiftEnd.difference(start).inMinutes;
    final workedHours = durationMinutes < 0 ? 0.0 : durationMinutes / 60.0;
    final cleanRevenueMinor = _data.payment.trackRevenue ? revenueMinor : 0;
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
        payment: _data.payment,
        customRevenuePercent: customRevenuePercent,
        customDailyRateMinor: customDailyRateMinor,
        customHourlyRateMinor: customHourlyRateMinor,
        manualEarningsMinor: manualEarningsMinor,
        workedHours: workedHours,
      ),
      comment: comment.trim(),
      customRevenuePercent: customRevenuePercent,
      customDailyRateMinor: customDailyRateMinor,
      customHourlyRateMinor: customHourlyRateMinor,
      manualEarningsMinor: manualEarningsMinor,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    final others = _data.shifts.where((item) => item.id != shift.id).toList();
    await _save(
      _data.copyWith(
        shifts: [...others, shift]..sort((a, b) => b.date.compareTo(a.date)),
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
    final isLateMonthAdvance =
        _data.payment.advanceDay > _data.payment.salaryDay;
    final periodMonth = payout.kind == PayoutKind.advance
        ? _finance.advanceAccrualMonth(
            payout.date,
            advanceDay: _data.payment.advanceDay,
            salaryDay: _data.payment.salaryDay,
          )
        : DateTime(
            payout.date.year,
            payout.date.month - (isLateMonthAdvance ? 1 : 0),
            1,
          );
    final periodStart = DateTime(periodMonth.year, periodMonth.month, 1);
    final periodEnd = DateTime(periodMonth.year, periodMonth.month + 1, 0);

    final periodShifts = _data.shifts.where((s) {
      final shiftDate = DateTime(s.date.year, s.date.month, s.date.day);
      return !shiftDate.isBefore(periodStart) && !shiftDate.isAfter(periodEnd);
    }).toList();
    final excluded = periodShifts
        .where(
          (s) =>
              s.manualEarningsMinor != null ||
              s.customDailyRateMinor != null ||
              s.customHourlyRateMinor != null,
        )
        .toList();
    final included = periodShifts
        .where(
          (s) =>
              s.manualEarningsMinor == null &&
              s.customDailyRateMinor == null &&
              s.customHourlyRateMinor == null,
        )
        .toList();

    if (included.isEmpty) return 0;

    final trackRevenue = _data.payment.trackRevenue;
    final revenuePercent = _data.payment.revenuePercent;
    int shiftRevenueShare(Shift s) => trackRevenue
        ? (s.revenueMinor * (s.customRevenuePercent ?? revenuePercent) / 100)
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
      if (_data.payment.advanceMode == AdvanceCalculationMode.percent) {
        final share = _data.payment.advancePercent / 100;
        impliedTotalMinor =
            share <= 0 ? 0 : (actualAmountMinor / share).round();
      } else {
        impliedTotalMinor = actualAmountMinor;
      }
    } else {
      // Salary = total − advances → total = salary + advances for periodMonth
      final advancesInPeriod = _data.payouts
          .where((p) {
            if (p.kind != PayoutKind.advance || p.id == payout.id) return false;
            final accrual = _finance.advanceAccrualMonth(
              p.date,
              advanceDay: _data.payment.advanceDay,
              salaryDay: _data.payment.salaryDay,
            );
            return accrual.year == periodMonth.year &&
                accrual.month == periodMonth.month;
          })
          .fold<int>(0, (sum, p) => sum + p.amountMinor);
      impliedTotalMinor = actualAmountMinor + advancesInPeriod;
    }

    final adjustedTotal = impliedTotalMinor - excludedTotal - totalRevenue;
    if (adjustedTotal <= 0) return 0;
    final reconciledPeriodRate = (adjustedTotal / included.length).round();
    final now = DateTime.now();
    final updatedIncluded = included.map((s) {
      final rev = shiftRevenueShare(s);
      // The entered payout is the source of truth for the reconciled rate;
      // do not cap it at the ordinary configured daily rate.
      return s.copyWith(
        earningsMinor: reconciledPeriodRate + rev,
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
    });
    _saveTail = importOp.catchError((Object _) {});
    await importOp;
  }

  String exportBackup() => _data.toBackupJson();
}
