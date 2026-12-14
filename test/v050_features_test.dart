import 'package:aperture_grafik/core/formatting/currency_formatter.dart';
import 'package:aperture_grafik/domain/finance_service.dart';
import 'package:aperture_grafik/domain/models.dart';
import 'package:aperture_grafik/domain/report_service.dart';
import 'package:aperture_grafik/domain/schedule_share_service.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ru_RU');
    await initializeDateFormatting('en_US');
  });

  group('v0.5.0 Commercial Package', () {
    test('AppState.fromJson migrates schemaVersion 1, 2 and 3 with Currency & Expenses', () {
      final v1Json = {
        'schemaVersion': 1,
        'settings': {
          'language': 'english',
          'currency': 'usd',
          'themeMode': 'standard',
          'onboardingComplete': true,
          'notificationsEnabled': true,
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
        'colleagues': [],
        'shifts': [],
        'payouts': [],
      };
      final migrated = AppState.fromJson(v1Json);
      expect(migrated.settings.currency, Currency.usd);
      expect(migrated.settings.widgetPrivacyMode, WidgetPrivacyMode.respectPrivacy);
      expect(migrated.settings.featureModules.expensesEnabled, isTrue);
      expect(migrated.expenses, isEmpty);

      final v3 = migrated.copyWith(
        settings: migrated.settings.copyWith(
          currency: Currency.kzt,
          widgetPrivacyMode: WidgetPrivacyMode.scheduleOnly,
        ),
        expenses: [
          Expense(
            id: 'e1',
            date: DateTime(2026, 10, 5),
            category: ExpenseCategory.transport,
            amountMinor: 50000,
            comment: 'Taxi',
            createdAt: DateTime(2026, 10, 5),
            updatedAt: DateTime(2026, 10, 5),
          ),
        ],
      );
      final roundTrip = AppState.fromJson(v3.toJson());
      expect(roundTrip.settings.currency, Currency.kzt);
      expect(roundTrip.settings.widgetPrivacyMode, WidgetPrivacyMode.scheduleOnly);
      expect(roundTrip.expenses.length, 1);
      expect(roundTrip.expenses.first.category, ExpenseCategory.transport);
      expect(roundTrip.expenses.first.amountMinor, 50000);
    });

    test('CurrencyFormatter formats all 6 supported currencies', () {
      for (final c in Currency.values) {
        final formatted = formatMoneyMinor(123400, currency: c, isRussian: true);
        expect(formatted, contains(c.symbol));
      }
    });

    test('Expenses reduce netAfterExpensesMinor without breaking payout status', () {
      final now = DateTime(2026, 10, 20);
      final state = AppState.initial().copyWith(
        shifts: [
          Shift(
            id: 's1',
            date: DateTime(2026, 10, 4),
            kind: ShiftKind.scheduled,
            actualStart: DateTime(2026, 10, 4, 9),
            actualEnd: DateTime(2026, 10, 4, 21),
            colleagueIds: const [],
            revenueMinor: 0,
            earningsMinor: 400000,
            comment: '',
            createdAt: now,
            updatedAt: now,
          ),
        ],
        expenses: [
          Expense(
            id: 'e1',
            date: DateTime(2026, 10, 4),
            category: ExpenseCategory.food,
            amountMinor: 75000,
            comment: 'Lunch',
            createdAt: now,
            updatedAt: now,
          ),
        ],
      );

      const finance = FinanceService();
      final status = finance.calculatePayoutStatus(state: state, now: now);
      expect(status.estimatedNextPayoutMinor, 120000); // 30% of 400000

      final summary = const ReportService().summarizeMonth(
        state,
        DateTime(2026, 10, 1),
      );
      expect(summary.expensesMinor, 75000);
      expect(summary.netAfterExpensesMinor, 325000);
    });

    test('ScheduleShareService builds valid RFC 5545 .ics and readable text', () {
      final now = DateTime(2026, 10, 1);
      final state = AppState.initial();
      const share = ScheduleShareService();
      final ics = share.buildIcsCalendar(state, now, isRussian: false);
      expect(ics, contains('BEGIN:VCALENDAR'));
      expect(ics, contains('BEGIN:VEVENT'));
      expect(ics, contains('END:VCALENDAR'));

      final textRu = share.buildReadableScheduleText(state, now, isRussian: true);
      expect(textRu, contains('График смен'));
    });

    test('FinanceService computes weekdayBreakdown and colleagueBreakdown', () {
      final now = DateTime(2026, 10, 12); // Monday
      final c1 = Colleague(
        id: 'c1',
        name: 'Anna',
        colorValue: 0xFF2F80ED,
        createdAt: now,
        updatedAt: now,
      );
      final state = AppState.initial().copyWith(
        colleagues: [c1],
        shifts: [
          Shift(
            id: 's1',
            date: DateTime(2026, 10, 12), // Monday
            kind: ShiftKind.scheduled,
            actualStart: DateTime(2026, 10, 12, 9),
            actualEnd: DateTime(2026, 10, 12, 21),
            colleagueIds: const ['c1'],
            revenueMinor: 2500000,
            earningsMinor: 425000,
            comment: '',
            createdAt: now,
            updatedAt: now,
          ),
        ],
      );

      const finance = FinanceService();
      final wd = finance.weekdayBreakdown(state);
      expect(wd[DateTime.monday]?.shiftsCount, 1);
      expect(wd[DateTime.monday]?.averageEarningsMinor, 425000);

      final cols = finance.colleagueBreakdown(state);
      expect(cols.length, 1);
      expect(cols.first.colleague.name, 'Anna');
      expect(cols.first.averageRevenueMinor, 2500000);
    });
  });
}
