import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aperture_grafik/application/app_controller.dart';
import 'package:aperture_grafik/core/security/app_lock_service.dart';
import 'package:aperture_grafik/core/sync/aqsi_sync_service.dart';
import 'package:aperture_grafik/core/sync/learned_shift_import.dart';
import 'package:aperture_grafik/core/theme/app_theme.dart';
import 'package:aperture_grafik/data/app_repository.dart';
import 'package:aperture_grafik/domain/models.dart';
import 'package:aperture_grafik/presentation/features/sync/learned_shift_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

class _MemRepo implements AppRepository {
  _MemRepo(this.current);
  AppState current;
  @override
  Future<AppState> load() async => current;
  @override
  Future<void> replace(AppState state) async => current = state;
  @override
  Future<void> save(AppState state) async => current = state;
}

class _MemAqsiSecrets implements AqsiSecretStore {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _MemTemplateStore implements LearnedShiftTemplateStore {
  final List<LearnedShiftTemplate> items = [];

  @override
  Directory? get directory => null;

  @override
  Future<List<LearnedShiftTemplate>> load() async => List.of(items);

  @override
  Future<void> save(LearnedShiftTemplate template) async {
    template.validate();
    final idx = items.indexWhere((t) => t.id == template.id);
    if (idx >= 0) {
      items[idx] = template;
    } else {
      items.add(template);
    }
  }

  @override
  Future<void> setAutoSync(String id, bool enabled) async {
    final idx = items.indexWhere((t) => t.id == id);
    if (idx < 0) throw const FormatException('Not found');
    final next = items[idx].copyWith(autoSync: enabled);
    next.validate();
    items[idx] = next;
  }

  @override
  Future<void> delete(String id) async {
    items.removeWhere((t) => t.id == id);
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ru_RU');
    await initializeDateFormatting('en_US');
  });

  group('LearnedShiftImporter parsing, validation, and network safety', () {
    test(
      'inspectSample detects nested fields across non-off rows and supports DD.MM.YYYY and minor amounts',
      () {
        final sample = jsonEncode({
          'payload': {
            'shifts': [
              {'day': '01.12.2026', 'shiftType': 'off'},
              {
                'day': '02.12.2026',
                'shiftType': 'worked',
                'money': {'amount': 450050},
                'team': {'colleagues': [' Анна Смирнова ', 'Олег', 'анна смирнова']},
              },
            ],
          },
        });

        final inspection = LearnedShiftImporter.inspectSample(
          sample,
          name: 'Test Service',
          endpoint: 'https://shifts.example.test/api/v1/shifts.json',
          payInMinor: true,
        );
        expect(inspection.rowCount, 2);
        expect(inspection.template.rowsPath, 'payload.shifts');
        expect(inspection.template.dateField, 'day');
        expect(inspection.template.statusField, 'shiftType');
        expect(inspection.template.payField, 'money.amount');
        expect(inspection.template.colleaguesField, 'team.colleagues');
        expect(inspection.candidatePaths, contains('money.amount'));

        final payload = LearnedShiftImporter.preview(sample, inspection.template);
        expect(payload.days, hasLength(2));
        expect(payload.days[0].status, 'off');
        expect(payload.days[1].dateIso, '2026-12-02');
        expect(payload.days[1].pay, 4500.50);
        expect(payload.days[1].onDuty, ['Анна Смирнова', 'Олег']);
      },
    );

    test(
      'rejects invalid endpoints, duplicate day rows, invalid dates, HTML, redirects, auth walls, and oversized JSON',
      () async {
        for (final badUrl in [
          'http://insecure.example.test/shifts.json',
          'https://user:pass@shifts.example.test/shifts.json',
          'https://shifts.example.test/shifts.json?token=secret',
          'https://shifts.example.test/shifts.json#invite=secret',
          'https://shifts.example.test/shifts.json#',
          'https://shifts.example.test/shifts.json?',
        ]) {
          expect(
            () => LearnedShiftImporter.endpointUri(badUrl),
            throwsA(isA<FormatException>()),
            reason: 'Expected rejection for $badUrl',
          );
        }

        const tpl = LearnedShiftTemplate(
          id: '11111111-1111-4111-8111-111111111111',
          name: 'Bad check',
          rowsPath: 'days',
          dateField: 'date',
          statusField: 'status',
          payField: 'pay',
        );

        // Duplicate dates in same sample
        expect(
          () => LearnedShiftImporter.preview(
            jsonEncode({
              'days': [
                {'date': '2026-12-10', 'status': 'work', 'pay': 1000},
                {'date': '2026-12-10', 'status': 'work', 'pay': 2000},
              ],
            }),
            tpl,
          ),
          throwsA(
            isA<LearnedImportException>()
                .having((e) => e.code, 'code', LearnedImportErrorCode.duplicateDay),
          ),
        );

        // Invalid date & negative pay
        expect(
          () => LearnedShiftImporter.preview(
            jsonEncode({
              'days': [
                {'date': '2026-02-30', 'status': 'work', 'pay': 1000},
              ],
            }),
            tpl,
          ),
          throwsA(
            isA<LearnedImportException>()
                .having((e) => e.code, 'code', LearnedImportErrorCode.invalidDateFormat),
          ),
        );
        expect(
          () => LearnedShiftImporter.preview(
            jsonEncode({
              'days': [
                {'date': '2026-12-10', 'status': 'work', 'pay': -10},
              ],
            }),
            tpl,
          ),
          throwsA(
            isA<LearnedImportException>()
                .having((e) => e.code, 'code', LearnedImportErrorCode.invalidPay),
          ),
        );

        // Redirects, auth walls, HTML, >1MiB rejected; NO AQSI headers sent
        await expectLater(
          LearnedShiftImporter.fetchJson(
            'https://other.example.test/api.json',
            client: MockClient((req) async {
              expect(req.followRedirects, isFalse);
              expect(req.headers.containsKey('cookie'), isFalse);
              expect(req.headers.containsKey('x-aqsi-tab'), isFalse);
              return http.Response('', 302, headers: {'location': 'https://evil.test/'});
            }),
          ),
          throwsA(
            isA<LearnedImportException>()
                .having((e) => e.code, 'code', LearnedImportErrorCode.redirectBlocked),
          ),
        );
        await expectLater(
          LearnedShiftImporter.fetchJson(
            'https://other.example.test/api.json',
            client: MockClient((_) async => http.Response('Unauthorized', 401)),
          ),
          throwsA(
            isA<LearnedImportException>()
                .having((e) => e.code, 'code', LearnedImportErrorCode.authRequired),
          ),
        );
        await expectLater(
          LearnedShiftImporter.fetchJson(
            'https://other.example.test/login',
            client: MockClient(
              (_) async => http.Response(
                '<html><body>Login</body></html>',
                200,
                headers: {'content-type': 'text/html'},
              ),
            ),
          ),
          throwsA(
            isA<LearnedImportException>()
                .having((e) => e.code, 'code', LearnedImportErrorCode.invalidContentType),
          ),
        );
        await expectLater(
          LearnedShiftImporter.fetchJson(
            'https://other.example.test/huge.json',
            client: MockClient(
              (_) async => http.Response(
                '{"x":"${'a' * (1024 * 1024 + 32)}"}',
                200,
                headers: {'content-type': 'application/json'},
              ),
            ),
          ),
          throwsA(
            isA<LearnedImportException>()
                .having((e) => e.code, 'code', LearnedImportErrorCode.payloadTooLarge),
          ),
        );
      },
    );

    test(
      'store persists templates without samples/tokens, protects against duplicates, toggles autoSync and deletes cleanly',
      () async {
        final dir = await Directory.systemTemp.createTemp('learned_store_test_');
        addTearDown(() => dir.delete(recursive: true));
        final store = LearnedShiftTemplateStore(directory: dir);

        const t1 = LearnedShiftTemplate(
          id: '11111111-1111-4111-8111-111111111111',
          name: 'Курьеры',
          endpoint: 'https://api.service-a.test/shifts.json',
          rowsPath: 'days',
          dateField: 'date',
          statusField: 'status',
          payField: 'pay',
          workplaceId: 'wp-1',
        );
        const t2 = LearnedShiftTemplate(
          id: '22222222-2222-4222-8222-222222222222',
          name: 'Офис',
          endpoint: 'https://api.service-b.test/shifts.json',
          rowsPath: 'records',
          dateField: 'date',
        );

        await store.save(t1);
        await store.save(t2);
        expect((await store.load()).length, 2);

        // Duplicate name or endpoint on same workplace rejected
        await expectLater(
          store.save(
            t1.copyWith(
              id: '33333333-3333-4333-8333-333333333333',
              endpoint: 'https://other.service-a.test/x.json',
            ),
          ),
          throwsA(
            isA<LearnedImportException>()
                .having((e) => e.code, 'code', LearnedImportErrorCode.duplicateTemplate),
          ),
        );
        await expectLater(
          store.save(
            t1.copyWith(
              id: '33333333-3333-4333-8333-333333333333',
              name: 'Другой',
            ),
          ),
          throwsA(
            isA<LearnedImportException>()
                .having((e) => e.code, 'code', LearnedImportErrorCode.duplicateTemplate),
          ),
        );

        // Enabling/disabling autoSync
        await store.setAutoSync(t1.id, true);
        expect((await store.load()).firstWhere((e) => e.id == t1.id).autoSync, isTrue);
        await store.setAutoSync(t1.id, false);
        expect((await store.load()).firstWhere((e) => e.id == t1.id).autoSync, isFalse);

        // Manual-only template without endpoint cannot enable autoSync
        await store.save(
          const LearnedShiftTemplate(
            id: '44444444-4444-4444-8444-444444444444',
            name: 'Ручной JSON',
            dateField: 'date',
          ),
        );
        await expectLater(
          store.setAutoSync('44444444-4444-4444-8444-444444444444', true),
          throwsA(isA<FormatException>()),
        );

        // Disk file stores metadata only (never cookies/samples/invite)
        final rawFile = await File('${dir.path}${Platform.pathSeparator}learned-shift-templates-v1.json').readAsString();
        expect(rawFile, isNot(contains('cookie')));

        await store.delete(t1.id);
        final remaining = await store.load();
        expect(remaining.map((e) => e.id), isNot(contains(t1.id)));
        expect(remaining.map((e) => e.id), contains(t2.id));
      },
    );
  });

  group('AppController learned source isolation, auto-sync consent, and network failure safety', () {
    test(
      'autoSync runs ONLY when consented, tolerates network failure without erasing offline data, and stays isolated from AQSI',
      () async {
        FlutterSecureStorage.setMockInitialValues({});
        final dir = await Directory.systemTemp.createTemp('learned_ctrl_test_');
        addTearDown(() => dir.delete(recursive: true));
        final store = LearnedShiftTemplateStore(directory: dir);

        final base = AppState.initial();
        final wp = Workplace(
          id: 'wp-1',
          name: 'Точка А',
          colorValue: 0xFF2563EB,
          schedule: base.schedule,
          payment: const PaymentSettings(
            dailyRateMinor: 350000,
            revenuePercent: 0,
            advanceDay: 30,
            salaryDay: 15,
          ),
        );
        final offlineShift = Shift(
          id: 'offline-1',
          date: DateTime(2026, 12, 1),
          kind: ShiftKind.scheduled,
          actualStart: DateTime(2026, 12, 1, 9),
          actualEnd: DateTime(2026, 12, 1, 21),
          colleagueIds: const [],
          revenueMinor: 0,
          earningsMinor: 350000,
          comment: 'Local shift',
          createdAt: DateTime(2026, 12, 1),
          updatedAt: DateTime(2026, 12, 1),
        );
        final aqsiShift = Shift(
          id: 'aqsi:2026-12-02:main',
          date: DateTime(2026, 12, 2),
          kind: ShiftKind.scheduled,
          actualStart: DateTime(2026, 12, 2, 9),
          actualEnd: DateTime(2026, 12, 2, 21),
          colleagueIds: const [],
          revenueMinor: 0,
          earningsMinor: 400000,
          comment: 'AQSI shift',
          createdAt: DateTime(2026, 12, 2),
          updatedAt: DateTime(2026, 12, 2),
          origin: DataOrigin.online,
          externalId: 'aqsi:2026-12-02:main',
        );

        final tplOptOut = const LearnedShiftTemplate(
          id: 'aaaa1111-1111-4111-8111-111111111111',
          name: 'OptOutSvc',
          endpoint: 'https://optout.example.test/shifts.json',
          rowsPath: 'days',
          dateField: 'date',
          statusField: 'status',
          payField: 'pay',
          workplaceId: 'wp-1',
          autoSync: false,
        );
        final tplAuto = const LearnedShiftTemplate(
          id: 'bbbb2222-2222-4222-8222-222222222222',
          name: 'AutoSvc',
          endpoint: 'https://auto.example.test/shifts.json',
          rowsPath: 'days',
          dateField: 'date',
          statusField: 'status',
          payField: 'pay',
          workplaceId: 'wp-1',
          autoSync: true,
        );
        await store.save(tplOptOut);
        await store.save(tplAuto);

        final calledUrls = <String>[];
        var shouldFailNetwork = false;
        var fetchCompleter = Completer<void>();
        final repo = _MemRepo(
          base.copyWith(
            settings: base.settings.copyWith(
              aqsiOriginUrl: 'https://aqsi.example.test',
              featureModules: const FeatureModules(multiWorkplaceEnabled: true),
            ),
            workplaces: [wp],
            shifts: [offlineShift, aqsiShift],
          ),
        );

        final aqsiSecrets = _MemAqsiSecrets();
        await aqsiSecrets.write(
          'aperture_grafik_aqsi_session_v1',
          jsonEncode({
            'origin': 'https://aqsi.example.test',
            'cookies': {'sid': 'secret-aqsi'},
            'tab': 'aqsi-tab',
          }),
        );
        final controller = AppController(
          repo,
          appLockService: AppLockService(),
          aqsiSyncService: AqsiSyncService(secretStore: aqsiSecrets),
          learnedTemplateStore: store,
          learnedJsonFetcher: (url) async {
            calledUrls.add(url);
            try {
              if (shouldFailNetwork) {
                throw const LearnedImportException(
                  LearnedImportErrorCode.networkTimeout,
                  'Timeout',
                );
              }
              return jsonEncode({
                'days': [
                  {'date': '2026-12-03', 'status': 'work', 'pay': 5100},
                ],
              });
            } finally {
              if (!fetchCompleter.isCompleted) fetchCompleter.complete();
            }
          },
        );
        addTearDown(controller.dispose);
        // Constructor automatically invokes initialize(); wait deterministically for auto-sync + import.
        await fetchCompleter.future.timeout(const Duration(seconds: 2));
        await controller.waitForLearnedAutoSync();

        // Only opted-in autoSync template was fetched
        expect(calledUrls, ['https://auto.example.test/shifts.json']);
        expect(
          repo.current.shifts.any(
            (s) => s.externalId == 'learned:${tplAuto.id}:2026-12-03:wp-1',
          ),
          isTrue,
        );

        // Repeat import updates idempotently (zero duplicate shifts)
        await controller.syncLearnedTemplate(
          tplAuto,
          manualRawJson: jsonEncode({
            'days': [
              {'date': '2026-12-03', 'status': 'work', 'pay': 5300},
            ],
          }),
        );
        final matchedAuto = repo.current.shifts
            .where((s) => s.externalId == 'learned:${tplAuto.id}:2026-12-03:wp-1')
            .toList();
        expect(matchedAuto, hasLength(1));
        expect(matchedAuto.single.earningsMinor, 530000);

        // Disconnecting AQSI with removeOnlineShifts:true MUST keep learned & offline shifts!
        await controller.disconnectAqsi(removeOnlineShifts: true);
        expect(repo.current.shifts.any((s) => s.id == 'offline-1'), isTrue);
        expect(
          repo.current.shifts.any((s) => s.id == 'aqsi:2026-12-02:main'),
          isFalse,
        );
        expect(
          repo.current.shifts.any(
            (s) => s.externalId == 'learned:${tplAuto.id}:2026-12-03:wp-1',
          ),
          isTrue,
        );

        // Network failure on re-init never wipes offline or already-cached learned shifts
        shouldFailNetwork = true;
        fetchCompleter = Completer<void>();
        await controller.initialize();
        await fetchCompleter.future.timeout(const Duration(seconds: 2));
        await controller.waitForLearnedAutoSync();
        expect(repo.current.shifts.any((s) => s.id == 'offline-1'), isTrue);
        expect(
          repo.current.shifts.any(
            (s) => s.externalId == 'learned:${tplAuto.id}:2026-12-03:wp-1',
          ),
          isTrue,
        );

        // Deleting learned template with removeShifts:true removes ONLY that template's shifts
        await controller.deleteLearnedTemplate(tplAuto.id, removeShifts: true);
        expect((await store.load()).map((t) => t.id), [tplOptOut.id]);
        expect(
          repo.current.shifts.any(
            (s) => s.externalId?.startsWith('learned:${tplAuto.id}:') ?? false,
          ),
          isFalse,
        );
        expect(repo.current.shifts.any((s) => s.id == 'offline-1'), isTrue);
      },
    );
  });

  group('LearnedShiftSheet interactive UI, consent, delete & 360dp 1.3x layout', () {
    testWidgets(
      'analyzes sample, previews, saves/imports, requires auto-sync consent and deletes cleanly at 360dp 1.3x',
      (tester) async {
        FlutterSecureStorage.setMockInitialValues({});
        tester.view.physicalSize = const Size(720, 1280);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = _MemTemplateStore();
        final repo = _MemRepo(
          AppState.initial().copyWith(
            settings: AppState.initial().settings.copyWith(
              language: AppLanguage.russian,
            ),
          ),
        );

        final container = ProviderContainer(
          overrides: [
            appRepositoryProvider.overrideWithValue(repo),
            learnedTemplateStoreProvider.overrideWithValue(store),
            aqsiSyncServiceProvider.overrideWithValue(
              AqsiSyncService(secretStore: _MemAqsiSecrets()),
            ),
            learnedJsonFetcherProvider.overrideWithValue(
              (_) async => jsonEncode({
                'days': [
                  {'date': '2026-12-12', 'status': 'work', 'pay': 4100},
                ],
              }),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.forMode(AppThemeMode.standard),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => Center(
                    child: ElevatedButton(
                      onPressed: () => showLearnedShiftSheet(context, ref),
                      child: const Text('OPEN_LEARNED'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('OPEN_LEARNED'));
        await tester.pumpAndSettle();

        expect(find.text('Режим обучения (другие сервисы)'), findsOneWidget);

        // Fill service name, endpoint, and sample JSON then detect + preview + save & import
        final fields = find.byType(TextField);
        await tester.enterText(fields.at(0), 'Тестовый портал');
        await tester.enterText(fields.at(1), 'https://portal.example.test/api.json');
        await tester.enterText(
          fields.at(2),
          jsonEncode({
            'records': [
              {
                'date': '2026-12-12',
                'status': 'work',
                'pay': 480000,
                'onDuty': ['Сергей К.'],
              },
            ],
          }),
        );
        await tester.pump();

        await tester.ensureVisible(find.text('Распознать поля'));
        await tester.tap(find.text('Распознать поля'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Найдено записей: 1'), findsOneWidget);

        await tester.ensureVisible(find.text('Сумма в копейках (÷100)'));
        await tester.tap(find.text('Сумма в копейках (÷100)'));
        await tester.pump();

        await tester.ensureVisible(find.text('Проверить предпросмотр'));
        await tester.tap(find.text('Проверить предпросмотр'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Предпросмотр (1 см.):'), findsOneWidget);

        await tester.ensureVisible(find.text('Сохранить и импортировать'));
        await tester.tap(find.text('Сохранить и импортировать'));
        await tester.pumpAndSettle();
        expect(repo.current.shifts, hasLength(1));
        expect(repo.current.shifts.single.earningsMinor, 480000);
        expect(
          repo.current.shifts.single.externalId,
          startsWith('learned:'),
        );

        // Enable autoSync: cancel leaves false; allow turns true
        final savedTemplates = await store.load();
        expect(savedTemplates, hasLength(1));
        expect(savedTemplates.single.autoSync, isFalse);

        final switchFinder = find.widgetWithText(
          SwitchListTile,
          'Автообновление при запуске',
        );
        await tester.ensureVisible(switchFinder);
        await tester.pumpAndSettle();
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();
        expect(find.text('Включить автообновление при запуске?'), findsOneWidget);
        await tester.tap(find.text('Отмена'));
        await tester.pumpAndSettle();
        expect((await store.load()).single.autoSync, isFalse);

        await tester.ensureVisible(switchFinder);
        await tester.pumpAndSettle();
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Разрешить'));
        await tester.pumpAndSettle();
        expect((await store.load()).single.autoSync, isTrue);

        // Delete template with shifts
        await tester.ensureVisible(find.text('Удалить'));
        await tester.tap(find.text('Удалить'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Удалить шаблон и его смены'));
        await tester.pumpAndSettle();
        expect(await store.load(), isEmpty);
        expect(repo.current.shifts, isEmpty);

        // Assert 0 exceptions and 0 squished text on 360dp @ 1.3x
        expect(tester.takeException(), isNull);
        for (final element in find.byType(RichText).evaluate()) {
          final ro = element.renderObject;
          if (ro is RenderParagraph && ro.hasSize) {
            final txt = ro.text.toPlainText().trim();
            if (txt.length >= 5) {
              expect(
                ro.size.width,
                greaterThanOrEqualTo(24.0),
                reason: 'LearnedShiftSheet squished text: "$txt"',
              );
            }
          }
        }
      },
    );
  });
}
