import 'package:aperture_grafik/domain/finance_service.dart';
import 'package:aperture_grafik/domain/models.dart';
import 'package:aperture_grafik/domain/revenue_recommendation_service.dart';
import 'package:aperture_grafik/domain/schedule_service.dart';
import 'package:aperture_grafik/core/notifications/notification_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

void main() {
  group('ScheduleService', () {
    const service = ScheduleService();
    final schedule = Schedule(
      type: ScheduleType.twoTwo,
      anchorDate: DateTime(2026, 7, 1),
      weekdays: const {},
      start: const WorkTime(21, 0),
      end: const WorkTime(5, 0),
    );

    test('builds a 2/2 pattern and supports an overnight shift', () {
      expect(service.isWorkDay(schedule, DateTime(2026, 7, 1)), isTrue);
      expect(service.isWorkDay(schedule, DateTime(2026, 7, 2)), isTrue);
      expect(service.isWorkDay(schedule, DateTime(2026, 7, 3)), isFalse);
      expect(
        service.endAt(schedule, DateTime(2026, 7, 1)),
        DateTime(2026, 7, 2, 5),
      );
    });

    test('continues a repeating rotation before its anchor date', () {
      final restDay = DateTime(2026, 6, 30); // rotation continues across anchor
      expect(service.isWorkDay(schedule, restDay), isFalse);
      expect(service.isWorkDay(schedule, DateTime(2026, 6, 29)), isFalse);
      expect(service.isWorkDay(schedule, DateTime(2026, 6, 28)), isTrue);
    });
  });

  test('earnings include fixed rate and revenue percentage in minor units', () {
    const service = FinanceService();
    const payment = PaymentSettings(
      dailyRateMinor: 300000,
      revenuePercent: 5,
      advanceDay: 15,
      salaryDay: 30,
    );
    expect(service.earnings(revenueMinor: 5000000, payment: payment), 550000);
  });

  test(
    'payment settings default advance to 30 percent and roundtrip custom share',
    () {
      const defaults = PaymentSettings(
        dailyRateMinor: 130000,
        revenuePercent: 0,
        advanceDay: 30,
        salaryDay: 15,
      );
      expect(defaults.advancePercent, 30);
      expect(defaults.salaryPercent, 70);
      final custom = defaults.copyWith(advancePercent: 40);
      expect(PaymentSettings.fromJson(custom.toJson()).advancePercent, 40);
      expect(PaymentSettings.fromJson(custom.toJson()).salaryPercent, 60);
    },
  );

  test('visual and motion preferences survive backup serialization', () {
    const settings = AppSettings(
      language: AppLanguage.russian,
      currency: Currency.rub,
      themeMode: AppThemeMode.sakura,
      onboardingComplete: true,
      notificationsEnabled: true,
      designStyle: AppDesignStyle.liquidGlass,
      shiftAnimationsEnabled: false,
    );
    final restored = AppSettings.fromJson(settings.toJson());
    expect(restored.themeMode, AppThemeMode.sakura);
    expect(restored.designStyle, AppDesignStyle.liquidGlass);
    expect(restored.shiftAnimationsEnabled, isFalse);
  });

  test('earnings respect custom daily rate and custom revenue percent', () {
    const service = FinanceService();
    const payment = PaymentSettings(
      dailyRateMinor: 300000,
      revenuePercent: 5,
      advanceDay: 15,
      salaryDay: 30,
    );
    // Custom 10% percent and custom 4000 rate: 400000 + 500000 = 900000
    expect(
      service.earnings(
        revenueMinor: 5000000,
        payment: payment,
        customDailyRateMinor: 400000,
        customRevenuePercent: 10,
      ),
      900000,
    );
  });

  test(
    'manual earnings override has highest priority over rate and percent',
    () {
      const service = FinanceService();
      const payment = PaymentSettings(
        dailyRateMinor: 300000,
        revenuePercent: 5,
        advanceDay: 15,
        salaryDay: 30,
      );
      expect(
        service.earnings(
          revenueMinor: 5000000,
          payment: payment,
          customDailyRateMinor: 400000,
          customRevenuePercent: 10,
          manualEarningsMinor: 777000,
        ),
        777000,
      );
    },
  );

  test('universal mode disables revenue calculation when trackRevenue is false', () {
    const service = FinanceService();
    const payment = PaymentSettings(
      dailyRateMinor: 250000,
      revenuePercent: 10,
      advanceDay: 15,
      salaryDay: 30,
      trackRevenue: false,
    );
    expect(
      service.earnings(revenueMinor: 10000000, payment: payment),
      250000,
    );
  });

  test('hourly mode calculates earnings strictly by worked hours', () {
    const service = FinanceService();
    const payment = PaymentSettings(
      dailyRateMinor: 0,
      revenuePercent: 0,
      advanceDay: 15,
      salaryDay: 30,
      advanceMode: AdvanceCalculationMode.hourly,
      salaryMode: SalaryCalculationMode.hourly,
      hourlyRateMinor: 30000, // 300 RUB/h
      trackRevenue: false,
    );
    expect(
      service.earnings(
        revenueMinor: 0,
        payment: payment,
        workedHours: 8.5,
      ),
      255000, // 8.5 * 30000 = 255000
    );
  });

  test('shiftsWorked mode pays 100 percent of shifts worked up to advance day', () {
    const service = FinanceService();
    const payment = PaymentSettings(
      dailyRateMinor: 200000, // 2000 RUB
      revenuePercent: 0,
      advanceDay: 15,
      salaryDay: 30,
      advanceMode: AdvanceCalculationMode.shiftsWorked,
      trackRevenue: false,
    );
    final shifts = [
      Shift(
        id: 's1',
        date: DateTime(2026, 10, 5),
        kind: ShiftKind.scheduled,
        actualStart: DateTime(2026, 10, 5, 9),
        actualEnd: DateTime(2026, 10, 5, 17),
        colleagueIds: const [],
        revenueMinor: 0,
        earningsMinor: 200000,
        comment: '',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
      Shift(
        id: 's2',
        date: DateTime(2026, 10, 10),
        kind: ShiftKind.scheduled,
        actualStart: DateTime(2026, 10, 10, 9),
        actualEnd: DateTime(2026, 10, 10, 17),
        colleagueIds: const [],
        revenueMinor: 0,
        earningsMinor: 200000,
        comment: '',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    ];
    final state = AppState.initial().copyWith(
      payment: payment,
      shifts: shifts,
    );
    final status = service.calculatePayoutStatus(
      state: state,
      now: DateTime(2026, 10, 12),
    );
    expect(status.nextKind, PayoutKind.advance);
    expect(status.estimatedNextPayoutMinor, 400000); // 2 shifts * 200000
  });

  test('fixedAmount mode pays exact configured advance amount', () {
    const service = FinanceService();
    const payment = PaymentSettings(
      dailyRateMinor: 200000,
      revenuePercent: 0,
      advanceDay: 15,
      salaryDay: 30,
      advanceMode: AdvanceCalculationMode.fixedAmount,
      fixedAdvanceMinor: 1500000, // 15 000 RUB
    );
    final state = AppState.initial().copyWith(payment: payment);
    final status = service.calculatePayoutStatus(
      state: state,
      now: DateTime(2026, 10, 5),
    );
    expect(status.nextKind, PayoutKind.advance);
    expect(status.estimatedNextPayoutMinor, 1500000);
  });

  test('PaymentSettings serialization roundtrips all calculation modes', () {
    const original = PaymentSettings(
      dailyRateMinor: 250000,
      revenuePercent: 7.5,
      advanceDay: 20,
      salaryDay: 5,
      advancePercent: 45,
      trackRevenue: false,
      advanceMode: AdvanceCalculationMode.fixedAmount,
      fixedAdvanceMinor: 1800000,
      hourlyRateMinor: 35000,
    );
    final json = original.toJson();
    final restored = PaymentSettings.fromJson(json);
    expect(restored.dailyRateMinor, 250000);
    expect(restored.revenuePercent, 7.5);
    expect(restored.advanceDay, 20);
    expect(restored.salaryDay, 5);
    expect(restored.advancePercent, 45);
    expect(restored.trackRevenue, isFalse);
    expect(restored.advanceMode, AdvanceCalculationMode.fixedAmount);
    expect(restored.fixedAdvanceMinor, 1800000);
    expect(restored.hourlyRateMinor, 35000);
    expect(restored.salaryMode, SalaryCalculationMode.daily);
  });

  test('combined salary mode sums base shift rate and hourly pay', () {
    const service = FinanceService();
    const payment = PaymentSettings(
      dailyRateMinor: 200000, // 2 000 RUB base
      hourlyRateMinor: 30000, // 300 RUB/h
      revenuePercent: 0,
      advanceDay: 15,
      salaryDay: 30,
      salaryMode: SalaryCalculationMode.combined,
      trackRevenue: false,
    );

    // 8 hours: 200000 + 8 * 30000 = 440000 (4 400 RUB)
    expect(
      service.earnings(
        revenueMinor: 0,
        payment: payment,
        workedHours: 8.0,
      ),
      440000,
    );
  });

  test('custom hourly rate overrides default payment hourly rate', () {
    const service = FinanceService();
    const payment = PaymentSettings(
      dailyRateMinor: 0,
      hourlyRateMinor: 30000, // 300 RUB/h default
      revenuePercent: 0,
      advanceDay: 15,
      salaryDay: 30,
      salaryMode: SalaryCalculationMode.hourly,
      trackRevenue: false,
    );

    // Shift has custom hourly rate 500 RUB/h (50000 minor)
    expect(
      service.earnings(
        revenueMinor: 0,
        payment: payment,
        customHourlyRateMinor: 50000,
        workedHours: 10.0,
      ),
      500000,
    );
  });

  test('Shift model serializes and restores customHourlyRateMinor', () {
    final shift = Shift(
      id: 'sh_test',
      date: DateTime(2026, 11, 8),
      kind: ShiftKind.scheduled,
      actualStart: DateTime(2026, 11, 8, 9),
      actualEnd: DateTime(2026, 11, 8, 19),
      colleagueIds: const ['c1'],
      revenueMinor: 0,
      earningsMinor: 350000,
      comment: 'Hourly shift',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      customHourlyRateMinor: 35000,
    );
    final json = shift.toJson();
    final restored = Shift.fromJson(json);
    expect(restored.customHourlyRateMinor, 35000);
    expect(restored.durationHours, 10.0);
  });

  test(
    'Russian and English date symbols are available before rendering',
    () async {
      await initializeDateFormatting();

      expect(
        DateFormat.yMMMMEEEEd('ru_RU').format(DateTime(2026, 7, 17)),
        isNotEmpty,
      );
      expect(
        DateFormat.yMMMMEEEEd('en_US').format(DateTime(2026, 7, 17)),
        isNotEmpty,
      );
    },
  );

  test('reminders resume on the next half-hour after a completed shift', () {
    expect(
      NotificationService.nextHalfHourAfter(DateTime(2026, 7, 17, 21, 6)),
      DateTime(2026, 7, 17, 21, 30),
    );
    expect(
      NotificationService.nextHalfHourAfter(DateTime(2026, 7, 17, 21, 42)),
      DateTime(2026, 7, 17, 22),
    );
  });

  test('recommendation uses history and flags a higher weekday pattern', () {
    final shifts = [
      _shift(DateTime(2026, 7, 3), 2000000),
      _shift(DateTime(2026, 7, 6), 1000000),
      _shift(DateTime(2026, 7, 10), 2200000),
      _shift(DateTime(2026, 7, 13), 1100000),
      _shift(DateTime(2026, 7, 17), 2400000),
      _shift(DateTime(2026, 7, 20), 1100000),
    ];
    final recommendation = const RevenueRecommendationService().recommend(
      shifts: shifts,
      targetDate: DateTime(2026, 7, 24),
    );

    expect(recommendation, isNotNull);
    expect(recommendation!.hasEnoughData, isTrue);
    expect(recommendation.referenceMinor, greaterThan(1800000));
    expect(recommendation.usuallyHigherOnThisWeekday, isTrue);
  });

  group('Payout & FinanceService calculations', () {
    const finance = FinanceService();

    test('calculates countdown and upcoming payout kind correctly', () {
      final state = AppState.initial().copyWith(
        payment: const PaymentSettings(
          dailyRateMinor: 300000,
          revenuePercent: 5,
          advanceDay: 15,
          salaryDay: 30,
        ),
      );

      // Before advance
      final statusBeforeAdv = finance.calculatePayoutStatus(
        state: state,
        now: DateTime(2026, 7, 5),
      );
      expect(statusBeforeAdv.nextKind, PayoutKind.advance);
      expect(statusBeforeAdv.daysLeft, 10);
      expect(statusBeforeAdv.nextDate, DateTime(2026, 7, 15));

      // On advance day
      final statusOnAdv = finance.calculatePayoutStatus(
        state: state,
        now: DateTime(2026, 7, 15),
      );
      expect(statusOnAdv.nextKind, PayoutKind.advance);
      expect(statusOnAdv.daysLeft, 0);

      // After advance, before salary
      final statusBeforeSal = finance.calculatePayoutStatus(
        state: state,
        now: DateTime(2026, 7, 16),
      );
      expect(statusBeforeSal.nextKind, PayoutKind.salary);
      expect(statusBeforeSal.daysLeft, 14);
      expect(statusBeforeSal.nextDate, DateTime(2026, 7, 30));

      // After salary (e.g. July 31) -> next is August 15 Advance
      final statusAfterSal = finance.calculatePayoutStatus(
        state: state,
        now: DateTime(2026, 7, 31),
      );
      expect(statusAfterSal.nextKind, PayoutKind.advance);
      expect(statusAfterSal.daysLeft, 15);
      expect(statusAfterSal.nextDate, DateTime(2026, 8, 15));
    });

    test('skips a payout already recorded for today', () {
      final todaySalary = Payout(
        id: 'salary-today',
        date: DateTime(2026, 10, 15),
        kind: PayoutKind.salary,
        amountMinor: 910000,
        comment: '',
        createdAt: DateTime(2026, 10, 15),
        updatedAt: DateTime(2026, 10, 15),
      );
      final state = AppState.initial().copyWith(
        payment: const PaymentSettings(
          dailyRateMinor: 130000,
          revenuePercent: 0,
          advanceDay: 30,
          salaryDay: 15,
          advancePercent: 40,
        ),
        payouts: [todaySalary],
      );
      final status = finance.calculatePayoutStatus(
        state: state,
        now: DateTime(2026, 10, 15),
      );
      expect(status.nextKind, PayoutKind.advance);
      expect(status.nextDate, DateTime(2026, 10, 30));
    });

    test(
      'calculates earned since last payout and next expected salary correctly',
      () {
        final shifts = [
          _shiftWithEarnings(DateTime(2026, 7, 5), 500000),
          _shiftWithEarnings(DateTime(2026, 7, 10), 500000),
          _shiftWithEarnings(DateTime(2026, 7, 18), 500000),
          _shiftWithEarnings(DateTime(2026, 7, 22), 500000),
        ];

        final advancePayout = Payout(
          id: 'payout-1',
          date: DateTime(2026, 7, 15),
          kind: PayoutKind.advance,
          amountMinor: 1000000,
          comment: 'Advance',
          createdAt: DateTime(2026, 7, 15),
          updatedAt: DateTime(2026, 7, 15),
        );

        final state = AppState.initial().copyWith(
          payment: const PaymentSettings(
            dailyRateMinor: 300000,
            revenuePercent: 5,
            advanceDay: 15,
            salaryDay: 30,
          ),
          shifts: shifts,
          payouts: [advancePayout],
        );

        final status = finance.calculatePayoutStatus(
          state: state,
          now: DateTime(2026, 7, 25),
        );

        expect(status.lastPayout?.id, 'payout-1');
        // Shifts on July 18 and July 22 are after July 15 payout: 500000 + 500000 = 1000000
        expect(status.earnedSinceLastPayoutMinor, 1000000);
        // Next is Salary (July 30). Total earned in July = 2000000. Advance paid = 1000000.
        // Expected remaining salary = 2000000 - 1000000 = 1000000.
        expect(status.nextKind, PayoutKind.salary);
        expect(status.estimatedNextPayoutMinor, 1000000);
      },
    );

    test('includes a shift recorded on the last payout day', () {
      final payoutDate = DateTime(2026, 7, 15);
      final payout = Payout(
        id: 'same-day-payout',
        date: payoutDate,
        kind: PayoutKind.advance,
        amountMinor: 390000,
        comment: '',
        createdAt: payoutDate,
        updatedAt: payoutDate,
      );
      final sameDayShift = _shiftWithEarnings(payoutDate, 130000);
      final state = AppState.initial().copyWith(
        payment: const PaymentSettings(
          dailyRateMinor: 130000,
          revenuePercent: 0,
          advanceDay: 30,
          salaryDay: 15,
        ),
        shifts: [sameDayShift],
        payouts: [payout],
      );

      final status = finance.calculatePayoutStatus(
        state: state,
        now: DateTime(2026, 7, 16),
      );

      expect(status.earnedSinceLastPayoutMinor, 130000);
    });

    test('Payout JSON serialization and AppState roundtrip', () {
      final payout = Payout(
        id: 'p-1',
        date: DateTime(2026, 7, 15),
        kind: PayoutKind.salary,
        amountMinor: 4500000,
        comment: 'Salary for July',
        createdAt: DateTime(2026, 7, 15, 10, 0),
        updatedAt: DateTime(2026, 7, 15, 10, 0),
      );

      final json = payout.toJson();
      final parsed = Payout.fromJson(json);
      expect(parsed.id, 'p-1');
      expect(parsed.kind, PayoutKind.salary);
      expect(parsed.amountMinor, 4500000);
      expect(parsed.comment, 'Salary for July');

      final state = AppState.initial().copyWith(payouts: [payout]);
      final stateJson = state.toJson();
      final restored = AppState.fromJson(stateJson);
      expect(restored.payouts.length, 1);
      expect(restored.payouts.first.id, 'p-1');
      expect(restored.payouts.first.amountMinor, 4500000);
    });

    test(
      'late-month advance and mid-month salary use the monthly 30/70 cycle',
      () {
        final shifts = <Shift>[
          for (var day = 1; day <= 10; day++)
            _shiftWithEarnings(DateTime(2026, 9, day), 130000),
          _shiftWithEarnings(DateTime(2026, 10, 2), 130000),
          _shiftWithEarnings(DateTime(2026, 10, 3), 130000),
          _shiftWithEarnings(DateTime(2026, 10, 18), 130000),
          _shiftWithEarnings(DateTime(2026, 10, 25), 130000),
        ];
        final advance = Payout(
          id: 'september-advance',
          date: DateTime(2026, 10, 1), // recorded late; belongs to September
          kind: PayoutKind.advance,
          amountMinor: 390000,
          comment: '',
          createdAt: DateTime(2026, 10, 1),
          updatedAt: DateTime(2026, 10, 1),
        );
        final state = AppState.initial().copyWith(
          payment: const PaymentSettings(
            dailyRateMinor: 130000,
            revenuePercent: 0,
            advanceDay: 30,
            salaryDay: 15,
          ),
          shifts: shifts,
          payouts: [advance],
        );

        final salaryStatus = finance.calculatePayoutStatus(
          state: state,
          now: DateTime(2026, 10, 5),
        );
        expect(salaryStatus.nextKind, PayoutKind.salary);
        expect(salaryStatus.periodMonth, DateTime(2026, 9, 1));
        expect(salaryStatus.unrecordedPayoutKind, isNull);
        // Strictly September remaining 70% (1,300,000 - 390,000), without Oct shifts.
        expect(salaryStatus.estimatedNextPayoutMinor, 910000);
        // 10 shifts * 12h = 120h; 30% paid as advance -> 84h remaining.
        expect(salaryStatus.estimatedNextPayoutHours, closeTo(84.0, 0.001));

        final advanceStatus = finance.calculatePayoutStatus(
          state: state.copyWith(
            payment: const PaymentSettings(
              dailyRateMinor: 130000,
              revenuePercent: 0,
              advanceDay: 30,
              salaryDay: 15,
              advancePercent: 40,
            ),
            payouts: [
              advance.copyWith(date: DateTime(2026, 9, 30)),
              Payout(
                id: 'september-salary',
                date: DateTime(2026, 10, 15),
                kind: PayoutKind.salary,
                amountMinor: 910000,
                comment: '',
                createdAt: DateTime(2026, 10, 15),
                updatedAt: DateTime(2026, 10, 15),
              ),
            ],
          ),
          now: DateTime(2026, 10, 20),
        );
        expect(advanceStatus.nextKind, PayoutKind.advance);
        expect(advanceStatus.unrecordedPayoutKind, isNull);
        // 40% of the three October shifts completed by Oct 20, excluding Oct 25.
        expect(advanceStatus.estimatedNextPayoutMinor, 156000);
      },
    );

    test(
      'unrecorded advance stays visible alongside salary without next-month leakage',
      () {
        final shifts = <Shift>[
          for (var day = 1; day <= 10; day++)
            _shiftWithEarnings(DateTime(2026, 10, day), 130000),
          // November shift must NOT leak into October's salary.
          _shiftWithEarnings(DateTime(2026, 11, 1), 200000),
        ];
        final state = AppState.initial().copyWith(
          payment: const PaymentSettings(
            dailyRateMinor: 130000,
            revenuePercent: 0,
            advanceDay: 30,
            salaryDay: 15,
            advancePercent: 30,
          ),
          shifts: shifts,
          payouts: const [],
        );

        final status = finance.calculatePayoutStatus(
          state: state,
          now: DateTime(2026, 11, 1),
        );

        expect(status.nextKind, PayoutKind.salary);
        expect(status.nextDate, DateTime(2026, 11, 15));
        expect(status.periodMonth, DateTime(2026, 10, 1));
        expect(status.unrecordedPayoutKind, PayoutKind.advance);
        expect(status.unrecordedPayoutDate, DateTime(2026, 10, 30));
        expect(status.unrecordedPayoutMonth, DateTime(2026, 10, 1));
        expect(status.unrecordedPayoutAmountMinor, 390000); // 30% of 1,300,000
        expect(status.estimatedNextPayoutMinor, 910000); // 70% of 1,300,000
        expect(
          status.estimatedNextPayoutMinor + status.unrecordedPayoutAmountMinor,
          1300000,
        );
        expect(status.unrecordedPayoutHours, closeTo(36.0, 0.001));
        expect(status.estimatedNextPayoutHours, closeTo(84.0, 0.001));

        // Recording the October advance clears the unrecorded banner.
        final afterAdvance = finance.calculatePayoutStatus(
          state: state.copyWith(
            payouts: [
              Payout(
                id: 'oct-adv',
                date: DateTime(2026, 11, 1),
                kind: PayoutKind.advance,
                amountMinor: 390000,
                comment: '',
                createdAt: DateTime(2026, 11, 1),
                updatedAt: DateTime(2026, 11, 1),
              ),
            ],
          ),
          now: DateTime(2026, 11, 1),
        );
        expect(afterAdvance.unrecordedPayoutKind, isNull);
        expect(afterAdvance.estimatedNextPayoutMinor, 910000);
      },
    );

    test(
      'unrecorded previous salary is surfaced alongside upcoming advance',
      () {
        final shifts = <Shift>[
          for (var day = 1; day <= 10; day++)
            _shiftWithEarnings(DateTime(2026, 9, day), 130000),
          _shiftWithEarnings(DateTime(2026, 10, 16), 130000),
          _shiftWithEarnings(DateTime(2026, 10, 18), 130000),
        ];
        final sepAdvance = Payout(
          id: 'sep-adv',
          date: DateTime(2026, 9, 30),
          kind: PayoutKind.advance,
          amountMinor: 390000,
          comment: '',
          createdAt: DateTime(2026, 9, 30),
          updatedAt: DateTime(2026, 9, 30),
        );
        final state = AppState.initial().copyWith(
          payment: const PaymentSettings(
            dailyRateMinor: 130000,
            revenuePercent: 0,
            advanceDay: 30,
            salaryDay: 15,
            advancePercent: 30,
          ),
          shifts: shifts,
          payouts: [sepAdvance],
        );

        final status = finance.calculatePayoutStatus(
          state: state,
          now: DateTime(2026, 10, 20),
        );

        expect(status.nextKind, PayoutKind.advance);
        expect(status.nextDate, DateTime(2026, 10, 30));
        expect(status.unrecordedPayoutKind, PayoutKind.salary);
        expect(status.unrecordedPayoutDate, DateTime(2026, 10, 15));
        expect(status.unrecordedPayoutMonth, DateTime(2026, 9, 1));
        expect(status.unrecordedPayoutAmountMinor, 910000);
        expect(status.estimatedNextPayoutMinor, 78000); // 30% of 260,000
      },
    );

    test('handles Dec->Jan year rollover for late-month advance cycle', () {
      final shifts = <Shift>[
        _shiftWithEarnings(DateTime(2026, 12, 5), 500000),
        _shiftWithEarnings(DateTime(2026, 12, 20), 500000),
        _shiftWithEarnings(DateTime(2027, 1, 2), 400000),
      ];
      final state = AppState.initial().copyWith(
        payment: const PaymentSettings(
          dailyRateMinor: 500000,
          revenuePercent: 0,
          advanceDay: 30,
          salaryDay: 15,
          advancePercent: 30,
        ),
        shifts: shifts,
        payouts: const [],
      );

      final status = finance.calculatePayoutStatus(
        state: state,
        now: DateTime(2027, 1, 5),
      );
      expect(status.nextKind, PayoutKind.salary);
      expect(status.nextDate, DateTime(2027, 1, 15));
      expect(status.periodMonth, DateTime(2026, 12, 1));
      expect(status.unrecordedPayoutKind, PayoutKind.advance);
      expect(status.unrecordedPayoutDate, DateTime(2026, 12, 30));
      expect(status.unrecordedPayoutAmountMinor, 300000);
      expect(status.estimatedNextPayoutMinor, 700000);
    });

    test('clamps advanceDay 30 to Feb 28 (non-leap) and Feb 29 (leap)', () {
      final base = AppState.initial().copyWith(
        payment: const PaymentSettings(
          dailyRateMinor: 200000,
          revenuePercent: 0,
          advanceDay: 30,
          salaryDay: 15,
        ),
      );

      final nonLeap = finance.calculatePayoutStatus(
        state: base,
        now: DateTime(2026, 2, 20),
      );
      expect(nonLeap.nextKind, PayoutKind.advance);
      expect(nonLeap.nextDate, DateTime(2026, 2, 28));

      final leap = finance.calculatePayoutStatus(
        state: base,
        now: DateTime(2024, 2, 20),
      );
      expect(leap.nextKind, PayoutKind.advance);
      expect(leap.nextDate, DateTime(2024, 2, 29));
    });

    test(
      'empty payouts baseline starts on the 1st day of the current month',
      () {
        final state = AppState.initial().copyWith(
          shifts: [
            _shiftWithEarnings(DateTime(2026, 9, 30), 500000),
            _shiftWithEarnings(DateTime(2026, 10, 1), 300000),
          ],
          payouts: const [],
        );

        final status = finance.calculatePayoutStatus(
          state: state,
          now: DateTime(2026, 10, 5),
        );
        expect(status.earnedSinceLastPayoutMinor, 300000);
      },
    );

    test(
      'PaymentSettings.fromJson defaults match AppState.initial and clamp percents',
      () {
        final fromEmpty = PaymentSettings.fromJson(const {});
        final initial = AppState.initial().payment;
        expect(fromEmpty.advanceDay, initial.advanceDay);
        expect(fromEmpty.salaryDay, initial.salaryDay);

        const over = PaymentSettings(
          dailyRateMinor: 100000,
          revenuePercent: 0,
          advanceDay: 30,
          salaryDay: 15,
          advancePercent: 140,
        );
        expect(over.salaryPercent, 0);
        expect(over.copyWith(advancePercent: -10).advancePercent, 0);
      },
    );

    test('earnings clamps negative inputs and keeps daily mode daily', () {
      const payment = PaymentSettings(
        dailyRateMinor: 200000,
        revenuePercent: 10,
        advanceDay: 30,
        salaryDay: 15,
        advanceMode: AdvanceCalculationMode.hourly,
        salaryMode: SalaryCalculationMode.daily,
        hourlyRateMinor: 30000,
      );
      expect(
        finance.earnings(
          revenueMinor: -50000,
          payment: payment,
          workedHours: -5,
        ),
        200000,
      );
    });

    test('Shift.copyWith can clear nullable custom and manual fields', () {
      final original = _shiftWithEarnings(DateTime(2026, 10, 5), 100000)
          .copyWith(
            customDailyRateMinor: 150000,
            customHourlyRateMinor: 20000,
            customRevenuePercent: 7.5,
            manualEarningsMinor: 180000,
          );
      final cleared = original.copyWith(
        clearCustomDailyRateMinor: true,
        clearCustomHourlyRateMinor: true,
        clearCustomRevenuePercent: true,
        clearManualEarningsMinor: true,
      );
      expect(cleared.customDailyRateMinor, isNull);
      expect(cleared.customHourlyRateMinor, isNull);
      expect(cleared.customRevenuePercent, isNull);
      expect(cleared.manualEarningsMinor, isNull);
    });
  });
}

Shift _shiftWithEarnings(DateTime date, int earningsMinor) => Shift(
  id: date.toIso8601String(),
  date: date,
  kind: ShiftKind.scheduled,
  actualStart: date.add(const Duration(hours: 9)),
  actualEnd: date.add(const Duration(hours: 21)),
  colleagueIds: const [],
  revenueMinor: 0,
  earningsMinor: earningsMinor,
  comment: '',
  createdAt: date,
  updatedAt: date,
);

Shift _shift(DateTime date, int revenueMinor) => Shift(
  id: date.toIso8601String(),
  date: date,
  kind: ShiftKind.scheduled,
  actualStart: date.add(const Duration(hours: 9)),
  actualEnd: date.add(const Duration(hours: 21)),
  colleagueIds: const [],
  revenueMinor: revenueMinor,
  earningsMinor: 0,
  comment: '',
  createdAt: date,
  updatedAt: date,
);
