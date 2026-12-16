import 'dart:convert';

import 'package:aperture_grafik/domain/finance_service.dart';
import 'package:aperture_grafik/domain/models.dart';
import 'package:aperture_grafik/domain/report_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const finance = FinanceService();
  const reports = ReportService(finance: finance);

  group('Schema migration & legacy AppDesignStyle', () {
    test('schemaVersion 1 backup loads cleanly and saves as version 2', () {
      final legacy = <String, dynamic>{
        'schemaVersion': 1,
        'settings': {
          'language': 'russian',
          'currency': 'rub',
          'themeMode': 'standard',
          'onboardingComplete': true,
          'notificationsEnabled': true,
          'designStyle': 'glass',
        },
        'schedule': {
          'type': 'twoTwo',
          'anchorDate': '2026-10-01T00:00:00.000',
          'weekdays': [1, 2, 3, 4, 5],
          'start': {'hour': 9, 'minute': 0},
          'end': {'hour': 21, 'minute': 0},
        },
        'payment': {
          'dailyRateMinor': 300000,
          'revenuePercent': 5,
          'advanceDay': 30,
          'salaryDay': 15,
        },
        'colleagues': const [],
        'shifts': const [],
        'payouts': const [],
      };

      final restored = AppState.fromJson(legacy);
      expect(restored.settings.designStyle, AppDesignStyle.liquidGlass);
      expect(restored.settings.privacyHidden, isFalse);
      expect(restored.settings.appLockEnabled, isFalse);
      expect(restored.settings.featureModules.reportsAndTaxEnabled, isTrue);
      expect(restored.settings.featureModules.goalsEnabled, isTrue);
      expect(restored.settings.featureModules.multiWorkplaceEnabled, isTrue);
      expect(
        restored.settings.featureModules.absencesAndOvertimeEnabled,
        isTrue,
      );
      expect(
        restored.settings.featureModules.securityAndPrivacyEnabled,
        isTrue,
      );
      expect(restored.workplaces, isEmpty);
      expect(restored.goals, isEmpty);

      final reencoded = restored.toJson();
      expect(reencoded['schemaVersion'], 4);
      expect(reencoded['workplaces'], isA<List>());
      expect(reencoded['goals'], isA<List>());
      expect(reencoded['expenses'], isA<List>());
      expect(reencoded['recurringExpenses'], isA<List>());
    });

    test('parseAppDesignStyle maps all legacy and unknown names safely', () {
      expect(parseAppDesignStyle('none'), AppDesignStyle.swiss);
      expect(parseAppDesignStyle('minimal'), AppDesignStyle.swiss);
      expect(parseAppDesignStyle('editorial'), AppDesignStyle.swiss);
      expect(parseAppDesignStyle('glass'), AppDesignStyle.liquidGlass);
      expect(parseAppDesignStyle('aurora'), AppDesignStyle.liquidGlass);
      expect(parseAppDesignStyle('neomorphic'), AppDesignStyle.neumorphism);
      expect(parseAppDesignStyle('neon'), AppDesignStyle.neobrutalism);
      expect(parseAppDesignStyle('claymorphism'), AppDesignStyle.claymorphism);
      expect(parseAppDesignStyle('skeuomorphism'), AppDesignStyle.skeuomorphism);
      expect(parseAppDesignStyle('unknown_future'), AppDesignStyle.swiss);
      expect(parseAppDesignStyle(null), AppDesignStyle.swiss);
    });
  });

  group('TaxBreakdown', () {
    test('calculates tax for none, ndfl13, selfEmployed4, selfEmployed6, custom', () {
      const base = PaymentSettings(
        dailyRateMinor: 300000,
        revenuePercent: 0,
        advanceDay: 30,
        salaryDay: 15,
        pricesAreNet: false,
      );

      final none = finance.calculateTax(100000, base.copyWith(taxMode: TaxMode.none));
      expect(none.grossMinor, 100000);
      expect(none.taxMinor, 0);
      expect(none.netMinor, 100000);

      final ndfl = finance.calculateTax(100000, base.copyWith(taxMode: TaxMode.ndfl13));
      expect(ndfl.grossMinor, 100000);
      expect(ndfl.taxMinor, 13000);
      expect(ndfl.netMinor, 87000);

      final se4 = finance.calculateTax(
        100000,
        base.copyWith(taxMode: TaxMode.selfEmployed4),
      );
      expect(se4.taxMinor, 4000);
      expect(se4.netMinor, 96000);

      final se6 = finance.calculateTax(
        100000,
        base.copyWith(taxMode: TaxMode.selfEmployed6),
      );
      expect(se6.taxMinor, 6000);
      expect(se6.netMinor, 94000);

      final custom = finance.calculateTax(
        100000,
        base.copyWith(taxMode: TaxMode.custom, taxPercent: 10),
      );
      expect(custom.taxMinor, 10000);
      expect(custom.netMinor, 90000);
    });

    test('grosses up when pricesAreNet is true', () {
      const payment = PaymentSettings(
        dailyRateMinor: 300000,
        revenuePercent: 0,
        advanceDay: 30,
        salaryDay: 15,
        taxMode: TaxMode.ndfl13,
        pricesAreNet: true,
      );
      final breakdown = finance.calculateTax(87000, payment);
      expect(breakdown.netMinor, 87000);
      expect(breakdown.grossMinor, 100000);
      expect(breakdown.taxMinor, 13000);
    });
  });

  group('Breaks, multipliers, tips/bonus/penalty & absences', () {
    test('Shift.durationHours subtracts breakMinutes and clamps at 0', () {
      final date = DateTime(2026, 10, 10);
      final s = _shift(
        id: 'b1',
        date: date,
        hours: 10,
        breakMinutes: 90,
      );
      expect(s.durationHours, closeTo(8.5, 0.001));

      final overBreak = s.copyWith(breakMinutes: 700);
      expect(overBreak.durationHours, 0.0);
    });

    test('applies overtimeMultiplier, holidayMultiplier, rateMultiplier and nightBonusPercent', () {
      const hourlyPayment = PaymentSettings(
        dailyRateMinor: 0,
        hourlyRateMinor: 10000, // 100 RUB/h
        revenuePercent: 0,
        advanceDay: 30,
        salaryDay: 15,
        salaryMode: SalaryCalculationMode.hourly,
        trackRevenue: false,
        overtimeThresholdHours: 8,
        overtimeMultiplier: 1.5,
        holidayMultiplier: 2.0,
        nightBonusPercent: 20,
      );

      // 8h * 100 + 2h * 150 = 1100 RUB (110000 minor)
      expect(
        finance.earnings(
          revenueMinor: 0,
          payment: hourlyPayment,
          workedHours: 10,
        ),
        110000,
      );

      // Holiday doubles base rate: 8h * 100 * 2 = 160000
      expect(
        finance.earnings(
          revenueMinor: 0,
          payment: hourlyPayment,
          workedHours: 8,
          isHoliday: true,
        ),
        160000,
      );

      // Explicit rateMultiplier overrides holidayMultiplier: 8h * 100 * 1.25 = 100000
      expect(
        finance.earnings(
          revenueMinor: 0,
          payment: hourlyPayment,
          workedHours: 8,
          isHoliday: true,
          rateMultiplier: 1.25,
        ),
        100000,
      );

      // Night bonus +20%: 8h * 100 * 1.2 = 96000
      expect(
        finance.earnings(
          revenueMinor: 0,
          payment: hourlyPayment,
          workedHours: 8,
          isNightShift: true,
        ),
        96000,
      );
    });

    test('adds tips and bonus, subtracts penalty, and clamps floor at 0', () {
      const payment = PaymentSettings(
        dailyRateMinor: 200000,
        revenuePercent: 0,
        advanceDay: 30,
        salaryDay: 15,
        trackRevenue: false,
      );

      expect(
        finance.earnings(
          revenueMinor: 0,
          payment: payment,
          tipsMinor: 50000,
          bonusMinor: 30000,
          penaltyMinor: 20000,
        ),
        260000,
      );

      expect(
        finance.earnings(
          revenueMinor: 0,
          payment: payment,
          penaltyMinor: 500000,
        ),
        0,
      );
    });

    test('non-working ShiftKind produces 0 base pay and is excluded from worked hours', () {
      const payment = PaymentSettings(
        dailyRateMinor: 300000,
        revenuePercent: 10,
        advanceDay: 30,
        salaryDay: 15,
      );

      for (final kind in const [
        ShiftKind.sickLeave,
        ShiftKind.vacation,
        ShiftKind.dayOff,
        ShiftKind.swap,
        ShiftKind.missed,
      ]) {
        expect(kind.isWorking, isFalse);
        expect(
          finance.earnings(
            revenueMinor: 1000000,
            payment: payment,
            kind: kind,
            workedHours: 12,
          ),
          0,
        );
      }

      final state = AppState.initial().copyWith(
        payment: payment,
        shifts: [
          _shift(
            id: 'work',
            date: DateTime(2026, 10, 5),
            hours: 8,
            earningsMinor: 300000,
            kind: ShiftKind.scheduled,
          ),
          _shift(
            id: 'sick',
            date: DateTime(2026, 10, 6),
            hours: 8,
            earningsMinor: 0,
            kind: ShiftKind.sickLeave,
          ),
        ],
      );
      final status = finance.calculatePayoutStatus(
        state: state,
        now: DateTime(2026, 10, 10),
      );
      expect(status.workedHoursInPeriod, closeTo(8.0, 0.001));
    });
  });

  group('GoalProgress', () {
    test('calculates saved, remaining, percent and neededPerShiftMinor', () {
      final schedule = Schedule(
        type: ScheduleType.weekdays,
        anchorDate: DateTime(2026, 10, 1),
        weekdays: const {
          DateTime.monday,
          DateTime.tuesday,
          DateTime.wednesday,
          DateTime.thursday,
          DateTime.friday,
        },
        start: const WorkTime(9, 0),
        end: const WorkTime(17, 0),
      );
      final goal = FinancialGoal(
        id: 'g1',
        title: 'Vacation',
        targetMinor: 1000000,
        deadline: DateTime(2026, 10, 16), // Fri
        createdAt: DateTime(2026, 10, 1),
      );
      final state = AppState.initial().copyWith(
        schedule: schedule,
        shifts: [
          _shift(
            id: 's1',
            date: DateTime(2026, 10, 5),
            hours: 8,
            earningsMinor: 200000,
          ),
          _shift(
            id: 's2',
            date: DateTime(2026, 10, 7),
            hours: 8,
            earningsMinor: 200000,
          ),
        ],
        goals: [goal],
      );

      final progress = finance.calculateGoalProgress(
        goal,
        state,
        DateTime(2026, 10, 12), // Mon -> Tue, Wed, Thu, Fri = 4 shifts left
      );
      expect(progress.savedMinor, 400000);
      expect(progress.remainingMinor, 600000);
      expect(progress.percent, closeTo(0.4, 0.001));
      expect(progress.remainingShifts, 4);
      expect(progress.neededPerShiftMinor, 150000);
      expect(progress.isCompleted, isFalse);
    });
  });

  group('ReportService', () {
    test('buildCsv outputs UTF-8 BOM, shifts, payouts and summary', () {
      final state = AppState.initial().copyWith(
        payment: const PaymentSettings(
          dailyRateMinor: 300000,
          revenuePercent: 0,
          advanceDay: 30,
          salaryDay: 15,
          taxMode: TaxMode.ndfl13,
          pricesAreNet: false,
        ),
        shifts: [
          _shift(
            id: 'r1',
            date: DateTime(2026, 10, 3),
            hours: 10,
            earningsMinor: 300000,
            breakMinutes: 60,
          ),
        ],
        payouts: [
          Payout(
            id: 'p1',
            date: DateTime(2026, 10, 30),
            kind: PayoutKind.advance,
            amountMinor: 100000,
            comment: 'First part',
            createdAt: DateTime(2026, 10, 30),
            updatedAt: DateTime(2026, 10, 30),
          ),
        ],
      );

      final csvRu = reports.buildCsv(
        state,
        DateTime(2026, 10, 1),
        isRussian: true,
      );
      expect(csvRu.startsWith('\uFEFF'), isTrue);
      expect(csvRu, contains('Смена'));
      expect(csvRu, contains('Выплата'));
      expect(csvRu, contains('9.00'));
      expect(csvRu, contains('3000.00'));
      expect(csvRu, contains('390.00')); // 13% tax

      final csvEn = reports.buildCsv(
        state,
        DateTime(2026, 10, 1),
        isRussian: false,
      );
      expect(csvEn.startsWith('\uFEFF'), isTrue);
      expect(csvEn, contains('Shift'));
      expect(csvEn, contains('Payout'));
      expect(csvEn, contains('Summary'));
    });

    test('buildPdfPayslip generates non-empty valid %PDF bytes', () async {
      final state = AppState.initial().copyWith(
        shifts: [
          _shift(
            id: 'pdf1',
            date: DateTime(2026, 10, 5),
            hours: 8,
            earningsMinor: 250000,
          ),
        ],
        payouts: [
          Payout(
            id: 'pdf-p1',
            date: DateTime(2026, 10, 20),
            kind: PayoutKind.advance,
            amountMinor: 100000,
            comment: 'Advance',
            createdAt: DateTime(2026, 10, 20),
            updatedAt: DateTime(2026, 10, 20),
          ),
        ],
      );

      final bytes = await reports.buildPdfPayslip(
        state,
        DateTime(2026, 10, 1),
        isRussian: true,
      );
      expect(bytes, isNotEmpty);
      final header = ascii.decode(bytes.sublist(0, 4), allowInvalid: true);
      expect(header, '%PDF');
    });

    test('summarizeMonth calculates advance and salary breakdown including late advance', () {
      final now = DateTime(2026, 11, 20);
      final state = AppState.initial().copyWith(
        payment: PaymentSettings(
          dailyRateMinor: 300000,
          revenuePercent: 0,
          trackRevenue: false,
          advanceDay: 30,
          salaryDay: 15,
          advanceMode: AdvanceCalculationMode.percent,
          advancePercent: 40,
        ),
        shifts: [
          _shift(
            id: 's1',
            date: DateTime(2026, 11, 5),
            hours: 8,
            earningsMinor: 500000,
          ),
          _shift(
            id: 's2',
            date: DateTime(2026, 11, 18),
            hours: 8,
            earningsMinor: 500000,
          ),
        ],
        payouts: [
          Payout(
            id: 'p_adv',
            date: DateTime(2026, 12, 2), // поздний аванс за ноябрь
            kind: PayoutKind.advance,
            amountMinor: 350000,
            comment: 'Late advance',
            createdAt: now,
            updatedAt: now,
          ),
        ],
      );

      final summary = reports.summarizeMonth(state, DateTime(2026, 11, 1));
      expect(summary.grossMinor, 1000000);
      expect(summary.estimatedAdvanceMinor, 400000);
      expect(summary.advancePaidMinor, 350000);
      expect(summary.advanceDueMinor, 50000);
      expect(summary.estimatedSalaryMinor, 650000);
      expect(summary.salaryPaidMinor, 0);
      expect(summary.salaryDueMinor, 650000);
      expect(summary.totalPaidMinor, 350000);
      expect(summary.totalDueMinor, 650000);

      final ruText = reports.buildTextSummary(
        state,
        DateTime(2026, 11, 1),
        isRussian: true,
      );
      expect(ruText, contains('Расчётный аванс'));
      expect(ruText, contains('Расчётная зарплата'));

      final enText = reports.buildTextSummary(
        state,
        DateTime(2026, 11, 1),
        isRussian: false,
      );
      expect(enText, contains('Estimated advance'));
      expect(enText, contains('Estimated salary'));
    });
  });
}

Shift _shift({
  required String id,
  required DateTime date,
  required int hours,
  int breakMinutes = 0,
  int earningsMinor = 0,
  ShiftKind kind = ShiftKind.scheduled,
}) => Shift(
  id: id,
  date: date,
  kind: kind,
  actualStart: date.add(const Duration(hours: 9)),
  actualEnd: date.add(Duration(hours: 9 + hours)),
  colleagueIds: const [],
  revenueMinor: 0,
  earningsMinor: earningsMinor,
  comment: '',
  createdAt: date,
  updatedAt: date,
  breakMinutes: breakMinutes,
);
