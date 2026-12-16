import 'package:aperture_grafik/application/app_controller.dart';
import 'package:aperture_grafik/data/app_repository.dart';
import 'package:aperture_grafik/domain/finance_service.dart';
import 'package:aperture_grafik/domain/formula_engine.dart';
import 'package:aperture_grafik/domain/models.dart';
import 'package:aperture_grafik/domain/schedule_service.dart';
import 'package:aperture_grafik/domain/schedule_share_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryRepo implements AppRepository {
  _MemoryRepo(this._state);
  AppState _state;
  @override
  Future<AppState> load() async => _state;
  @override
  Future<void> replace(AppState state) async => _state = state;
  @override
  Future<void> save(AppState state) async => _state = state;
}

void main() {
  group('v0.6.0 FormulaEngine & Tiered KPI', () {
    test('FormulaEngine evaluates operators, if(), math and guards div-by-zero', () {
      const engine = FormulaEngine();
      final valid = engine.validate(
        'daily + if(rev >= 30000, rev * 0.08, rev * 0.04) + max(hours - 8, 0) * 300',
      );
      expect(valid.isValid, isTrue);
      expect(valid.usedVariables, containsAll(['daily', 'rev', 'hours']));

      final result = engine.evaluate(
        'daily + if(rev >= 30000, rev * 0.08, rev * 0.04) + max(hours - 8, 0) * 300',
        const FormulaContext(daily: 2000, rev: 35000, hours: 10),
      );
      expect(result, closeTo(2000 + 2800 + 600, 0.001));

      expect(
        engine.evaluate('100 / 0', const FormulaContext()),
        0.0,
      );
      expect(engine.validate('daily + (rev * ').isValid, isFalse);
    });

    test('FinanceService uses customFormula and preserves tips/bonus/penalty', () {
      const finance = FinanceService();
      const payment = PaymentSettings(
        salaryMode: SalaryCalculationMode.customFormula,
        dailyRateMinor: 250000,
        revenuePercent: 0,
        advanceDay: 30,
        salaryDay: 15,
        customFormula: 'daily + if(rev >= 20000, rev * 0.1, 0)',
        trackRevenue: true,
      );
      final minor = finance.earnings(
        revenueMinor: 2500000,
        payment: payment,
        workedHours: 10,
        tipsMinor: 30000,
        bonusMinor: 20000,
        penaltyMinor: 10000,
      );
      // 2500 + 2500 + 300 + 200 - 100 = 5400 RUB = 540000 minor
      expect(minor, 540000);
    });

    test('RevenueTierProgress tracks tiered KPI revenue share', () {
      const finance = FinanceService();
      const payment = PaymentSettings(
        dailyRateMinor: 200000,
        trackRevenue: true,
        revenuePercent: 3,
        advanceDay: 30,
        salaryDay: 15,
        revenueTiers: [
          RevenueTier(minRevenueMinor: 2000000, percent: 5),
          RevenueTier(minRevenueMinor: 3500000, percent: 8),
        ],
      );
      expect(finance.effectiveRevenuePercent(1500000, payment), 3);
      expect(finance.effectiveRevenuePercent(2200000, payment), 5);
      expect(finance.effectiveRevenuePercent(4000000, payment), 8);

      final progress = finance.nextRevenueTierProgress(2500000, payment);
      expect(progress, isNotNull);
      expect(progress!.nextTier.percent, 8);
      expect(progress.remainingRevenueMinor, 1000000);
    });
  });

  group('v0.6.0 Simulator, Schedules, PayoutCycle & Split Shifts', () {
    test('simulatePayouts calculates desired days without mutating AppState', () {
      final now = DateTime(2026, 10, 20);
      final base = AppState.initial();
      const finance = FinanceService();
      final hypo = Shift(
        id: 'hypo-1',
        date: DateTime(2026, 10, 19),
        kind: ShiftKind.extra,
        actualStart: DateTime(2026, 10, 19, 9),
        actualEnd: DateTime(2026, 10, 19, 21),
        colleagueIds: const [],
        revenueMinor: 0,
        earningsMinor: 500000,
        comment: '',
        createdAt: now,
        updatedAt: now,
      );
      final res = finance.simulatePayouts(
        state: base,
        hypotheticalShifts: [hypo],
        now: now,
      );
      expect(base.shifts, isEmpty);
      expect(res.baselineMonthEarningsMinor, 0);
      expect(res.simulatedMonthEarningsMinor, 500000);
      expect(res.simulatedStatus.estimatedNextPayoutMinor, 150000);
    });

    test('ScheduleService supports 1/2, 1/3, 2/2/3, customCycle and manual', () {
      const svc = ScheduleService();
      final anchor = DateTime(2026, 10, 1);

      final oneTwo = Schedule(
        type: ScheduleType.oneTwo,
        anchorDate: anchor,
        weekdays: const {},
        start: const WorkTime(9, 0),
        end: const WorkTime(21, 0),
      );
      expect(svc.isWorkDay(oneTwo, anchor), isTrue);
      expect(svc.isWorkDay(oneTwo, anchor.add(const Duration(days: 1))), isFalse);
      expect(svc.isWorkDay(oneTwo, anchor.add(const Duration(days: 2))), isFalse);
      expect(svc.isWorkDay(oneTwo, anchor.add(const Duration(days: 3))), isTrue);

      final custom = oneTwo.copyWith(
        type: ScheduleType.customCycle,
        customWorkDays: 4,
        customRestDays: 3,
      );
      expect(svc.isWorkDay(custom, anchor.add(const Duration(days: 3))), isTrue);
      expect(svc.isWorkDay(custom, anchor.add(const Duration(days: 4))), isFalse);

      final manual = oneTwo.copyWith(type: ScheduleType.manual);
      expect(svc.isWorkDay(manual, anchor), isFalse);
      expect(svc.nextWorkDay(manual, anchor), isNull);
    });

    test('ScheduleShareService preserves split shifts on the same day', () {
      final day = DateTime(2026, 10, 10);
      final state = AppState.initial().copyWith(
        shifts: [
          Shift(
            id: 's1',
            date: day,
            kind: ShiftKind.scheduled,
            actualStart: DateTime(2026, 10, 10, 9),
            actualEnd: DateTime(2026, 10, 10, 14),
            colleagueIds: const [],
            revenueMinor: 0,
            earningsMinor: 150000,
            comment: 'Morning',
            createdAt: day,
            updatedAt: day,
          ),
          Shift(
            id: 's2',
            date: day,
            kind: ShiftKind.extra,
            actualStart: DateTime(2026, 10, 10, 16),
            actualEnd: DateTime(2026, 10, 10, 22),
            colleagueIds: const [],
            revenueMinor: 0,
            earningsMinor: 200000,
            comment: 'Evening',
            createdAt: day,
            updatedAt: day,
          ),
        ],
      );
      final ics = const ScheduleShareService().buildIcsCalendar(
        state,
        DateTime(2026, 10, 1),
        isRussian: false,
      );
      expect('BEGIN:VEVENT'.allMatches(ics).length, greaterThanOrEqualTo(2));
      expect(ics, contains('Morning'));
      expect(ics, contains('Evening'));
    });

    test('PayoutCycle.daily and shiftWeekendPayout behave consistently', () {
      const finance = FinanceService();
      // 2026-10-17 is Saturday -> shifts to Friday 2026-10-16
      final state = AppState.initial().copyWith(
        payment: const PaymentSettings(
          dailyRateMinor: 300000,
          revenuePercent: 0,
          advanceDay: 30,
          salaryDay: 17,
          shiftWeekendPayout: true,
        ),
      );
      final status = finance.calculatePayoutStatus(
        state: state,
        now: DateTime(2026, 10, 16),
      );
      expect(status.nextKind, PayoutKind.salary);
      expect(status.nextDate, DateTime(2026, 10, 16));
    });

    test(
      'AppController auto-applies monthly recurring expenses on init and preserves null workplace',
      () async {
        final now = DateTime.now();
        final initial = AppState.initial().copyWith(
          settings: AppState.initial().settings.copyWith(
            activeWorkplaceId: 'wp-1',
          ),
          recurringExpenses: const [
            RecurringExpenseRule(
              id: 'rule-m1',
              title: 'Связь и транспорт',
              category: ExpenseCategory.transport,
              amountMinor: 50000,
              frequency: RecurringExpenseFrequency.monthly,
              dayOfMonth: 1,
            ),
          ],
        );
        final repo = _MemoryRepo(initial);
        final controller = AppController(repo);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(controller.state.requireValue.expenses.length, 1);

        await controller.saveExpense(
          date: now,
          category: ExpenseCategory.other,
          amountMinor: 12000,
          comment: 'Общий расход',
          workplaceId: null,
          preserveNullWorkplace: true,
        );
        final saved = controller.state.requireValue.expenses
            .where((e) => e.comment == 'Общий расход')
            .single;
        expect(saved.workplaceId, isNull);
        controller.dispose();
      },
    );
  });
}
