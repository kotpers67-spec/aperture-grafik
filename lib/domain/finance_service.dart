import 'formula_engine.dart';
import 'models.dart';
import 'schedule_service.dart';

class WeekdayStats {
  const WeekdayStats({
    required this.weekday,
    required this.shiftsCount,
    required this.totalHours,
    required this.totalEarningsMinor,
    required this.averageEarningsMinor,
    required this.averageRevenueMinor,
  });

  final int weekday;
  final int shiftsCount;
  final double totalHours;
  final int totalEarningsMinor;
  final int averageEarningsMinor;
  final int averageRevenueMinor;
}

class ColleagueStats {
  const ColleagueStats({
    required this.colleague,
    required this.shiftsCount,
    required this.averageRevenueMinor,
    required this.averageEarningsMinor,
  });

  final Colleague colleague;
  final int shiftsCount;
  final int averageRevenueMinor;
  final int averageEarningsMinor;
}

class TaxBreakdown {
  const TaxBreakdown({
    required this.grossMinor,
    required this.taxMinor,
    required this.netMinor,
  });

  final int grossMinor;
  final int taxMinor;
  final int netMinor;
}

class GoalProgress {
  const GoalProgress({
    required this.savedMinor,
    required this.remainingMinor,
    required this.percent,
    required this.remainingShifts,
    required this.neededPerShiftMinor,
    required this.isCompleted,
  });

  final int savedMinor;
  final int remainingMinor;
  final double percent;
  final int remainingShifts;
  final int neededPerShiftMinor;
  final bool isCompleted;
}

class RevenueTierProgress {
  const RevenueTierProgress({
    required this.currentPercent,
    required this.nextTier,
    required this.remainingRevenueMinor,
    required this.progress,
    this.currentTier,
  });

  final double currentPercent;
  final RevenueTier nextTier;
  final int remainingRevenueMinor;
  final double progress;
  final RevenueTier? currentTier;
}

class SimulationResult {
  const SimulationResult({
    required this.baselineStatus,
    required this.simulatedStatus,
    required this.baselineMonthEarningsMinor,
    required this.simulatedMonthEarningsMinor,
  });

  final PayoutStatus baselineStatus;
  final PayoutStatus simulatedStatus;
  final int baselineMonthEarningsMinor;
  final int simulatedMonthEarningsMinor;

  int get deltaEarningsMinor =>
      simulatedMonthEarningsMinor - baselineMonthEarningsMinor;
}

class PayoutStatus {
  const PayoutStatus({
    required this.nextKind,
    required this.nextDate,
    required this.daysLeft,
    required this.lastPayout,
    required this.earnedSinceLastPayoutMinor,
    required this.estimatedNextPayoutMinor,
    required this.workedHoursInPeriod,
    required this.estimatedNextPayoutHours,
    this.periodStart,
    this.periodEnd,
    this.periodMonth,
    this.isOverdue = false,
    this.unrecordedPayoutKind,
    this.unrecordedPayoutAmountMinor = 0,
    this.unrecordedPayoutDate,
    this.unrecordedPayoutMonth,
    this.unrecordedPayoutHours = 0.0,
  });

  final PayoutKind nextKind;
  final DateTime nextDate;
  final int daysLeft;
  final Payout? lastPayout;
  final int earnedSinceLastPayoutMinor;
  final int estimatedNextPayoutMinor;

  /// Суммарные отработанные часы за период (с последней выплаты).
  final double workedHoursInPeriod;

  /// Часы, за которые рассчитана следующая выплата (аванс / зарплата).
  final double estimatedNextPayoutHours;

  /// Начало, конец и месяц расчётного периода для следующей выплаты.
  final DateTime? periodStart;
  final DateTime? periodEnd;
  final DateTime? periodMonth;

  /// Плановая дата следующей выплаты уже прошла.
  final bool isOverdue;

  /// Невнесённая выплата (аванс или зарплата), которую нужно показать
  /// рядом с основной суммой, пока пользователь не зафиксирует её.
  final PayoutKind? unrecordedPayoutKind;
  final int unrecordedPayoutAmountMinor;
  final DateTime? unrecordedPayoutDate;
  final DateTime? unrecordedPayoutMonth;
  final double unrecordedPayoutHours;
}

class FinanceService {
  const FinanceService();

  static const defaultAdvanceShare = 0.30;
  static const FormulaEngine _formulaEngine = FormulaEngine();
  static const Set<ShiftKind> _absenceKinds = {
    ShiftKind.vacation,
    ShiftKind.sickLeave,
    ShiftKind.dayOff,
    ShiftKind.swap,
    ShiftKind.missed,
  };

  /// Resolves the effective revenue commission percentage for [revenueMinor],
  /// using the highest matching [RevenueTier] if configured, or falling back
  /// to [PaymentSettings.revenuePercent].
  double effectiveRevenuePercent(int revenueMinor, PaymentSettings payment) {
    if (payment.revenueTiers.isEmpty) {
      return payment.revenuePercent;
    }
    final safeRevenue = revenueMinor < 0 ? 0 : revenueMinor;
    final sorted = RevenueTier.sortTiers(payment.revenueTiers);
    RevenueTier? matched;
    for (final tier in sorted) {
      if (safeRevenue >= tier.minRevenueMinor) {
        matched = tier;
      }
    }
    return matched?.percent ?? payment.revenuePercent;
  }

  /// Returns progress toward the next higher [RevenueTier], or `null` if
  /// revenue tracking is off, no tiers exist, or the top tier is already met.
  RevenueTierProgress? nextRevenueTierProgress(
    int revenueMinor,
    PaymentSettings payment,
  ) {
    if (!payment.trackRevenue || payment.revenueTiers.isEmpty) {
      return null;
    }
    final safeRevenue = revenueMinor < 0 ? 0 : revenueMinor;
    final sorted = RevenueTier.sortTiers(payment.revenueTiers);
    RevenueTier? currentTier;
    RevenueTier? nextTier;
    for (final tier in sorted) {
      if (safeRevenue >= tier.minRevenueMinor) {
        currentTier = tier;
      } else {
        nextTier = tier;
        break;
      }
    }
    if (nextTier == null) return null;
    final prevMin = currentTier?.minRevenueMinor ?? 0;
    final span = nextTier.minRevenueMinor - prevMin;
    final progress = span > 0
        ? ((safeRevenue - prevMin) / span).clamp(0.0, 1.0).toDouble()
        : 0.0;
    return RevenueTierProgress(
      currentPercent: currentTier?.percent ?? payment.revenuePercent,
      nextTier: nextTier,
      remainingRevenueMinor: nextTier.minRevenueMinor - safeRevenue,
      progress: progress,
      currentTier: currentTier,
    );
  }

  int earnings({
    required int revenueMinor,
    required PaymentSettings payment,
    ShiftKind kind = ShiftKind.scheduled,
    double? customRevenuePercent,
    int? customDailyRateMinor,
    int? customHourlyRateMinor,
    int? manualEarningsMinor,
    double? workedHours,
    int tipsMinor = 0,
    int bonusMinor = 0,
    int penaltyMinor = 0,
    double? rateMultiplier,
    bool isNightShift = false,
    bool isHoliday = false,
    int shiftsCount = 1,
  }) {
    final cleanTips = tipsMinor < 0 ? 0 : tipsMinor;
    final cleanBonus = bonusMinor < 0 ? 0 : bonusMinor;
    final cleanPenalty = penaltyMinor < 0 ? 0 : penaltyMinor;

    if (manualEarningsMinor != null) {
      return manualEarningsMinor;
    }
    if (!kind.isWorking) {
      final total = cleanTips + cleanBonus - cleanPenalty;
      return total < 0 ? 0 : total;
    }

    final rawHours = workedHours ?? 0.0;
    final hours = rawHours < 0 ? 0.0 : rawHours;
    final effectiveRevenueMinor = revenueMinor < 0 ? 0 : revenueMinor;
    final int effectiveHourlyRate =
        customHourlyRateMinor ?? payment.hourlyRateMinor;
    final int effectiveDailyRate =
        customDailyRateMinor ?? payment.dailyRateMinor;
    final double multiplier = rateMultiplier != null && rateMultiplier > 0
        ? rateMultiplier
        : (isHoliday ? payment.holidayMultiplier : 1.0);
    final double resolvedRevPercent = payment.trackRevenue
        ? (customRevenuePercent ??
              effectiveRevenuePercent(effectiveRevenueMinor, payment))
        : 0.0;

    if (payment.salaryMode == SalaryCalculationMode.customFormula) {
      final formula = payment.customFormula?.trim() ?? '';
      final validation = _formulaEngine.validate(formula);
      if (validation.isValid) {
        final ctx = FormulaContext(
          daily: effectiveDailyRate / 100.0,
          hourly: effectiveHourlyRate / 100.0,
          hours: hours,
          rev: payment.trackRevenue ? effectiveRevenueMinor / 100.0 : 0.0,
          revPercent: resolvedRevPercent,
          tips: cleanTips / 100.0,
          bonus: cleanBonus / 100.0,
          penalty: cleanPenalty / 100.0,
          mult: multiplier,
          tax: payment.effectiveTaxPercent,
          isHoliday: isHoliday ? 1.0 : 0.0,
          isNight: isNightShift ? 1.0 : 0.0,
          shifts: (shiftsCount < 1 ? 1 : shiftsCount).toDouble(),
        );
        final majorValue = _formulaEngine.evaluate(formula, ctx);
        final scaled = majorValue * 100.0;
        var total = scaled.isFinite
            ? scaled.clamp(-9000000000000000.0, 9000000000000000.0).round()
            : 0;
        if (!validation.usedVariables.contains('tips')) {
          total += cleanTips;
        }
        if (!validation.usedVariables.contains('bonus')) {
          total += cleanBonus;
        }
        if (!validation.usedVariables.contains('penalty')) {
          total -= cleanPenalty;
        }
        return total < 0 ? 0 : total;
      }
    }

    int baseRate;
    switch (payment.salaryMode) {
      case SalaryCalculationMode.hourly:
        baseRate = _hourlyPay(hours, effectiveHourlyRate, payment);
      case SalaryCalculationMode.combined:
        baseRate =
            effectiveDailyRate +
            _hourlyPay(hours, effectiveHourlyRate, payment);
      case SalaryCalculationMode.daily:
      case SalaryCalculationMode.customFormula:
        // Invalid/empty customFormula falls back cleanly to daily mode.
        baseRate = effectiveDailyRate;
    }

    if (multiplier != 1.0) {
      baseRate = (baseRate * multiplier).round();
    }
    if (isNightShift && payment.nightBonusPercent > 0) {
      baseRate = (baseRate * (1.0 + payment.nightBonusPercent / 100.0)).round();
    }

    final int revenuePart = payment.trackRevenue
        ? (effectiveRevenueMinor * resolvedRevPercent / 100).round()
        : 0;

    final total = baseRate + revenuePart + cleanTips + cleanBonus - cleanPenalty;
    return total < 0 ? 0 : total;
  }

  int _hourlyPay(double hours, int hourlyRateMinor, PaymentSettings payment) {
    final threshold = payment.overtimeThresholdHours;
    if (threshold != null && threshold > 0 && hours > threshold) {
      return (threshold * hourlyRateMinor +
              (hours - threshold) *
                  hourlyRateMinor *
                  payment.overtimeMultiplier)
          .round();
    }
    return (hours * hourlyRateMinor).round();
  }

  bool formulaIncludesTax(PaymentSettings payment) {
    if (payment.salaryMode != SalaryCalculationMode.customFormula) {
      return false;
    }
    final formula = payment.customFormula?.trim() ?? '';
    if (formula.isEmpty) return false;
    final validation = _formulaEngine.validate(formula);
    return validation.isValid && validation.usedVariables.contains('tax');
  }

  /// Calculates tax breakdown for stored shift earnings, preventing double tax
  /// deduction when a custom formula already subtracted the `tax` variable.
  TaxBreakdown calculateShiftEarningsTax(
    int earningsMinor,
    PaymentSettings payment,
  ) {
    final safe = earningsMinor < 0 ? 0 : earningsMinor;
    if (formulaIncludesTax(payment)) {
      final taxRate = payment.effectiveTaxPercent / 100.0;
      if (taxRate <= 0 || taxRate >= 1.0) {
        return TaxBreakdown(grossMinor: safe, taxMinor: 0, netMinor: safe);
      }
      final gross = (safe / (1.0 - taxRate)).round();
      final tax = gross - safe;
      return TaxBreakdown(
        grossMinor: gross,
        taxMinor: tax < 0 ? 0 : tax,
        netMinor: safe,
      );
    }
    return calculateTax(safe, payment);
  }

  TaxBreakdown calculateTax(int grossMinor, PaymentSettings payment) {
    final safeGross = grossMinor < 0 ? 0 : grossMinor;
    final taxRate = payment.effectiveTaxPercent / 100.0;
    if (taxRate <= 0) {
      return TaxBreakdown(
        grossMinor: safeGross,
        taxMinor: 0,
        netMinor: safeGross,
      );
    }
    if (payment.pricesAreNet) {
      final denom = 1.0 - taxRate;
      final gross = denom > 0 ? (safeGross / denom).round() : safeGross;
      final tax = gross - safeGross;
      return TaxBreakdown(
        grossMinor: gross,
        taxMinor: tax < 0 ? 0 : tax,
        netMinor: safeGross,
      );
    } else {
      final tax = (safeGross * taxRate).round();
      final net = safeGross - tax;
      return TaxBreakdown(
        grossMinor: safeGross,
        taxMinor: tax,
        netMinor: net < 0 ? 0 : net,
      );
    }
  }

  PaymentSettings paymentForWorkplace(AppState state, String? workplaceId) {
    if (workplaceId == null) return state.payment;
    for (final wp in state.workplaces) {
      if (wp.id == workplaceId) return wp.payment;
    }
    return state.payment;
  }

  Schedule scheduleForWorkplace(AppState state, String? workplaceId) {
    if (workplaceId == null) return state.schedule;
    for (final wp in state.workplaces) {
      if (wp.id == workplaceId) return wp.schedule;
    }
    return state.schedule;
  }

  /// Returns shifts matching [workplaceId] and [AppSettings.dataVisibilityMode].
  List<Shift> visibleShifts(AppState state, {String? workplaceId}) {
    final mode = state.settings.dataVisibilityMode;
    return state.shifts.where((s) {
      if (workplaceId != null && s.workplaceId != workplaceId) return false;
      switch (mode) {
        case DataVisibilityMode.combined:
          return true;
        case DataVisibilityMode.offlineOnly:
          return s.origin == DataOrigin.offline;
        case DataVisibilityMode.onlineOnly:
          return s.origin == DataOrigin.online;
      }
    }).toList();
  }

  /// Splits earned minor amounts and shift counts between offline and online
  /// shifts regardless of [AppSettings.dataVisibilityMode].
  ({int offlineMinor, int onlineMinor, int offlineCount, int onlineCount})
  splitByOrigin(AppState state, {DateTime? month, String? workplaceId}) {
    var offlineMinor = 0;
    var onlineMinor = 0;
    var offlineCount = 0;
    var onlineCount = 0;
    for (final s in state.shifts) {
      if (workplaceId != null && s.workplaceId != workplaceId) continue;
      if (month != null &&
          (s.date.year != month.year || s.date.month != month.month)) {
        continue;
      }
      if (s.origin == DataOrigin.online) {
        onlineMinor += s.earningsMinor;
        onlineCount++;
      } else {
        offlineMinor += s.earningsMinor;
        offlineCount++;
      }
    }
    return (
      offlineMinor: offlineMinor,
      onlineMinor: onlineMinor,
      offlineCount: offlineCount,
      onlineCount: onlineCount,
    );
  }

  GoalProgress calculateGoalProgress(
    FinancialGoal goal,
    AppState state,
    DateTime now, {
    bool deductTaxAndExpenses = true,
  }) {
    final today = _day(now);
    final deadline = _day(goal.deadline);
    final created = _day(goal.createdAt);
    final startDate = created.isAfter(today) ? today : created;
    final endDate = deadline.isBefore(today) ? deadline : today;

    final windowShifts = visibleShifts(state).where((s) {
      final d = _day(s.date);
      return !d.isBefore(startDate) && !d.isAfter(endDate);
    }).toList();

    int netEarningsFor(Iterable<Shift> shifts) {
      final byWorkplace = <String?, int>{};
      for (final s in shifts) {
        byWorkplace[s.workplaceId] =
            (byWorkplace[s.workplaceId] ?? 0) + s.earningsMinor;
      }
      var net = 0;
      for (final entry in byWorkplace.entries) {
        final payment = paymentForWorkplace(state, entry.key);
        net += deductTaxAndExpenses
            ? calculateShiftEarningsTax(entry.value, payment).netMinor
            : entry.value;
      }
      return net;
    }

    final goalShifts = windowShifts.where(
      (s) => goal.workplaceId == null || s.workplaceId == goal.workplaceId,
    );
    final goalNetMinor = netEarningsFor(goalShifts);

    var expensesMinor = 0;
    if (deductTaxAndExpenses && state.settings.featureModules.expensesEnabled) {
      final allNetMinor = goal.workplaceId == null
          ? goalNetMinor
          : netEarningsFor(windowShifts);
      final sharedRatio = allNetMinor > 0
          ? (goalNetMinor / allNetMinor).clamp(0.0, 1.0)
          : 0.0;

      for (final expense in state.expenses) {
        final d = _day(expense.date);
        if (d.isBefore(startDate) || d.isAfter(endDate)) continue;
        final amount = expense.amountMinor < 0 ? 0 : expense.amountMinor;
        if (goal.workplaceId == null ||
            expense.workplaceId == goal.workplaceId) {
          expensesMinor += amount;
        } else if (expense.workplaceId == null) {
          expensesMinor += (amount * sharedRatio).round();
        }
      }
    }

    final rawSaved = goalNetMinor - expensesMinor;
    final savedMinor = rawSaved < 0 ? 0 : rawSaved;

    final target = goal.targetMinor < 0 ? 0 : goal.targetMinor;
    final remaining = (target - savedMinor).clamp(0, target);
    final double percent = target > 0
        ? (savedMinor / target).clamp(0.0, 1.0)
        : 1.0;

    final schedule = scheduleForWorkplace(state, goal.workplaceId);
    const scheduleService = ScheduleService();
    final scopedVisibleShifts = visibleShifts(
      state,
      workplaceId: goal.workplaceId,
    );
    var remainingShifts = 0;
    if (!deadline.isBefore(today)) {
      var cursor = _addDays(today, 1);
      while (!cursor.isAfter(deadline)) {
        final dayShifts = scopedVisibleShifts.where((s) {
          return _sameDay(s.date, cursor);
        }).toList();
        final workingCount = dayShifts.where((s) => s.kind.isWorking).length;
        final hasAbsence = dayShifts.any((s) => _absenceKinds.contains(s.kind));
        if (workingCount > 0) {
          remainingShifts += workingCount;
        } else if (!hasAbsence && scheduleService.isWorkDay(schedule, cursor)) {
          remainingShifts++;
        }
        cursor = _addDays(cursor, 1);
      }
    }

    final neededPerShiftMinor = remaining <= 0
        ? 0
        : (remainingShifts > 0
              ? (remaining / remainingShifts).ceil()
              : remaining);

    return GoalProgress(
      savedMinor: savedMinor,
      remainingMinor: remaining,
      percent: percent,
      remainingShifts: remainingShifts,
      neededPerShiftMinor: neededPerShiftMinor,
      isCompleted: target > 0 ? savedMinor >= target : true,
    );
  }

  /// Simulates adding or overriding [hypotheticalShifts] without mutating
  /// [state], returning baseline vs simulated [PayoutStatus] and month totals.
  SimulationResult simulatePayouts({
    required AppState state,
    required List<Shift> hypotheticalShifts,
    required DateTime now,
    String? workplaceId,
  }) {
    final baselineStatus = calculatePayoutStatus(
      state: state,
      now: now,
      workplaceId: workplaceId,
    );
    final overrideIds = hypotheticalShifts.map((s) => s.id).toSet();
    final mergedShifts = <Shift>[
      ...state.shifts.where((s) => !overrideIds.contains(s.id)),
      ...hypotheticalShifts,
    ];
    final simulatedState = state.copyWith(shifts: mergedShifts);
    final simulatedStatus = calculatePayoutStatus(
      state: simulatedState,
      now: now,
      workplaceId: workplaceId,
    );

    int monthEarnings(AppState targetState) =>
        visibleShifts(targetState, workplaceId: workplaceId)
            .where((s) => s.date.year == now.year && s.date.month == now.month)
            .fold<int>(0, (sum, s) => sum + s.earningsMinor);

    return SimulationResult(
      baselineStatus: baselineStatus,
      simulatedStatus: simulatedStatus,
      baselineMonthEarningsMinor: monthEarnings(state),
      simulatedMonthEarningsMinor: monthEarnings(simulatedState),
    );
  }

  DateTime _resolveDate(int year, int month, int targetDay) {
    final maxDay = DateTime(year, month + 1, 0).day;
    final clampedDay = targetDay > maxDay
        ? maxDay
        : (targetDay < 1 ? 1 : targetDay);
    return DateTime(year, month, clampedDay);
  }

  DateTime _adjustWeekendPayout(DateTime date, bool shiftWeekend) {
    if (!shiftWeekend) return date;
    if (date.weekday == DateTime.saturday) {
      return DateTime(date.year, date.month, date.day - 1);
    }
    if (date.weekday == DateTime.sunday) {
      return DateTime(date.year, date.month, date.day - 2);
    }
    return date;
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

  bool isLateAdvanceCycle(PaymentSettings payment) =>
      payment.payoutCycle == PayoutCycle.twiceMonthly &&
      payment.advanceDay > payment.salaryDay;

  DateTime payoutAccrualMonthFor(Payout payout, PaymentSettings payment) {
    final explicit = _parsePeriodMonthIso(payout.periodMonthIso);
    if (explicit != null) return explicit;
    final d = _day(payout.date);
    if (payment.payoutCycle != PayoutCycle.twiceMonthly) {
      if (payment.payoutCycle == PayoutCycle.monthly &&
          payment.shiftWeekendPayout) {
        for (var mo = -1; mo <= 1; mo++) {
          final m = DateTime(d.year, d.month + mo, 1);
          final logical = _resolveDate(m.year, m.month, payment.salaryDay);
          if (_sameDay(_adjustWeekendPayout(logical, true), d)) {
            return DateTime(logical.year, logical.month, 1);
          }
        }
      }
      return DateTime(d.year, d.month, 1);
    }
    if (payment.shiftWeekendPayout) {
      for (var mo = -1; mo <= 1; mo++) {
        final m = DateTime(d.year, d.month + mo, 1);
        final targetDay = payout.kind == PayoutKind.advance
            ? payment.advanceDay
            : payment.salaryDay;
        final logical = _resolveDate(m.year, m.month, targetDay);
        if (_sameDay(_adjustWeekendPayout(logical, true), d)) {
          return _candidateAccrualMonth(logical, payout.kind, payment);
        }
      }
    }
    return _candidateAccrualMonth(d, payout.kind, payment);
  }

  DateTime _payoutAccrualMonth(Payout payout, PaymentSettings payment) =>
      payoutAccrualMonthFor(payout, payment);

  DateTime _addDays(DateTime d, int days) =>
      DateTime(d.year, d.month, d.day + days);

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Суммирует отработанные часы по списку рабочих смен (с учётом перерывов).
  double _totalHours(List<Shift> shifts) {
    return shifts.fold<double>(0.0, (sum, s) {
      if (!s.kind.isWorking) return sum;
      return sum + s.durationHours;
    });
  }

  PayoutStatus calculatePayoutStatus({
    required AppState state,
    required DateTime now,
    String? workplaceId,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final payment = paymentForWorkplace(state, workplaceId);
    final scopedShifts = visibleShifts(state, workplaceId: workplaceId);
    final scopedPayouts = workplaceId == null
        ? state.payouts
        : state.payouts.where((p) => p.workplaceId == workplaceId).toList();

    // Последняя зафиксированная выплата (с детерминированным tie-breaker)
    final sortedPayouts = [...scopedPayouts]
      ..sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        if (byDate != 0) return byDate;
        final byUpdated = b.updatedAt.compareTo(a.updatedAt);
        if (byUpdated != 0) return byUpdated;
        final byAmount = b.amountMinor.compareTo(a.amountMinor);
        if (byAmount != 0) return byAmount;
        return b.id.compareTo(a.id);
      });
    final lastPayout = sortedPayouts.isEmpty ? null : sortedPayouts.first;

    // Смены с момента последней выплаты
    final DateTime baselineDate = lastPayout != null
        ? DateTime(
            lastPayout.date.year,
            lastPayout.date.month,
            lastPayout.date.day,
          )
        : DateTime(today.year, today.month, 1);

    final shiftsSince = scopedShifts.where((s) {
      final d = _day(s.date);
      if (d.isAfter(today)) return false;
      // A payout recorded for the same day must not discard that day's shift
      // for periodic payouts, while daily cycle pays out the day immediately.
      if (payment.payoutCycle == PayoutCycle.daily &&
          lastPayout != null &&
          _sameDay(lastPayout.date, d)) {
        return false;
      }
      return !d.isBefore(baselineDate);
    }).toList();

    final rawEarnedSinceLastPayout = shiftsSince.fold<int>(
      0,
      (sum, s) => sum + s.earningsMinor,
    );
    final earnedSinceLastPayoutMinor = calculateShiftEarningsTax(
      rawEarnedSinceLastPayout,
      payment,
    ).netMinor;
    final workedHoursInPeriod = _totalHours(shiftsSince);

    switch (payment.payoutCycle) {
      case PayoutCycle.twiceMonthly:
        return _calculateTwiceMonthlyStatus(
          today: today,
          payment: payment,
          scopedShifts: scopedShifts,
          scopedPayouts: scopedPayouts,
          lastPayout: lastPayout,
          earnedSinceLastPayoutMinor: earnedSinceLastPayoutMinor,
          workedHoursInPeriod: workedHoursInPeriod,
        );
      case PayoutCycle.daily:
        return _calculateDailyStatus(
          state: state,
          today: today,
          workplaceId: workplaceId,
          scopedShifts: scopedShifts,
          scopedPayouts: scopedPayouts,
          lastPayout: lastPayout,
          earnedSinceLastPayoutMinor: earnedSinceLastPayoutMinor,
          workedHoursInPeriod: workedHoursInPeriod,
        );
      case PayoutCycle.weekly:
        return _calculateWeeklyStatus(
          today: today,
          payment: payment,
          scopedShifts: scopedShifts,
          scopedPayouts: scopedPayouts,
          lastPayout: lastPayout,
          earnedSinceLastPayoutMinor: earnedSinceLastPayoutMinor,
          workedHoursInPeriod: workedHoursInPeriod,
        );
      case PayoutCycle.biweekly:
        return _calculateBiweeklyStatus(
          state: state,
          today: today,
          workplaceId: workplaceId,
          payment: payment,
          scopedShifts: scopedShifts,
          scopedPayouts: scopedPayouts,
          lastPayout: lastPayout,
          earnedSinceLastPayoutMinor: earnedSinceLastPayoutMinor,
          workedHoursInPeriod: workedHoursInPeriod,
        );
      case PayoutCycle.monthly:
        return _calculateMonthlyStatus(
          today: today,
          payment: payment,
          scopedShifts: scopedShifts,
          scopedPayouts: scopedPayouts,
          lastPayout: lastPayout,
          earnedSinceLastPayoutMinor: earnedSinceLastPayoutMinor,
          workedHoursInPeriod: workedHoursInPeriod,
        );
    }
  }

  PayoutStatus _calculateTwiceMonthlyStatus({
    required DateTime today,
    required PaymentSettings payment,
    required List<Shift> scopedShifts,
    required List<Payout> scopedPayouts,
    required Payout? lastPayout,
    required int earnedSinceLastPayoutMinor,
    required double workedHoursInPeriod,
  }) {
    // Кандидаты на выплату: -1..+2 месяца
    final candidates =
        <({DateTime logicalDate, DateTime date, PayoutKind kind})>[];
    for (int mo = -1; mo <= 2; mo++) {
      final m = DateTime(today.year, today.month + mo, 1);
      final advLogical = _resolveDate(m.year, m.month, payment.advanceDay);
      candidates.add((
        logicalDate: advLogical,
        date: _adjustWeekendPayout(advLogical, payment.shiftWeekendPayout),
        kind: PayoutKind.advance,
      ));
      final salLogical = _resolveDate(m.year, m.month, payment.salaryDay);
      candidates.add((
        logicalDate: salLogical,
        date: _adjustWeekendPayout(salLogical, payment.shiftWeekendPayout),
        kind: PayoutKind.salary,
      ));
    }
    candidates.sort((a, b) => a.date.compareTo(b.date));

    // Первая выплата >= сегодня, ещё не закрытая записью за тот же расчётный месяц
    final upcoming = candidates.firstWhere(
      (c) {
        if (c.date.isBefore(today)) return false;
        final candidateMonth = _candidateAccrualMonth(
          c.logicalDate,
          c.kind,
          payment,
        );
        return !scopedPayouts.any((p) {
          if (p.kind != c.kind) return false;
          final explicitMonth = _parsePeriodMonthIso(p.periodMonthIso);
          if (explicitMonth != null) {
            return explicitMonth.year == candidateMonth.year &&
                explicitMonth.month == candidateMonth.month;
          }
          if (_sameDay(p.date, c.date) || _sameDay(p.date, c.logicalDate)) {
            return true;
          }
          final payoutMonth = _candidateAccrualMonth(p.date, p.kind, payment);
          return payoutMonth.year == candidateMonth.year &&
              payoutMonth.month == candidateMonth.month;
        });
      },
      orElse: () {
        final fallbackLogical = _resolveDate(
          today.year,
          today.month + 1,
          payment.salaryDay,
        );
        return (
          logicalDate: fallbackLogical,
          date: _adjustWeekendPayout(
            fallbackLogical,
            payment.shiftWeekendPayout,
          ),
          kind: PayoutKind.salary,
        );
      },
    );

    final nextKind = upcoming.kind;
    final nextDate = upcoming.date;
    final nextLogicalDate = upcoming.logicalDate;
    final isOverdue = nextDate.isBefore(today);
    final daysLeft = _sameDay(nextDate, today)
        ? 0
        : _calendarDaysBetween(today, nextDate);

    // Аванс относится к календарному месяцу начисления. Если его внесли
    // с задержкой в первые дни следующего месяца, привязываем его к прошлому.
    final isLateMonthAdvance = isLateAdvanceCycle(payment);
    final advanceMonth = advanceAccrualMonth(
      nextLogicalDate,
      advanceDay: payment.advanceDay,
      salaryDay: payment.salaryDay,
    );
    final advanceMonthShifts = scopedShifts.where((shift) {
      final d = _day(shift.date);
      return d.year == advanceMonth.year &&
          d.month == advanceMonth.month &&
          !d.isAfter(today) &&
          !d.isAfter(nextDate);
    }).toList();

    // Зарплата закрывает строго свой расчётный месяц за вычетом реально
    // внесённых авансов этого месяца (без смен следующего месяца).
    final salaryMonth = DateTime(
      nextLogicalDate.year,
      nextLogicalDate.month - (isLateMonthAdvance ? 1 : 0),
      1,
    );
    final salaryMonthShifts = scopedShifts.where((shift) {
      final d = _day(shift.date);
      return d.year == salaryMonth.year &&
          d.month == salaryMonth.month &&
          !d.isAfter(today);
    }).toList();
    final salaryMonthEarningsRaw = salaryMonthShifts.fold<int>(
      0,
      (sum, shift) => sum + shift.earningsMinor,
    );
    final salaryMonthEarnings = calculateShiftEarningsTax(
      salaryMonthEarningsRaw,
      payment,
    ).netMinor;
    final salaryMonthHours = _totalHours(salaryMonthShifts);
    final advancesInSalaryMonth = scopedPayouts
        .where((payout) {
          if (payout.kind != PayoutKind.advance) return false;
          final accrual = _payoutAccrualMonth(payout, payment);
          return accrual.year == salaryMonth.year &&
              accrual.month == salaryMonth.month;
        })
        .fold<int>(0, (sum, payout) => sum + payout.amountMinor);

    // Перенос переплаты аванса за предыдущий месяц (только если там были смены).
    final prevMonthForDebt = DateTime(
      salaryMonth.year,
      salaryMonth.month - 1,
      1,
    );
    final prevHasSalary = scopedPayouts.any((p) {
      if (p.kind != PayoutKind.salary) return false;
      final acc = _payoutAccrualMonth(p, payment);
      return acc.year == prevMonthForDebt.year &&
          acc.month == prevMonthForDebt.month;
    });
    var advanceOverpayCarryover = 0;
    if (!prevHasSalary) {
      final prevMonthWorkShifts = scopedShifts.where((s) {
        final d = _day(s.date);
        return d.year == prevMonthForDebt.year &&
            d.month == prevMonthForDebt.month &&
            !d.isAfter(today);
      }).toList();
      if (prevMonthWorkShifts.isNotEmpty) {
        final prevEarn = calculateShiftEarningsTax(
          prevMonthWorkShifts.fold<int>(0, (sum, s) => sum + s.earningsMinor),
          payment,
        ).netMinor;
        final prevAdv = scopedPayouts
            .where((p) {
              if (p.kind != PayoutKind.advance) return false;
              final acc = _payoutAccrualMonth(p, payment);
              return acc.year == prevMonthForDebt.year &&
                  acc.month == prevMonthForDebt.month;
            })
            .fold<int>(0, (sum, p) => sum + p.amountMinor);
        if (prevAdv > prevEarn) {
          advanceOverpayCarryover = prevAdv - prevEarn;
        }
      }
    }

    final salaryRemaining =
        salaryMonthEarnings - advancesInSalaryMonth - advanceOverpayCarryover;

    final periodMonth = nextKind == PayoutKind.advance
        ? advanceMonth
        : salaryMonth;
    final periodStart = DateTime(periodMonth.year, periodMonth.month, 1);
    final periodEnd = DateTime(periodMonth.year, periodMonth.month + 1, 0);

    int estimatedNextPayoutMinor;
    double estimatedNextPayoutHours;
    PayoutKind? unrecordedPayoutKind;
    int unrecordedPayoutAmountMinor = 0;
    DateTime? unrecordedPayoutDate;
    DateTime? unrecordedPayoutMonth;
    double unrecordedPayoutHours = 0.0;

    if (nextKind == PayoutKind.advance) {
      final advanceCalc = _calculateAdvanceForShifts(
        shifts: advanceMonthShifts,
        payment: payment,
      );
      estimatedNextPayoutMinor = advanceCalc.amountMinor;
      estimatedNextPayoutHours = advanceCalc.hours;

      // Если зарплата за предыдущий месяц ещё не внесена и её плановая дата прошла
      final prevMonth = DateTime(advanceMonth.year, advanceMonth.month - 1, 1);
      final resolvedPrevSalaryLogical = isLateMonthAdvance
          ? _resolveDate(
              advanceMonth.year,
              advanceMonth.month,
              payment.salaryDay,
            )
          : _resolveDate(prevMonth.year, prevMonth.month, payment.salaryDay);
      final resolvedPrevSalaryDate = _adjustWeekendPayout(
        resolvedPrevSalaryLogical,
        payment.shiftWeekendPayout,
      );
      final hasRecordedSalaryForPrevMonth = scopedPayouts.any((payout) {
        if (payout.kind != PayoutKind.salary) return false;
        final accrual = _payoutAccrualMonth(payout, payment);
        return accrual.year == prevMonth.year &&
            accrual.month == prevMonth.month;
      });

      if (!hasRecordedSalaryForPrevMonth &&
          !resolvedPrevSalaryDate.isAfter(today)) {
        final prevMonthShifts = scopedShifts.where((shift) {
          final d = _day(shift.date);
          return d.year == prevMonth.year &&
              d.month == prevMonth.month &&
              !d.isAfter(today);
        }).toList();
        final prevMonthEarnings = calculateShiftEarningsTax(
          prevMonthShifts.fold<int>(
            0,
            (sum, shift) => sum + shift.earningsMinor,
          ),
          payment,
        ).netMinor;
        final prevMonthAdvances = scopedPayouts
            .where((payout) {
              if (payout.kind != PayoutKind.advance) return false;
              final accrual = _payoutAccrualMonth(payout, payment);
              return accrual.year == prevMonth.year &&
                  accrual.month == prevMonth.month;
            })
            .fold<int>(0, (sum, payout) => sum + payout.amountMinor);
        final prevMonthSalaryRemaining = prevMonthEarnings - prevMonthAdvances;
        if (prevMonthSalaryRemaining > 0) {
          final prevTotalHours = _totalHours(prevMonthShifts);
          final prevPaidRatio = prevMonthEarnings > 0
              ? (prevMonthAdvances / prevMonthEarnings).clamp(0.0, 1.0)
              : 0.0;
          unrecordedPayoutKind = PayoutKind.salary;
          unrecordedPayoutAmountMinor = prevMonthSalaryRemaining;
          unrecordedPayoutDate = resolvedPrevSalaryDate;
          unrecordedPayoutMonth = prevMonth;
          unrecordedPayoutHours = (prevTotalHours * (1.0 - prevPaidRatio))
              .clamp(0.0, prevTotalHours);
        }
      }
    } else {
      final hasRecordedAdvanceForMonth = scopedPayouts.any((payout) {
        if (payout.kind != PayoutKind.advance) return false;
        final accrual = _payoutAccrualMonth(payout, payment);
        return accrual.year == salaryMonth.year &&
            accrual.month == salaryMonth.month;
      });
      final resolvedAdvanceDate = _adjustWeekendPayout(
        _resolveDate(
          salaryMonth.year,
          salaryMonth.month,
          payment.advanceDay,
        ),
        payment.shiftWeekendPayout,
      );
      final clampedSalaryRemaining = salaryRemaining > 0 ? salaryRemaining : 0;

      if (!hasRecordedAdvanceForMonth && !resolvedAdvanceDate.isAfter(today)) {
        final expectedAdvance = _calculateAdvanceForShifts(
          shifts: salaryMonthShifts,
          payment: payment,
        );
        if (expectedAdvance.amountMinor > 0) {
          unrecordedPayoutKind = PayoutKind.advance;
          unrecordedPayoutAmountMinor = expectedAdvance.amountMinor;
          unrecordedPayoutDate = resolvedAdvanceDate;
          unrecordedPayoutMonth = salaryMonth;
          unrecordedPayoutHours = expectedAdvance.hours;
          estimatedNextPayoutMinor =
              (clampedSalaryRemaining - expectedAdvance.amountMinor).clamp(
                0,
                clampedSalaryRemaining,
              );
          estimatedNextPayoutHours = (salaryMonthHours - expectedAdvance.hours)
              .clamp(0.0, salaryMonthHours);
        } else {
          estimatedNextPayoutMinor = clampedSalaryRemaining;
          estimatedNextPayoutHours = salaryMonthHours;
        }
      } else {
        // Если текущий аванс уже зафиксирован (или его день в будущем),
        // проверяем не осталась ли незакрытая зарплата предыдущего месяца.
        final prevMonth = DateTime(salaryMonth.year, salaryMonth.month - 1, 1);
        final resolvedPrevSalaryLogical = isLateMonthAdvance
            ? _resolveDate(
                salaryMonth.year,
                salaryMonth.month,
                payment.salaryDay,
              )
            : _resolveDate(prevMonth.year, prevMonth.month, payment.salaryDay);
        final resolvedPrevSalaryDate = _adjustWeekendPayout(
          resolvedPrevSalaryLogical,
          payment.shiftWeekendPayout,
        );
        final hasRecordedSalaryForPrevMonth = scopedPayouts.any((payout) {
          if (payout.kind != PayoutKind.salary) return false;
          final accrual = _payoutAccrualMonth(payout, payment);
          return accrual.year == prevMonth.year &&
              accrual.month == prevMonth.month;
        });
        if (!isLateMonthAdvance &&
            !hasRecordedSalaryForPrevMonth &&
            resolvedPrevSalaryDate.isBefore(today)) {
          final prevMonthShifts = scopedShifts.where((shift) {
            final d = _day(shift.date);
            return d.year == prevMonth.year &&
                d.month == prevMonth.month &&
                !d.isAfter(today);
          }).toList();
          final prevEarn = calculateShiftEarningsTax(
            prevMonthShifts.fold<int>(0, (s, sh) => s + sh.earningsMinor),
            payment,
          ).netMinor;
          final prevAdv = scopedPayouts
              .where((p) {
                if (p.kind != PayoutKind.advance) return false;
                final acc = _payoutAccrualMonth(p, payment);
                return acc.year == prevMonth.year &&
                    acc.month == prevMonth.month;
              })
              .fold<int>(0, (s, p) => s + p.amountMinor);
          final prevSalRem = prevEarn - prevAdv;
          if (prevSalRem > 0) {
            final prevTotalHours = _totalHours(prevMonthShifts);
            final prevPaidRatio = prevEarn > 0
                ? (prevAdv / prevEarn).clamp(0.0, 1.0)
                : 0.0;
            unrecordedPayoutKind = PayoutKind.salary;
            unrecordedPayoutAmountMinor = prevSalRem;
            unrecordedPayoutDate = resolvedPrevSalaryDate;
            unrecordedPayoutMonth = prevMonth;
            unrecordedPayoutHours = (prevTotalHours * (1.0 - prevPaidRatio))
                .clamp(0.0, prevTotalHours);
          }
        }
        estimatedNextPayoutMinor = clampedSalaryRemaining;
        final paidRatio = salaryMonthEarnings > 0
            ? (advancesInSalaryMonth / salaryMonthEarnings).clamp(0.0, 1.0)
            : 0.0;
        estimatedNextPayoutHours = (salaryMonthHours * (1.0 - paidRatio)).clamp(
          0.0,
          salaryMonthHours,
        );
      }
    }

    return PayoutStatus(
      nextKind: nextKind,
      nextDate: nextDate,
      daysLeft: daysLeft,
      lastPayout: lastPayout,
      earnedSinceLastPayoutMinor: earnedSinceLastPayoutMinor,
      estimatedNextPayoutMinor: estimatedNextPayoutMinor,
      workedHoursInPeriod: workedHoursInPeriod,
      estimatedNextPayoutHours: estimatedNextPayoutHours,
      periodStart: periodStart,
      periodEnd: periodEnd,
      periodMonth: periodMonth,
      isOverdue: isOverdue,
      unrecordedPayoutKind: unrecordedPayoutKind,
      unrecordedPayoutAmountMinor: unrecordedPayoutAmountMinor,
      unrecordedPayoutDate: unrecordedPayoutDate,
      unrecordedPayoutMonth: unrecordedPayoutMonth,
      unrecordedPayoutHours: unrecordedPayoutHours,
    );
  }

  PayoutStatus _calculateDailyStatus({
    required AppState state,
    required DateTime today,
    required String? workplaceId,
    required List<Shift> scopedShifts,
    required List<Payout> scopedPayouts,
    required Payout? lastPayout,
    required int earnedSinceLastPayoutMinor,
    required double workedHoursInPeriod,
  }) {
    final payment = paymentForWorkplace(state, workplaceId);
    final hasTodayPayout = scopedPayouts.any((p) => _sameDay(p.date, today));
    final todayShifts = scopedShifts
        .where((s) => _sameDay(s.date, today))
        .toList();
    final todayEarnings = calculateShiftEarningsTax(
      todayShifts.fold<int>(0, (sum, s) => sum + s.earningsMinor),
      payment,
    ).netMinor;
    final todayHours = _totalHours(todayShifts);

    final DateTime nextDate;
    final int estimatedNextPayoutMinor;
    final double estimatedNextPayoutHours;
    if (!hasTodayPayout && todayShifts.isNotEmpty) {
      nextDate = today;
      estimatedNextPayoutMinor = todayEarnings;
      estimatedNextPayoutHours = todayHours;
    } else {
      final schedule = scheduleForWorkplace(state, workplaceId);
      final searchFrom = _addDays(today, 1);
      final upcomingWork = const ScheduleService().nextWorkDay(
        schedule,
        searchFrom,
      );
      nextDate = upcomingWork ?? searchFrom;
      estimatedNextPayoutMinor = 0;
      estimatedNextPayoutHours = 0.0;
    }

    // Surface recent unpaid working days prior to today (without hiding gaps).
    final lookbackStart = _addDays(today, -31);
    final unpaidPastShifts = scopedShifts.where((s) {
      final d = _day(s.date);
      if (!d.isBefore(today) || d.isBefore(lookbackStart)) return false;
      if (s.earningsMinor <= 0) return false;
      return !scopedPayouts.any((p) => _sameDay(p.date, d));
    }).toList();
    final unrecordedMinor = calculateShiftEarningsTax(
      unpaidPastShifts.fold<int>(0, (sum, s) => sum + s.earningsMinor),
      payment,
    ).netMinor;
    DateTime? latestUnpaidDate;
    if (unrecordedMinor > 0) {
      for (final s in unpaidPastShifts) {
        final d = _day(s.date);
        if (latestUnpaidDate == null || d.isAfter(latestUnpaidDate)) {
          latestUnpaidDate = d;
        }
      }
    }

    return PayoutStatus(
      nextKind: PayoutKind.salary,
      nextDate: nextDate,
      daysLeft: _sameDay(nextDate, today)
          ? 0
          : _calendarDaysBetween(today, nextDate),
      lastPayout: lastPayout,
      earnedSinceLastPayoutMinor: earnedSinceLastPayoutMinor,
      estimatedNextPayoutMinor: estimatedNextPayoutMinor,
      workedHoursInPeriod: workedHoursInPeriod,
      estimatedNextPayoutHours: estimatedNextPayoutHours,
      periodStart: nextDate,
      periodEnd: nextDate,
      periodMonth: DateTime(nextDate.year, nextDate.month, 1),
      unrecordedPayoutKind: unrecordedMinor > 0 ? PayoutKind.salary : null,
      unrecordedPayoutAmountMinor: unrecordedMinor,
      unrecordedPayoutDate: latestUnpaidDate,
      unrecordedPayoutMonth: latestUnpaidDate == null
          ? null
          : DateTime(latestUnpaidDate.year, latestUnpaidDate.month, 1),
      unrecordedPayoutHours: unrecordedMinor > 0
          ? _totalHours(unpaidPastShifts)
          : 0.0,
    );
  }

  PayoutStatus _calculateWeeklyStatus({
    required DateTime today,
    required PaymentSettings payment,
    required List<Shift> scopedShifts,
    required List<Payout> scopedPayouts,
    required Payout? lastPayout,
    required int earnedSinceLastPayoutMinor,
    required double workedHoursInPeriod,
  }) {
    final targetWeekday = (payment.salaryDay >= 1 && payment.salaryDay <= 7)
        ? payment.salaryDay
        : DateTime.friday;
    final daysBack = (today.weekday - targetWeekday) % 7;
    final currentOrPrevLogical = _addDays(today, -daysBack);

    final candidates = <({DateTime logicalDate, DateTime date})>[];
    for (var w = -2; w <= 4; w++) {
      final logical = _addDays(currentOrPrevLogical, w * 7);
      candidates.add((
        logicalDate: logical,
        date: _adjustWeekendPayout(logical, payment.shiftWeekendPayout),
      ));
    }

    bool isCandidateClosed(({DateTime logicalDate, DateTime date}) c) {
      final winStart = _addDays(c.logicalDate, -2);
      final winEnd = _addDays(c.logicalDate, 2);
      return scopedPayouts.any((p) {
        final pd = _day(p.date);
        if (_sameDay(pd, c.date) || _sameDay(pd, c.logicalDate)) return true;
        return !pd.isBefore(winStart) && !pd.isAfter(winEnd);
      });
    }

    final upcoming = candidates.firstWhere(
      (c) => !c.date.isBefore(today) && !isCandidateClosed(c),
      orElse: () {
        final nextLogical = _addDays(currentOrPrevLogical, 7);
        return (
          logicalDate: nextLogical,
          date: _adjustWeekendPayout(nextLogical, payment.shiftWeekendPayout),
        );
      },
    );

    final periodStart = _addDays(upcoming.logicalDate, -6);
    final periodEnd = upcoming.logicalDate;
    final periodShifts = scopedShifts.where((s) {
      final d = _day(s.date);
      return !d.isBefore(periodStart) && !d.isAfter(today);
    }).toList();

    // Check immediate previous week for an unrecorded payout
    PayoutKind? unrecordedKind;
    int unrecordedMinor = 0;
    DateTime? unrecordedDate;
    DateTime? unrecordedMonth;
    double unrecordedHours = 0.0;
    final prevLogical = _addDays(upcoming.logicalDate, -7);
    final prevPayDate = _adjustWeekendPayout(
      prevLogical,
      payment.shiftWeekendPayout,
    );
    if (prevPayDate.isBefore(today) &&
        !isCandidateClosed((logicalDate: prevLogical, date: prevPayDate))) {
      final prevStart = _addDays(prevLogical, -6);
      final prevShifts = scopedShifts.where((s) {
        final d = _day(s.date);
        return !d.isBefore(prevStart) &&
            !d.isAfter(prevLogical) &&
            !d.isAfter(today);
      }).toList();
      final prevEarnings = calculateShiftEarningsTax(
        prevShifts.fold<int>(0, (sum, s) => sum + s.earningsMinor),
        payment,
      ).netMinor;
      if (prevEarnings > 0) {
        unrecordedKind = PayoutKind.salary;
        unrecordedMinor = prevEarnings;
        unrecordedDate = prevPayDate;
        unrecordedMonth = DateTime(prevPayDate.year, prevPayDate.month, 1);
        unrecordedHours = _totalHours(prevShifts);
      }
    }

    final estimatedNet = calculateShiftEarningsTax(
      periodShifts.fold<int>(0, (sum, s) => sum + s.earningsMinor),
      payment,
    ).netMinor;

    return PayoutStatus(
      nextKind: PayoutKind.salary,
      nextDate: upcoming.date,
      daysLeft: _sameDay(upcoming.date, today)
          ? 0
          : _calendarDaysBetween(today, upcoming.date),
      lastPayout: lastPayout,
      earnedSinceLastPayoutMinor: earnedSinceLastPayoutMinor,
      estimatedNextPayoutMinor: estimatedNet,
      workedHoursInPeriod: workedHoursInPeriod,
      estimatedNextPayoutHours: _totalHours(periodShifts),
      periodStart: periodStart,
      periodEnd: periodEnd,
      periodMonth: DateTime(periodEnd.year, periodEnd.month, 1),
      unrecordedPayoutKind: unrecordedKind,
      unrecordedPayoutAmountMinor: unrecordedMinor,
      unrecordedPayoutDate: unrecordedDate,
      unrecordedPayoutMonth: unrecordedMonth,
      unrecordedPayoutHours: unrecordedHours,
    );
  }

  PayoutStatus _calculateBiweeklyStatus({
    required AppState state,
    required DateTime today,
    required String? workplaceId,
    required PaymentSettings payment,
    required List<Shift> scopedShifts,
    required List<Payout> scopedPayouts,
    required Payout? lastPayout,
    required int earnedSinceLastPayoutMinor,
    required double workedHoursInPeriod,
  }) {
    final scheduleAnchor = _day(
      scheduleForWorkplace(state, workplaceId).anchorDate,
    );
    final DateTime anchor = lastPayout != null
        ? _day(lastPayout.date)
        : scheduleAnchor;

    var k = 1;
    if (today.isAfter(anchor)) {
      final diffDays = _calendarDaysBetween(anchor, today);
      k = (diffDays ~/ 14);
      if (k < 1) k = 1;
    }

    DateTime logicalFor(int step) => _addDays(anchor, step * 14);
    while (_adjustWeekendPayout(
      logicalFor(k),
      payment.shiftWeekendPayout,
    ).isBefore(today)) {
      k++;
    }

    final nextLogical = logicalFor(k);
    final nextDate = _adjustWeekendPayout(
      nextLogical,
      payment.shiftWeekendPayout,
    );
    final prevLogical = logicalFor(k - 1);
    final periodStart = (lastPayout == null && k == 1)
        ? anchor
        : _addDays(prevLogical, 1);
    final periodShifts = scopedShifts.where((s) {
      final d = _day(s.date);
      return !d.isBefore(periodStart) && !d.isAfter(today);
    }).toList();

    PayoutKind? unrecordedKind;
    int unrecordedMinor = 0;
    DateTime? unrecordedDate;
    DateTime? unrecordedMonth;
    double unrecordedHours = 0.0;
    if (k > 1) {
      final missedPayDate = _adjustWeekendPayout(
        prevLogical,
        payment.shiftWeekendPayout,
      );
      final winStart = _addDays(prevLogical, -6);
      final winEnd = _addDays(prevLogical, 6);
      final hasPayout = scopedPayouts.any((p) {
        final pd = _day(p.date);
        return !pd.isBefore(winStart) && !pd.isAfter(winEnd);
      });
      if (missedPayDate.isBefore(today) && !hasPayout) {
        final prevStart = (lastPayout == null && k == 2)
            ? anchor
            : _addDays(logicalFor(k - 2), 1);
        final missedShifts = scopedShifts.where((s) {
          final d = _day(s.date);
          return !d.isBefore(prevStart) &&
              !d.isAfter(prevLogical) &&
              !d.isAfter(today);
        }).toList();
        final missedEarnings = calculateShiftEarningsTax(
          missedShifts.fold<int>(0, (sum, s) => sum + s.earningsMinor),
          payment,
        ).netMinor;
        if (missedEarnings > 0) {
          unrecordedKind = PayoutKind.salary;
          unrecordedMinor = missedEarnings;
          unrecordedDate = missedPayDate;
          unrecordedMonth = DateTime(missedPayDate.year, missedPayDate.month, 1);
          unrecordedHours = _totalHours(missedShifts);
        }
      }
    }

    final estimatedNet = calculateShiftEarningsTax(
      periodShifts.fold<int>(0, (sum, s) => sum + s.earningsMinor),
      payment,
    ).netMinor;

    return PayoutStatus(
      nextKind: PayoutKind.salary,
      nextDate: nextDate,
      daysLeft: _sameDay(nextDate, today)
          ? 0
          : _calendarDaysBetween(today, nextDate),
      lastPayout: lastPayout,
      earnedSinceLastPayoutMinor: earnedSinceLastPayoutMinor,
      estimatedNextPayoutMinor: estimatedNet,
      workedHoursInPeriod: workedHoursInPeriod,
      estimatedNextPayoutHours: _totalHours(periodShifts),
      periodStart: periodStart,
      periodEnd: nextLogical,
      periodMonth: DateTime(nextLogical.year, nextLogical.month, 1),
      unrecordedPayoutKind: unrecordedKind,
      unrecordedPayoutAmountMinor: unrecordedMinor,
      unrecordedPayoutDate: unrecordedDate,
      unrecordedPayoutMonth: unrecordedMonth,
      unrecordedPayoutHours: unrecordedHours,
    );
  }

  PayoutStatus _calculateMonthlyStatus({
    required DateTime today,
    required PaymentSettings payment,
    required List<Shift> scopedShifts,
    required List<Payout> scopedPayouts,
    required Payout? lastPayout,
    required int earnedSinceLastPayoutMinor,
    required double workedHoursInPeriod,
  }) {
    final candidates = <({DateTime logicalDate, DateTime date})>[];
    for (var mo = -1; mo <= 2; mo++) {
      final m = DateTime(today.year, today.month + mo, 1);
      final logical = _resolveDate(m.year, m.month, payment.salaryDay);
      candidates.add((
        logicalDate: logical,
        date: _adjustWeekendPayout(logical, payment.shiftWeekendPayout),
      ));
    }
    candidates.sort((a, b) => a.date.compareTo(b.date));

    bool isCandidateClosed(({DateTime logicalDate, DateTime date}) c) {
      final candidateMonth = DateTime(
        c.logicalDate.year,
        c.logicalDate.month,
        1,
      );
      return scopedPayouts.any((p) {
        if (p.kind != PayoutKind.salary) return false;
        final explicitMonth = _parsePeriodMonthIso(p.periodMonthIso);
        if (explicitMonth != null) {
          return explicitMonth.year == candidateMonth.year &&
              explicitMonth.month == candidateMonth.month;
        }
        if (_sameDay(p.date, c.date) || _sameDay(p.date, c.logicalDate)) {
          return true;
        }
        return p.date.year == c.logicalDate.year &&
            p.date.month == c.logicalDate.month;
      });
    }

    final upcoming = candidates.firstWhere(
      (c) => !c.date.isBefore(today) && !isCandidateClosed(c),
      orElse: () {
        final fallbackLogical = _resolveDate(
          today.year,
          today.month + 1,
          payment.salaryDay,
        );
        return (
          logicalDate: fallbackLogical,
          date: _adjustWeekendPayout(
            fallbackLogical,
            payment.shiftWeekendPayout,
          ),
        );
      },
    );

    final prevLogical = _resolveDate(
      upcoming.logicalDate.year,
      upcoming.logicalDate.month - 1,
      payment.salaryDay,
    );
    final prevPayDate = _adjustWeekendPayout(
      prevLogical,
      payment.shiftWeekendPayout,
    );
    final cycleStart = _addDays(prevLogical, 1);
    final prevMonth = DateTime(prevLogical.year, prevLogical.month, 1);
    final lastPayoutCoversPrev = lastPayout != null &&
        _payoutAccrualMonth(lastPayout, payment).year == prevMonth.year &&
        _payoutAccrualMonth(lastPayout, payment).month == prevMonth.month;
    final periodShifts = scopedShifts.where((s) {
      final d = _day(s.date);
      if (d.isAfter(today)) return false;
      if (lastPayout != null) {
        if (lastPayoutCoversPrev && !prevLogical.isAfter(lastPayout.date)) {
          return !d.isBefore(cycleStart);
        }
        return d.isAfter(_day(lastPayout.date));
      }
      return !d.isBefore(cycleStart);
    }).toList();

    PayoutKind? unrecordedKind;
    int unrecordedMinor = 0;
    DateTime? unrecordedDate;
    DateTime? unrecordedMonth;
    double unrecordedHours = 0.0;
    if (prevPayDate.isBefore(today) &&
        !isCandidateClosed((logicalDate: prevLogical, date: prevPayDate))) {
      final prevPrevLogical = _resolveDate(
        prevLogical.year,
        prevLogical.month - 1,
        payment.salaryDay,
      );
      final prevStart = _addDays(prevPrevLogical, 1);
      final prevShifts = scopedShifts.where((s) {
        final d = _day(s.date);
        if (d.isBefore(prevStart) || d.isAfter(prevLogical) || d.isAfter(today)) {
          return false;
        }
        if (lastPayout != null && !d.isAfter(_day(lastPayout.date))) {
          return false;
        }
        return true;
      }).toList();
      final prevEarnings = calculateShiftEarningsTax(
        prevShifts.fold<int>(0, (sum, s) => sum + s.earningsMinor),
        payment,
      ).netMinor;
      if (prevEarnings > 0) {
        unrecordedKind = PayoutKind.salary;
        unrecordedMinor = prevEarnings;
        unrecordedDate = prevPayDate;
        unrecordedMonth = DateTime(prevLogical.year, prevLogical.month, 1);
        unrecordedHours = _totalHours(prevShifts);
      }
    }

    final periodMonth = DateTime(
      upcoming.logicalDate.year,
      upcoming.logicalDate.month,
      1,
    );
    final estimatedNet = calculateShiftEarningsTax(
      periodShifts.fold<int>(0, (sum, s) => sum + s.earningsMinor),
      payment,
    ).netMinor;

    return PayoutStatus(
      nextKind: PayoutKind.salary,
      nextDate: upcoming.date,
      daysLeft: _sameDay(upcoming.date, today)
          ? 0
          : _calendarDaysBetween(today, upcoming.date),
      lastPayout: lastPayout,
      earnedSinceLastPayoutMinor: earnedSinceLastPayoutMinor,
      estimatedNextPayoutMinor: estimatedNet,
      workedHoursInPeriod: workedHoursInPeriod,
      estimatedNextPayoutHours: _totalHours(periodShifts),
      periodStart: cycleStart,
      periodEnd: upcoming.logicalDate,
      periodMonth: periodMonth,
      unrecordedPayoutKind: unrecordedKind,
      unrecordedPayoutAmountMinor: unrecordedMinor,
      unrecordedPayoutDate: unrecordedDate,
      unrecordedPayoutMonth: unrecordedMonth,
      unrecordedPayoutHours: unrecordedHours,
    );
  }

  ({int amountMinor, double hours}) _calculateAdvanceForShifts({
    required List<Shift> shifts,
    required PaymentSettings payment,
  }) {
    switch (payment.advanceMode) {
      case AdvanceCalculationMode.percent:
        final monthEarningsRaw = shifts.fold<int>(
          0,
          (sum, shift) => sum + shift.earningsMinor,
        );
        final monthEarnings = calculateShiftEarningsTax(
          monthEarningsRaw,
          payment,
        ).netMinor;
        final advanceShare = payment.advancePercent.clamp(0, 100) / 100.0;
        return (
          amountMinor: (monthEarnings * advanceShare).round(),
          hours: _totalHours(shifts) * advanceShare,
        );

      case AdvanceCalculationMode.shiftsWorked:
      case AdvanceCalculationMode.hourly:
        final shiftsInPeriod = shifts.where((s) {
          return s.date.day <= payment.advanceDay;
        }).toList();
        final earnedInPeriod = calculateShiftEarningsTax(
          shiftsInPeriod.fold<int>(0, (sum, shift) => sum + shift.earningsMinor),
          payment,
        ).netMinor;
        return (
          amountMinor: earnedInPeriod,
          hours: _totalHours(shiftsInPeriod),
        );

      case AdvanceCalculationMode.fixedAmount:
        final totalEarnings = calculateShiftEarningsTax(
          shifts.fold<int>(0, (sum, shift) => sum + shift.earningsMinor),
          payment,
        ).netMinor;
        final ratio = totalEarnings > 0
            ? (payment.fixedAdvanceMinor / totalEarnings).clamp(0.0, 1.0)
            : 0.0;
        return (
          amountMinor: payment.fixedAdvanceMinor,
          hours: _totalHours(shifts) * ratio,
        );
    }
  }

  DateTime _candidateAccrualMonth(
    DateTime date,
    PayoutKind kind,
    PaymentSettings payment,
  ) {
    final d = _day(date);
    if (payment.payoutCycle != PayoutCycle.twiceMonthly) {
      return DateTime(d.year, d.month, 1);
    }
    if (kind == PayoutKind.advance) {
      return advanceAccrualMonth(
        d,
        advanceDay: payment.advanceDay,
        salaryDay: payment.salaryDay,
      );
    }
    final isLateMonthAdvance = isLateAdvanceCycle(payment);
    if (isLateMonthAdvance) {
      return DateTime(d.year, d.month - 1, 1);
    }
    return DateTime(d.year, d.month, 1);
  }

  int totalExpensesMinor(
    AppState state,
    DateTime month, {
    String? workplaceId,
  }) {
    return state.expenses
        .where((e) {
          if (workplaceId != null && e.workplaceId != workplaceId) return false;
          return e.date.year == month.year && e.date.month == month.month;
        })
        .fold<int>(
          0,
          (sum, e) => sum + (e.amountMinor < 0 ? 0 : e.amountMinor),
        );
  }

  Map<int, WeekdayStats> weekdayBreakdown(
    AppState state, {
    DateTime? from,
    DateTime? now,
    String? workplaceId,
  }) {
    final today = _day(now ?? DateTime.now());
    final fromDay = from == null ? null : _day(from);
    final grouped = <int, List<Shift>>{};
    for (final s in visibleShifts(state, workplaceId: workplaceId)) {
      if (!s.kind.isWorking) continue;
      final shiftDay = _day(s.date);
      if (shiftDay.isAfter(today)) continue;
      if (fromDay != null && shiftDay.isBefore(fromDay)) continue;
      grouped.putIfAbsent(s.date.weekday, () => []).add(s);
    }
    final result = <int, WeekdayStats>{};
    for (var day = DateTime.monday; day <= DateTime.sunday; day++) {
      final list = grouped[day] ?? const [];
      if (list.isEmpty) continue;
      final totalEarn = list.fold<int>(0, (sum, e) => sum + e.earningsMinor);
      final totalRev = list.fold<int>(0, (sum, e) => sum + e.revenueMinor);
      final totalHrs = list.fold<double>(0, (sum, e) => sum + e.durationHours);
      result[day] = WeekdayStats(
        weekday: day,
        shiftsCount: list.length,
        totalHours: totalHrs,
        totalEarningsMinor: totalEarn,
        averageEarningsMinor: (totalEarn / list.length).round(),
        averageRevenueMinor: (totalRev / list.length).round(),
      );
    }
    return result;
  }

  List<ColleagueStats> colleagueBreakdown(
    AppState state, {
    DateTime? from,
    DateTime? now,
    String? workplaceId,
  }) {
    final today = _day(now ?? DateTime.now());
    final fromDay = from == null ? null : _day(from);
    final scoped = visibleShifts(state, workplaceId: workplaceId);
    final result = <ColleagueStats>[];
    for (final colleague in state.colleagues) {
      final list = scoped.where((s) {
        if (!s.kind.isWorking) return false;
        final shiftDay = _day(s.date);
        if (shiftDay.isAfter(today)) return false;
        if (fromDay != null && shiftDay.isBefore(fromDay)) return false;
        return s.colleagueIds.contains(colleague.id);
      }).toList();
      if (list.isEmpty) continue;
      final totalEarn = list.fold<int>(0, (sum, e) => sum + e.earningsMinor);
      final totalRev = list.fold<int>(0, (sum, e) => sum + e.revenueMinor);
      result.add(
        ColleagueStats(
          colleague: colleague,
          shiftsCount: list.length,
          averageRevenueMinor: (totalRev / list.length).round(),
          averageEarningsMinor: (totalEarn / list.length).round(),
        ),
      );
    }
    result.sort((a, b) => b.averageRevenueMinor.compareTo(a.averageRevenueMinor));
    return result;
  }

  DateTime _day(DateTime value) => DateTime(value.year, value.month, value.day);

  int _calendarDaysBetween(DateTime from, DateTime to) {
    final fromOrdinal =
        DateTime.utc(from.year, from.month, from.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
    final toOrdinal =
        DateTime.utc(to.year, to.month, to.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
    return toOrdinal - fromOrdinal;
  }

  DateTime advanceAccrualMonth(
    DateTime payoutDate, {
    required int advanceDay,
    required int salaryDay,
  }) {
    final date = _day(payoutDate);
    if (advanceDay > salaryDay && date.day <= salaryDay) {
      return DateTime(date.year, date.month - 1, 1);
    }
    return DateTime(date.year, date.month, 1);
  }
}
