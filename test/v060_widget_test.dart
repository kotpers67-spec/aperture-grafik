import 'package:aperture_grafik/application/app_controller.dart';
import 'package:aperture_grafik/core/theme/app_theme.dart';
import 'package:aperture_grafik/data/app_repository.dart';
import 'package:aperture_grafik/domain/models.dart';
import 'package:aperture_grafik/presentation/app_shell.dart';
import 'package:aperture_grafik/presentation/features/settings/formula_builder_sheet.dart';
import 'package:aperture_grafik/shared/widgets/craft_selectors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
                          sheetResult = await showCraftMultiSelectorSheet<String>(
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
        final currentState = container
            .read(appControllerProvider)
            .requireValue;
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
}
