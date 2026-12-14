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

    int baseRate;
    switch (payment.salaryMode) {
      case SalaryCalculationMode.hourly:
        final threshold = payment.overtimeThresholdHours;
        if (threshold != null && threshold > 0 && hours > threshold) {
          baseRate = (threshold * effectiveHourlyRate +
                  (hours - threshold) *
                      effectiveHourlyRate *
                      payment.overtimeMultiplier)
              .round();
        } else {
          baseRate = (hours * effectiveHourlyRate).round();
        }
        break;
      case SalaryCalculationMode.combined:
        final threshold = payment.overtimeThresholdHours;
        final hourlyPart =
            (threshold != null && threshold > 0 && hours > threshold)
                ? (threshold * effectiveHourlyRate +
                        (hours - threshold) *
                            effectiveHourlyRate *
                            payment.overtimeMultiplier)
                    .round()
                : (hours * effectiveHourlyRate).round();
        baseRate = effectiveDailyRate + hourlyPart;
        break;
      case SalaryCalculationMode.daily:
        baseRate = effectiveDailyRate;
        break;
    }

    final double multiplier = rateMultiplier != null && rateMultiplier > 0
        ? rateMultiplier
        : (isHoliday ? payment.holidayMultiplier : 1.0);
    if (multiplier != 1.0) {
      baseRate = (baseRate * multiplier).round();
    }
    if (isNightShift && payment.nightBonusPercent > 0) {
      baseRate = (baseRate * (1.0 + payment.nightBonusPercent / 100.0)).round();
    }

    final int revenuePart;
    if (!payment.trackRevenue) {
      revenuePart = 0;
    } else {
      final percent = customRevenuePercent ?? payment.revenuePercent;
      revenuePart = (effectiveRevenueMinor * percent / 100).round();
    }

    final total = baseRate + revenuePart + cleanTips + cleanBonus - cleanPenalty;
    return total < 0 ? 0 : total;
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

  GoalProgress calculateGoalProgress(
    FinancialGoal goal,
    AppState state,
    DateTime now,
  ) {
    final today = _day(now);
    final deadline = _day(goal.deadline);
    final created = _day(goal.createdAt);
    final startDate = created.isAfter(today) ? today : created;

    final savedMinor = state.shifts
        .where((s) {
          if (goal.workplaceId != null && s.workplaceId != goal.workplaceId) {
            return false;
          }
          final d = _day(s.date);
          return !d.isBefore(startDate) &&
              !d.isAfter(today) &&
              !d.isAfter(deadline);
        })
        .fold<int>(0, (sum, s) => sum + s.earningsMinor);

    final target = goal.targetMinor < 0 ? 0 : goal.targetMinor;
    final remaining = (target - savedMinor).clamp(0, target);
    final double percent = target > 0
        ? (savedMinor / target).clamp(0.0, 1.0)
        : 1.0;

    final schedule = scheduleForWorkplace(state, goal.workplaceId);
    const scheduleService = ScheduleService();
    var remainingShifts = 0;
    if (!deadline.isBefore(today)) {
      var cursor = today.add(const Duration(days: 1));
      while (!cursor.isAfter(deadline)) {
        if (scheduleService.isWorkDay(schedule, cursor)) {
          remainingShifts++;
        }
        cursor = cursor.add(const Duration(days: 1));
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

  DateTime _resolveDate(int year, int month, int targetDay) {
    final maxDay = DateTime(year, month + 1, 0).day;
    final clampedDay = targetDay > maxDay
        ? maxDay
        : (targetDay < 1 ? 1 : targetDay);
    return DateTime(year, month, clampedDay);
  }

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
    final scopedShifts = workplaceId == null
        ? state.shifts
        : state.shifts.where((s) => s.workplaceId == workplaceId).toList();
    final scopedPayouts = workplaceId == null
        ? state.payouts
        : state.payouts.where((p) => p.workplaceId == workplaceId).toList();

    // Кандидаты на выплату: -1..+2 месяца
    final candidates = <({DateTime date, PayoutKind kind})>[];
    for (int mo = -1; mo <= 2; mo++) {
      final m = DateTime(today.year, today.month + mo, 1);
      candidates.add((
        date: _resolveDate(m.year, m.month, payment.advanceDay),
        kind: PayoutKind.advance,
      ));
      candidates.add((
        date: _resolveDate(m.year, m.month, payment.salaryDay),
        kind: PayoutKind.salary,
      ));
    }
    candidates.sort((a, b) => a.date.compareTo(b.date));

    // Первая выплата >= сегодня, ещё не закрытая записью за тот же расчётный месяц
    final upcoming = candidates.firstWhere(
      (c) {
        if (c.date.isBefore(today)) return false;
        final candidateMonth = _candidateAccrualMonth(c.date, c.kind, payment);
        return !scopedPayouts.any((p) {
          if (p.kind != c.kind) return false;
          if (_sameDay(p.date, c.date)) return true;
          final payoutMonth = _candidateAccrualMonth(p.date, p.kind, payment);
          return payoutMonth.year == candidateMonth.year &&
              payoutMonth.month == candidateMonth.month;
        });
      },
      orElse: () => (
        date: _resolveDate(today.year, today.month + 1, payment.salaryDay),
        kind: PayoutKind.salary,
      ),
    );

    final nextKind = upcoming.kind;
    final nextDate = upcoming.date;
    final isOverdue = nextDate.isBefore(today);
    final daysLeft = _sameDay(nextDate, today)
        ? 0
        : _calendarDaysBetween(today, nextDate);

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
    final DateTime baselineDate;
    if (lastPayout != null) {
      baselineDate = DateTime(
        lastPayout.date.year,
        lastPayout.date.month,
        lastPayout.date.day,
      );
    } else {
      baselineDate = DateTime(today.year, today.month, 1);
    }

    final shiftsSince = scopedShifts.where((s) {
      final d = _day(s.date);
      // A payout recorded for the same day must not discard that day's shift.
      return !d.isBefore(baselineDate);
    }).toList();

    final earnedSinceLastPayoutMinor = shiftsSince.fold<int>(
      0,
      (sum, s) => sum + s.earningsMinor,
    );
    final workedHoursInPeriod = _totalHours(shiftsSince);

    // Аванс относится к календарному месяцу начисления. Если его внесли
    // с задержкой в первые дни следующего месяца, привязываем его к прошлому.
    final isLateMonthAdvance = payment.advanceDay > payment.salaryDay;
    final advanceMonth = advanceAccrualMonth(
      nextDate,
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
      nextDate.year,
      nextDate.month - (isLateMonthAdvance ? 1 : 0),
      1,
    );
    final salaryMonthShifts = scopedShifts.where((shift) {
      final d = _day(shift.date);
      return d.year == salaryMonth.year &&
          d.month == salaryMonth.month &&
          !d.isAfter(today);
    }).toList();
    final salaryMonthEarnings = salaryMonthShifts.fold<int>(
      0,
      (sum, shift) => sum + shift.earningsMinor,
    );
    final salaryMonthHours = _totalHours(salaryMonthShifts);
    final advancesInSalaryMonth = scopedPayouts
        .where((payout) {
          if (payout.kind != PayoutKind.advance) return false;
          final accrual = advanceAccrualMonth(
            payout.date,
            advanceDay: payment.advanceDay,
            salaryDay: payment.salaryDay,
          );
          return accrual.year == salaryMonth.year &&
              accrual.month == salaryMonth.month;
        })
        .fold<int>(0, (sum, payout) => sum + payout.amountMinor);
    final salaryRemaining = salaryMonthEarnings - advancesInSalaryMonth;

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
      final resolvedPrevSalaryDate = isLateMonthAdvance
          ? _resolveDate(
              advanceMonth.year,
              advanceMonth.month,
              payment.salaryDay,
            )
          : _resolveDate(prevMonth.year, prevMonth.month, payment.salaryDay);
      final hasRecordedSalaryForPrevMonth = scopedPayouts.any((payout) {
        if (payout.kind != PayoutKind.salary) return false;
        final accrual = _candidateAccrualMonth(
          payout.date,
          PayoutKind.salary,
          payment,
        );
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
        final prevMonthEarnings = prevMonthShifts.fold<int>(
          0,
          (sum, shift) => sum + shift.earningsMinor,
        );
        final prevMonthAdvances = scopedPayouts
            .where((payout) {
              if (payout.kind != PayoutKind.advance) return false;
              final accrual = advanceAccrualMonth(
                payout.date,
                advanceDay: payment.advanceDay,
                salaryDay: payment.salaryDay,
              );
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
        final accrual = advanceAccrualMonth(
          payout.date,
          advanceDay: payment.advanceDay,
          salaryDay: payment.salaryDay,
        );
        return accrual.year == salaryMonth.year &&
            accrual.month == salaryMonth.month;
      });
      final resolvedAdvanceDate = _resolveDate(
        salaryMonth.year,
        salaryMonth.month,
        payment.advanceDay,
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

  ({int amountMinor, double hours}) _calculateAdvanceForShifts({
    required List<Shift> shifts,
    required PaymentSettings payment,
  }) {
    switch (payment.advanceMode) {
      case AdvanceCalculationMode.percent:
        final monthEarnings = shifts.fold<int>(
          0,
          (sum, shift) => sum + shift.earningsMinor,
        );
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
        return (
          amountMinor: shiftsInPeriod.fold<int>(
            0,
            (sum, shift) => sum + shift.earningsMinor,
          ),
          hours: _totalHours(shiftsInPeriod),
        );

      case AdvanceCalculationMode.fixedAmount:
        final totalEarnings = shifts.fold<int>(
          0,
          (sum, shift) => sum + shift.earningsMinor,
        );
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
    if (kind == PayoutKind.advance) {
      return advanceAccrualMonth(
        d,
        advanceDay: payment.advanceDay,
        salaryDay: payment.salaryDay,
      );
    }
    final isLateMonthAdvance = payment.advanceDay > payment.salaryDay;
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
        .fold<int>(0, (sum, e) => sum + e.amountMinor);
  }

  Map<int, WeekdayStats> weekdayBreakdown(
    AppState state, {
    DateTime? from,
    String? workplaceId,
  }) {
    final grouped = <int, List<Shift>>{};
    for (final s in state.shifts) {
      if (!s.kind.isWorking) continue;
      if (workplaceId != null && s.workplaceId != workplaceId) continue;
      if (from != null &&
          s.date.isBefore(DateTime(from.year, from.month, from.day))) {
        continue;
      }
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
    String? workplaceId,
  }) {
    final result = <ColleagueStats>[];
    for (final colleague in state.colleagues) {
      final list = state.shifts.where((s) {
        if (!s.kind.isWorking) return false;
        if (workplaceId != null && s.workplaceId != workplaceId) return false;
        if (from != null &&
            s.date.isBefore(DateTime(from.year, from.month, from.day))) {
          return false;
        }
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
