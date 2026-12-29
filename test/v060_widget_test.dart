import 'dart:io';

import 'package:aperture_grafik/application/app_controller.dart';
import 'package:aperture_grafik/core/sync/aqsi_sync_service.dart';
import 'package:aperture_grafik/core/sync/learned_shift_import.dart';
import 'package:aperture_grafik/core/theme/app_theme.dart';
import 'package:aperture_grafik/data/app_repository.dart';
import 'package:aperture_grafik/domain/models.dart';
import 'package:aperture_grafik/presentation/app_shell.dart';
import 'package:aperture_grafik/presentation/features/calendar/schedule_share_sheet.dart';
import 'package:aperture_grafik/presentation/features/expenses/expenses_sheet.dart';
import 'package:aperture_grafik/presentation/features/goals/goals_page.dart';
import 'package:aperture_grafik/presentation/features/reports/reports_sheet.dart';
import 'package:aperture_grafik/presentation/features/settings/formula_builder_sheet.dart';
import 'package:aperture_grafik/presentation/features/shifts/live_shift_timer_card.dart';
import 'package:aperture_grafik/presentation/features/sync/aqsi_sync_sheet.dart';
import 'package:aperture_grafik/presentation/features/sync/learned_shift_sheet.dart';
import 'package:aperture_grafik/presentation/features/workplaces/workplaces_sheet.dart';
import 'package:aperture_grafik/shared/widgets/craft_selectors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

class _InMemoryAppRepository implements AppRepository {
  _InMemoryAppRepository(this._state);

  AppState _state;

  @override
  Future<AppState> load() async => _state;

  @override
  Future<void> replace(AppState state) async {
    _state = state;
  }

  @override
  Future<void> save(AppState state) async {
    _state = state;
  }
}

class _MemSecretStore implements AqsiSecretStore {
  final Map<String, String> _values = {};
  @override
  Future<String?> read(String key) async => _values[key];
  @override
  Future<void> write(String key, String value) async => _values[key] = value;
  @override
  Future<void> delete(String key) async => _values.remove(key);
}

class _MemLearnedStore implements LearnedShiftTemplateStore {
  @override
  Directory? get directory => null;
  @override
  Future<List<LearnedShiftTemplate>> load() async => const [];
  @override
  Future<void> save(LearnedShiftTemplate template) async {}
  @override
  Future<void> setAutoSync(String id, bool enabled) async {}
  @override
  Future<void> delete(String id) async {}
}

AppState _sampleState() => AppState.initial().copyWith(
  settings: AppState.initial().settings.copyWith(
    onboardingComplete: true,
    language: AppLanguage.russian,
    shiftAnimationsEnabled: false,
  ),
  payment: const PaymentSettings(
    dailyRateMinor: 300000,
    hourlyRateMinor: 40000,
    revenuePercent: 5,
    trackRevenue: true,
    advanceDay: 30,
    salaryDay: 15,
  ),
);

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
  });

  group('v0.6.1 UI Widget Tests', () {
    testWidgets(
      'CraftInlineSelectorGrid, CraftDayMatrixSelector and showCraftMultiSelectorSheet work at 1.3x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(900, 1800);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        Set<int> weekdays = {1, 2};
        Set<String>? sheetResult;
        String gridSingle = 'a';

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.forMode(AppThemeMode.standard),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CraftInlineSelectorGrid<String>(
                        items: const [
                          CraftOptionItem(
                            value: 'a',
                            title: 'Опция A',
                            icon: Icons.bolt_rounded,
                          ),
                          CraftOptionItem(
                            value: 'b',
                            title: 'Опция B',
                            icon: Icons.star_rounded,
                          ),
                        ],
                        selectedValue: gridSingle,
                        onChanged: (v) => setState(() => gridSingle = v),
                      ),
                      const SizedBox(height: 16),
                      CraftDayMatrixSelector(
                        selectedWeekdays: weekdays,
                        isRussian: true,
                        onChanged: (next) => setState(() => weekdays = next),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () async {
                          sheetResult =
                              await showCraftMultiSelectorSheet<String>(
                                context: context,
                                title: 'Мультивыбор',
                                searchable: true,
                                items: const [
                                  CraftOptionItem(
                                    value: 's1',
                                    title: 'Смена',
                                    icon: Icons.work_outline_rounded,
                                  ),
                                  CraftOptionItem(
                                    value: 's2',
                                    title: 'Отпуск',
                                    icon: Icons.beach_access_outlined,
                                  ),
                                ],
                                initialSelected: {'s1'},
                                applyLabel: 'Применить',
                                clearLabel: 'Сбросить',
                                isRussian: true,
                              );
                        },
                        child: const Text('Открыть мультивыбор'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Опция B'));
        await tester.pumpAndSettle();
        expect(gridSingle, 'b');

        await tester.tap(find.text('5/2'));
        await tester.pumpAndSettle();
        expect(weekdays, {1, 2, 3, 4, 5});

        await tester.tap(find.text('Вс'));
        await tester.pumpAndSettle();
        expect(weekdays, {1, 2, 3, 4, 5, 7});

        await tester.tap(find.text('Открыть мультивыбор'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Отпуск'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Применить'));
        await tester.pumpAndSettle();

        expect(sheetResult, {'s1', 's2'});
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'showFormulaBuilderSheet validates syntax and saves customFormula PaymentSettings',
      (tester) async {
        tester.view.physicalSize = const Size(900, 1800);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        PaymentSettings? saved;
        final initial = _sampleState().payment;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.forMode(AppThemeMode.standard),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: FilledButton(
                    onPressed: () async {
                      saved = await showFormulaBuilderSheet(
                        context,
                        initialPayment: initial,
                        currency: Currency.rub,
                        isRussian: true,
                        privacyHidden: false,
                      );
                    },
                    child: const Text('Открыть формулу'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Открыть формулу'));
        await tester.pumpAndSettle();
        expect(find.text('Блоки и пороги'), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(SegmentedButton<int>),
            matching: find.text('Своя формула'),
          ),
        );
        await tester.pumpAndSettle();

        final formulaField = find.byType(TextField).first;
        await tester.enterText(formulaField, 'daily + (');
        await tester.pumpAndSettle();
        expect(find.textContaining('Ошибка в формуле'), findsOneWidget);

        await tester.enterText(formulaField, 'daily + rev * 0.08');
        await tester.pumpAndSettle();
        expect(find.textContaining('Формула корректна'), findsOneWidget);

        await tester.tap(find.text('Сохранить'));
        await tester.pumpAndSettle();

        expect(saved, isNotNull);
        expect(saved!.salaryMode, SalaryCalculationMode.customFormula);
        expect(saved!.customFormula, 'daily + rev * 0.08');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CalendarPage supports multi-select filter, bulk day selection and What-If simulator without mutating AppState',
      (tester) async {
        tester.view.physicalSize = const Size(900, 1800);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final initialState = _sampleState();
        final repo = _InMemoryAppRepository(initialState);
        final container = ProviderContainer(
          overrides: [appRepositoryProvider.overrideWithValue(repo)],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.forMode(AppThemeMode.standard),
              home: Consumer(
                builder: (context, ref, _) {
                  final async = ref.watch(appControllerProvider);
                  return async.when(
                    loading: () => const SizedBox.shrink(),
                    error: (e, _) => Text('$e'),
                    data: (data) => CalendarPage(data: data),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Filter multi-select via CraftMultiSelectorSheet.
        final filterBtn = find.text('Фильтр');
        await tester.ensureVisible(filterBtn);
        await tester.tap(filterBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Доп. смена'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Применить'));
        await tester.pumpAndSettle();
        expect(find.byType(InputChip), findsOneWidget);

        // Toggle bulk mode and select day 15.
        final bulkBtn = find.byIcon(Icons.checklist_rounded);
        await tester.ensureVisible(bulkBtn);
        await tester.tap(bulkBtn);
        await tester.pumpAndSettle();
        expect(find.text('Выбрано дней: 0'), findsOneWidget);

        await tester.tap(find.text('15').first);
        await tester.pumpAndSettle();
        expect(find.text('Выбрано дней: 1'), findsOneWidget);

        // Turn off bulk mode and open What-If Simulator sheet.
        await tester.tap(find.byIcon(Icons.checklist_rtl_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.science_outlined));
        await tester.pumpAndSettle();
        expect(find.text('Симулятор смен'), findsOneWidget);
        expect(find.text('Было / Станет'), findsOneWidget);

        // Select a hypothetical day inside simulator and verify main AppState stays untouched.
        final simDay = find.text('15').last;
        await tester.ensureVisible(simDay);
        await tester.tap(simDay);
        await tester.pumpAndSettle();
        final currentState = container.read(appControllerProvider).requireValue;
        expect(currentState.shifts, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Decomposed AppShell switches cleanly across all 4 tabs', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _InMemoryAppRepository(_sampleState());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            theme: AppTheme.forMode(AppThemeMode.standard),
            home: const AppShell(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Календарь'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Статистика'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Профиль'),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group('v0.6.2 Full 360dpNarrow & 1.3x TextScale Layout Audit', () {
    void assertCleanRender(WidgetTester tester, String tag) {
      expect(tester.takeException(), isNull, reason: '$tag threw exception');
      for (final element in find.byType(RichText).evaluate()) {
        final ro = element.renderObject;
        if (ro is RenderParagraph && ro.hasSize) {
          final txt = ro.text.toPlainText().trim();
          if (txt.length >= 5) {
            expect(
              ro.size.width,
              greaterThanOrEqualTo(24.0),
              reason: '$tag squeezed text into vertical strip: "$txt"',
            );
          }
        }
      }
    }

    AppState fullState() {
      final now = DateTime.now();
      final base = AppState.initial();
      return base.copyWith(
        settings: base.settings.copyWith(
          onboardingComplete: true,
          language: AppLanguage.russian,
          shiftAnimationsEnabled: false,
          activeWorkplaceId: 'wp-1',
          activeShiftTimer: ActiveShiftTimer(
            id: 'timer-1',
            startedAt: now.subtract(const Duration(hours: 2, minutes: 15)),
            accumulatedPauseSeconds: 600,
            workplaceId: 'wp-1',
          ),
        ),
        payment: const PaymentSettings(
          dailyRateMinor: 350000,
          hourlyRateMinor: 45000,
          revenuePercent: 6,
          trackRevenue: true,
          advanceDay: 30,
          salaryDay: 15,
        ),
        workplaces: [
          Workplace(
            id: 'wp-1',
            name: 'Основная точка',
            colorValue: 0xFFD92B2B,
            schedule: base.schedule,
            payment: const PaymentSettings(
              dailyRateMinor: 350000,
              hourlyRateMinor: 45000,
              revenuePercent: 6,
              trackRevenue: true,
              advanceDay: 30,
              salaryDay: 15,
            ),
          ),
        ],
        goals: [
          FinancialGoal(
            id: 'g-1',
            title: 'Новый ноутбук',
            targetMinor: 8500000,
            deadline: DateTime(now.year, now.month + 1, 1),
            createdAt: now,
            workplaceId: 'wp-1',
          ),
        ],
        expenses: [
          Expense(
            id: 'e-1',
            date: now,
            amountMinor: 18000,
            category: ExpenseCategory.transport,
            comment: 'Дорога до смены',
            createdAt: now,
            updatedAt: now,
            workplaceId: 'wp-1',
          ),
        ],
        recurringExpenses: const [
          RecurringExpenseRule(
            id: 're-1',
            title: 'Обед на смене',
            category: ExpenseCategory.food,
            amountMinor: 35000,
            frequency: RecurringExpenseFrequency.perShift,
            workplaceId: 'wp-1',
          ),
        ],
      );
    }

    testWidgets(
      'All pages and commercial sheets render with 0 overflow and 0 vertical text squish on 360dp',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1280); // 360x640 dp
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        FlutterSecureStorage.setMockInitialValues({});
        final data = fullState();
        final repo = _InMemoryAppRepository(data);
        final container = ProviderContainer(
          overrides: [
            appRepositoryProvider.overrideWithValue(repo),
            aqsiSyncServiceProvider.overrideWithValue(
              AqsiSyncService(secretStore: _MemSecretStore()),
            ),
            learnedTemplateStoreProvider.overrideWithValue(_MemLearnedStore()),
          ],
        );
        addTearDown(container.dispose);

        Future<void> pumpNarrow(Widget child) async {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                key: UniqueKey(),
                theme: AppTheme.forMode(AppThemeMode.standard),
                builder: (context, inner) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: inner!,
                ),
                home: child,
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 350));
        }

        // 1. HomePage + scrolled LiveShiftTimerCard + GoalSummaryCard
        await pumpNarrow(HomePage(data: data));
        assertCleanRender(tester, 'HomePage-top');
        await tester.scrollUntilVisible(
          find.byType(LiveShiftTimerCard),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byType(LiveShiftTimerCard), findsOneWidget);
        assertCleanRender(tester, 'HomePage+Timer');

        // 2. CalendarPage with bulk selection panel visible
        await pumpNarrow(CalendarPage(data: data));
        await tester.tap(find.byIcon(Icons.checklist_rounded));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.text('15').first);
        await tester.pump(const Duration(milliseconds: 250));
        assertCleanRender(tester, 'CalendarPage+Bulk');

        // 3. StatisticsPage
        await pumpNarrow(StatisticsPage(data: data));
        assertCleanRender(tester, 'StatisticsPage');

        // 4. ProfilePage scrolled to Launcher & Widgets section
        await pumpNarrow(ProfilePage(data: data));
        assertCleanRender(tester, 'ProfilePage-top');
        await tester.drag(find.byType(ListView).first, const Offset(0, -600));
        await tester.pump(const Duration(milliseconds: 250));
        assertCleanRender(tester, 'ProfilePage-mid');
        await tester.drag(find.byType(ListView).first, const Offset(0, -600));
        await tester.pump(const Duration(milliseconds: 250));
        assertCleanRender(tester, 'ProfilePage-bottom');

        // 5. GoalsPage
        await pumpNarrow(const GoalsPage());
        assertCleanRender(tester, 'GoalsPage');

        // 6. Modal commercial sheets: Expenses, Reports, Workplaces, Share, Editors
        Future<void> pumpAndOpenSheet(
          String name,
          Future<void> Function(BuildContext, WidgetRef) opener,
        ) async {
          await pumpNarrow(
            Scaffold(
              body: Consumer(
                builder: (context, ref, _) => Center(
                  child: ElevatedButton(
                    onPressed: () => opener(context, ref),
                    child: const Text('OPEN_SHEET'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('OPEN_SHEET'));
          await tester.pump(const Duration(milliseconds: 350));
          assertCleanRender(tester, name);
        }

        await pumpAndOpenSheet(
          'ExpensesSheet',
          (ctx, r) => showExpensesSheet(ctx, r),
        );
        await pumpAndOpenSheet(
          'ReportsSheet',
          (ctx, r) => showReportsSheet(ctx, r),
        );
        await pumpAndOpenSheet(
          'WorkplacesSheet',
          (ctx, r) => showWorkplacesSheet(ctx, r),
        );
        await pumpAndOpenSheet(
          'ScheduleShareSheet',
          (ctx, r) => showScheduleShareSheet(ctx, r, month: DateTime.now()),
        );
        await pumpAndOpenSheet(
          'ShiftEditor',
          (ctx, _) => showShiftEditor(
            ctx,
            data: data,
            date: DateTime.now(),
            kind: ShiftKind.scheduled,
          ),
        );
        await pumpAndOpenSheet(
          'PayoutEditor',
          (ctx, _) => showPayoutEditor(ctx, data: data),
        );
        await pumpAndOpenSheet(
          'AqsiSyncSheet',
          (ctx, r) => showAqsiSyncSheet(ctx, r),
        );
        // Browser-import preview at 360dp / 1.3x text and no save before approval.
        final beforeBrowserImport = container
            .read(appControllerProvider)
            .requireValue
            .shifts
            .length;
        final manualTitle = find.text('Импорт JSON вручную');
        await tester.ensureVisible(manualTitle);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(manualTitle);
        await tester.pump(const Duration(milliseconds: 250));
        final field = find.byType(TextField).last;
        await tester.ensureVisible(field);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.enterText(
          field,
          '{"days":[{"date":"2026-01-03","status":"work","pay":1500}]}',
        );
        final importButton = find.text('Импортировать JSON');
        await tester.ensureVisible(importButton);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(importButton);
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Проверка импорта'), findsOneWidget);
        expect(find.text('2026-01-03'), findsOneWidget);
        assertCleanRender(tester, 'BrowserImportPreview');
        expect(
          container.read(appControllerProvider).requireValue.shifts.length,
          beforeBrowserImport,
        );
        await tester.tap(find.text('Отмена').last);
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          container.read(appControllerProvider).requireValue.shifts.length,
          beforeBrowserImport,
        );

        await pumpAndOpenSheet(
          'LearnedShiftSheet',
          (ctx, r) => showLearnedShiftSheet(ctx, r),
        );
      },
    );
  });
}
