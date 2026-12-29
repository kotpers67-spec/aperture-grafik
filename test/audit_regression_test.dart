import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aperture_grafik/application/app_controller.dart';
import 'package:aperture_grafik/core/notifications/notification_service.dart';
import 'package:aperture_grafik/core/security/app_lock_service.dart';
import 'package:aperture_grafik/core/sync/aqsi_sync_service.dart';
import 'package:aperture_grafik/data/app_repository.dart';
import 'package:aperture_grafik/domain/models.dart';
import 'package:aperture_grafik/domain/update_backup_service.dart';
import 'package:aperture_grafik/domain/update_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:local_auth/local_auth.dart';
// ignore: depend_on_referenced_packages
import 'package:local_auth_platform_interface/types/auth_messages.dart';

class _FakeLocalAuth implements LocalAuthentication {
  _FakeLocalAuth({
    this.canCheck = true,
    this.deviceSupported = true,
    this.enrolled = const [],
  });

  bool canCheck;
  bool deviceSupported;
  List<BiometricType> enrolled;

  @override
  Future<bool> get canCheckBiometrics async => canCheck;

  @override
  Future<bool> isDeviceSupported() async => deviceSupported;

  @override
  Future<List<BiometricType>> getAvailableBiometrics() async => enrolled;

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<AuthMessages> authMessages = const [],
    AuthenticationOptions options = const AuthenticationOptions(),
  }) async => true;

  @override
  Future<bool> stopAuthentication() async => true;
}

class _MemoryAppRepository implements AppRepository {
  _MemoryAppRepository(this.current);

  AppState current;
  int saveCount = 0;
  int replaceCount = 0;

  @override
  Future<AppState> load() async => current;

  @override
  Future<void> save(AppState state) async {
    saveCount++;
    current = state;
  }

  @override
  Future<void> replace(AppState state) async {
    replaceCount++;
    current = state;
  }
}

class _ControllableSlowRepository extends _MemoryAppRepository {
  _ControllableSlowRepository(super.current);

  Completer<void>? nextSaveGate;
  bool failNextSave = false;

  @override
  Future<void> save(AppState state) async {
    final gate = nextSaveGate;
    if (gate != null) {
      nextSaveGate = null;
      await gate.future;
    }
    if (failNextSave) {
      failNextSave = false;
      throw StateError('simulated save error');
    }
    await super.save(state);
  }
}

class _InMemoryAqsiSecretStore implements AqsiSecretStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);
}

AppState _baseState({
  PaymentSettings? payment,
  Schedule? schedule,
  List<Shift> shifts = const [],
  List<Payout> payouts = const [],
}) => AppState(
  settings: const AppSettings(
    language: AppLanguage.russian,
    currency: Currency.rub,
    themeMode: AppThemeMode.standard,
    onboardingComplete: true,
    notificationsEnabled: true,
    payoutNotificationsEnabled: true,
  ),
  schedule:
      schedule ??
      Schedule(
        type: ScheduleType.twoTwo,
        anchorDate: DateTime(2026, 5, 1),
        weekdays: const {},
        start: const WorkTime(9, 0),
        end: const WorkTime(21, 0),
      ),
  payment:
      payment ??
      const PaymentSettings(
        dailyRateMinor: 300000,
        revenuePercent: 5,
        advanceDay: 15,
        salaryDay: 30,
      ),
  colleagues: const [],
  shifts: shifts,
  payouts: payouts,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase A - AppLockService security & backoff', () {
    test(
      'stores PBKDF2-HMAC-SHA256 v2 payload atomically in single key',
      () async {
        final backing = <String, String>{};
        FlutterSecureStorage.setMockInitialValues(backing);
        const storage = FlutterSecureStorage();
        final service = AppLockService(storage: storage);

        await service.setPin('1357');
        expect(await service.hasPin(), isTrue);
        expect(await service.verifyPin('1357'), isTrue);
        expect(await service.verifyPin('0000'), isFalse);

        final raw = await storage.read(key: 'aperture_grafik_pin_record_v2');
        expect(raw, isNotNull);
        final decoded = jsonDecode(raw!) as Map<String, dynamic>;
        expect(decoded['v'], 2);
        expect((decoded['salt'] as String).isNotEmpty, isTrue);
        final hash = decoded['hash'] as String;
        expect(hash, startsWith('v2:10000:'));
        expect(hash.split(':').last.length, 64);
      },
    );

    test('transparently verifies and upgrades legacy v1 SHA-256 PIN', () async {
      const legacySalt = 'legacy-salt-123';
      final legacyHash = sha256
          .convert(utf8.encode('$legacySalt:2468'))
          .toString();
      FlutterSecureStorage.setMockInitialValues({
        'aperture_grafik_pin_salt_v1': legacySalt,
        'aperture_grafik_pin_hash_v1': legacyHash,
      });
      const storage = FlutterSecureStorage();
      final service = AppLockService(storage: storage);

      expect(await service.hasPin(), isTrue);
      expect(await service.verifyPin('9999'), isFalse);
      expect(await service.verifyPin('2468'), isTrue);

      final v2Raw = await storage.read(key: 'aperture_grafik_pin_record_v2');
      expect(v2Raw, isNotNull);
      final decoded = jsonDecode(v2Raw!) as Map<String, dynamic>;
      expect(decoded['hash'], startsWith('v2:10000:'));
      expect(await storage.read(key: 'aperture_grafik_pin_hash_v1'), isNull);
      expect(await storage.read(key: 'aperture_grafik_pin_salt_v1'), isNull);
      expect(await service.verifyPin('2468'), isTrue);
    });

    test(
      'enforces persistent lockout backoff (30s -> 60s -> 300s) and resets on valid PIN',
      () async {
        var now = DateTime(2026, 12, 1, 12, 0, 0);
        FlutterSecureStorage.setMockInitialValues({});
        final service = AppLockService(
          storage: const FlutterSecureStorage(),
          now: () => now,
        );
        await service.setPin('4321');

        for (var i = 0; i < 4; i++) {
          expect(await service.verifyPin('1111'), isFalse);
          expect(await service.lockoutRemaining(), Duration.zero);
        }

        // 5th failure triggers 30s lockout
        expect(await service.verifyPin('1111'), isFalse);
        expect(await service.lockoutRemaining(), const Duration(seconds: 30));
        // Correct PIN is rejected while locked out
        expect(await service.verifyPin('4321'), isFalse);

        // Advance 31s -> 6th failure triggers 60s lockout
        now = now.add(const Duration(seconds: 31));
        expect(await service.lockoutRemaining(), Duration.zero);
        expect(await service.verifyPin('1111'), isFalse);
        expect(await service.lockoutRemaining(), const Duration(seconds: 60));

        // Advance 61s -> 7th failure triggers 300s lockout
        now = now.add(const Duration(seconds: 61));
        expect(await service.verifyPin('1111'), isFalse);
        expect(await service.lockoutRemaining(), const Duration(seconds: 300));

        // Advance 301s -> valid PIN succeeds and clears lockout
        now = now.add(const Duration(seconds: 301));
        expect(await service.verifyPin('4321'), isTrue);
        expect(await service.lockoutRemaining(), Duration.zero);
      },
    );

    test(
      'canUseBiometrics requires enrolled biometrics while canAuthenticateDevice reflects device lock',
      () async {
        final pinOnlyDevice = AppLockService(
          localAuth: _FakeLocalAuth(
            canCheck: true,
            deviceSupported: true,
            enrolled: const [],
          ),
        );
        expect(await pinOnlyDevice.canUseBiometrics(), isFalse);
        expect(await pinOnlyDevice.canAuthenticateDevice(), isTrue);

        final bioDevice = AppLockService(
          localAuth: _FakeLocalAuth(
            canCheck: true,
            deviceSupported: true,
            enrolled: const [BiometricType.fingerprint],
          ),
        );
        expect(await bioDevice.canUseBiometrics(), isTrue);
      },
    );
  });

  group('Phase A - NotificationService audit fixes', () {
    test(
      'hasRecordedPayout does not apply late-advance shift to monthly cycle and resolves weekend boundary payouts',
      () {
        final monthlyState = _baseState(
          payment: const PaymentSettings(
            dailyRateMinor: 300000,
            revenuePercent: 0,
            advanceDay: 30,
            salaryDay: 15,
            payoutCycle: PayoutCycle.monthly,
          ),
          payouts: [
            Payout(
              id: 'p-monthly',
              date: DateTime(2026, 5, 15),
              kind: PayoutKind.salary,
              amountMinor: 5000000,
              comment: '',
              createdAt: DateTime(2026, 5, 15),
              updatedAt: DateTime(2026, 5, 15),
            ),
          ],
        );
        expect(
          NotificationService.hasRecordedPayout(
            monthlyState,
            PayoutKind.salary,
            2026,
            5,
          ),
          isTrue,
        );
        expect(
          NotificationService.hasRecordedPayout(
            monthlyState,
            PayoutKind.salary,
            2026,
            4,
          ),
          isFalse,
        );

        final boundaryState = _baseState(
          payment: const PaymentSettings(
            dailyRateMinor: 300000,
            revenuePercent: 0,
            advanceDay: 15,
            salaryDay: 1,
            payoutCycle: PayoutCycle.twiceMonthly,
            shiftWeekendPayout: true,
          ),
          payouts: [
            Payout(
              id: 'p-boundary',
              date: DateTime(2026, 1, 30), // shifted from Sunday 2026-02-01
              kind: PayoutKind.salary,
              amountMinor: 5000000,
              comment: '',
              createdAt: DateTime(2026, 1, 30),
              updatedAt: DateTime(2026, 1, 30),
            ),
          ],
        );
        expect(
          NotificationService.hasRecordedPayout(
            boundaryState,
            PayoutKind.salary,
            2026,
            1,
          ),
          isTrue,
        );
        expect(
          NotificationService.hasRecordedPayout(
            boundaryState,
            PayoutKind.salary,
            2026,
            2,
          ),
          isFalse,
        );
      },
    );

    test(
      'non-working shifts (vacation/sickLeave/dayOff/swap/missed) suppress end-of-shift reminders',
      () {
        for (final kind in const [
          ShiftKind.vacation,
          ShiftKind.sickLeave,
          ShiftKind.dayOff,
          ShiftKind.swap,
          ShiftKind.missed,
        ]) {
          final state = _baseState(
            schedule: Schedule(
              type: ScheduleType.twoTwo,
              anchorDate: DateTime(2026, 5, 1),
              weekdays: const {},
              start: const WorkTime(9, 0),
              end: const WorkTime(21, 0),
            ),
            shifts: [
              Shift(
                id: 's-${kind.name}',
                date: DateTime(2026, 5, 1),
                kind: kind,
                actualStart: DateTime(2026, 5, 1, 9),
                actualEnd: DateTime(2026, 5, 1, 21),
                colleagueIds: const [],
                revenueMinor: 0,
                earningsMinor: 0,
                comment: '',
                createdAt: DateTime(2026, 5, 1),
                updatedAt: DateTime(2026, 5, 1),
              ),
            ],
          );

          final nextEnd = NotificationService.instance
              .nextIncompleteShiftEndForTest(
                state,
                DateTime(2026, 5, 1, 22, 0),
              );
          expect(nextEnd, DateTime(2026, 5, 2, 21, 0));
        }
      },
    );
  });

  group('Phase A - UpdateService & UpdateBackupService', () {
    test(
      'backup inspection counts records without modifying snapshots',
      () async {
        final dir = await Directory.systemTemp.createTemp('recovery_inspect_');
        addTearDown(() => dir.delete(recursive: true));
        const service = UpdateBackupService();
        final complete = await service.createBackup(
          documentsDirectory: dir,
          contents: _baseState().toBackupJson(),
        );
        final before = await complete.readAsString();
        final invalid = await service.createBackup(
          documentsDirectory: dir,
          contents: '{}',
        );
        final result = await service.inspectBackups(documentsDirectory: dir);
        expect(result.length, 2);
        expect(result.where((s) => s.valid).single.shiftCount, 0);
        expect(result.where((s) => !s.valid).single.file.path, invalid.path);
        expect(await complete.readAsString(), before);
        expect(await invalid.readAsString(), '{}');
      },
    );
    test(
      'checkForUpdatesResult handles Android version without +build and differentiates error vs up-to-date',
      () async {
        const releaseJson = '''
      {
        "tag_name": "v0.6.3+28",
        "body": "Release notes",
        "published_at": "2026-12-01T10:00:00Z",
        "assets": [{"name": "aperture-grafik.apk", "size": 69577984, "browser_download_url": "https://github.com/kotpers67-spec/aperture-grafik/releases/download/v0.6.3+28/aperture-grafik.apk"}]
      }
      ''';

        final okClient = MockClient(
          (_) async => http.Response(
            releaseJson,
            200,
            headers: {'content-type': 'application/json'},
          ),
        );
        const service = UpdateService();

        final sameWithoutBuild = await service.checkForUpdatesResult(
          currentVersion: '0.6.3',
          client: okClient,
        );
        expect(sameWithoutBuild.status, UpdateCheckStatus.upToDate);
        expect(sameWithoutBuild.isUpToDate, isTrue);
        expect(sameWithoutBuild.release?.isNewer, isFalse);

        final olderBuild = await service.checkForUpdatesResult(
          currentVersion: '0.6.3',
          currentBuildNumber: '27',
          client: okClient,
        );
        expect(olderBuild.status, UpdateCheckStatus.updateAvailable);
        expect(olderBuild.isUpdateAvailable, isTrue);
        expect(olderBuild.release?.isNewer, isTrue);

        final errClient = MockClient((_) async => http.Response('Oops', 503));
        final errResult = await service.checkForUpdatesResult(
          currentVersion: '0.6.3',
          client: errClient,
        );
        expect(errResult.status, UpdateCheckStatus.error);
        expect(errResult.hasError, isTrue);
        expect(errResult.statusCode, 503);
        expect(errResult.release, isNull);
      },
    );

    test(
      'UpdateBackupService rejects valid JSON that is not a JSON object',
      () async {
        final dir = await Directory.systemTemp.createTemp('audit_backup_map_');
        addTearDown(() => dir.delete(recursive: true));
        const service = UpdateBackupService();

        for (final bad in ['[]', '123', '"hello"', 'true', 'null']) {
          await expectLater(
            service.createBackup(documentsDirectory: dir, contents: bad),
            throwsFormatException,
          );
        }
      },
    );
  });

  group('Phase B - AppController race serialization, cleanup & AQSI merge', () {
    test(
      'show all shifts clears both filters without changing records',
      () async {
        final initial = _baseState().copyWith(
          settings: _baseState().settings.copyWith(
            activeWorkplaceId: 'test-workplace',
            dataVisibilityMode: DataVisibilityMode.onlineOnly,
          ),
        );
        final repo = _MemoryAppRepository(initial);
        FlutterSecureStorage.setMockInitialValues({});
        final controller = AppController(
          repo,
          appLockService: AppLockService(),
          aqsiSyncService: AqsiSyncService(
            secretStore: _InMemoryAqsiSecretStore(),
          ),
        );
        addTearDown(controller.dispose);
        await controller.initialize();
        expect(await controller.showAllShiftData(), isTrue);
        expect(repo.current.settings.activeWorkplaceId, isNull);
        expect(
          repo.current.settings.dataVisibilityMode,
          DataVisibilityMode.combined,
        );
        expect(repo.current.shifts, initial.shifts);
      },
    );
    test(
      'serializes _save vs importBackup and returns bool on save failure',
      () async {
        final initial = _baseState();
        final repo = _ControllableSlowRepository(initial);
        final lockStorage = _InMemoryAqsiSecretStore();
        FlutterSecureStorage.setMockInitialValues({});
        final controller = AppController(
          repo,
          appLockService: AppLockService(),
          aqsiSyncService: AqsiSyncService(secretStore: lockStorage),
        );
        addTearDown(controller.dispose);
        await controller.initialize();

        // Slow save in flight while importBackup is queued behind it
        final gate = Completer<void>();
        repo.nextSaveGate = gate;
        final slowShiftFuture = controller.saveShift(
          date: DateTime(2026, 6, 1),
          kind: ShiftKind.scheduled,
          start: DateTime(2026, 6, 1, 9),
          end: DateTime(2026, 6, 1, 21),
          colleagueIds: const [],
          revenueMinor: 0,
          comment: 'Old before import',
        );

        final backupState = _baseState().copyWith(
          settings: _baseState().settings.copyWith(
            language: AppLanguage.english,
            appLockEnabled: true, // No local PIN -> must be sanitized to false
          ),
          colleagues: [
            Colleague(
              id: 'c-imported',
              name: 'Imported Colleague',
              colorValue: 0xFF2F80ED,
              createdAt: DateTime(2026, 6, 1),
              updatedAt: DateTime(2026, 6, 1),
            ),
          ],
        );
        final importFuture = controller.importBackup(
          backupState.toBackupJson(),
        );
        await Future<void>.delayed(Duration.zero);
        // importBackup must wait until slowSave completes
        expect(repo.replaceCount, 0);
        gate.complete();

        expect(await slowShiftFuture, isTrue);
        await importFuture;

        expect(repo.replaceCount, 1);
        expect(
          controller.state.requireValue.settings.language,
          AppLanguage.english,
        );
        expect(controller.state.requireValue.settings.appLockEnabled, isFalse);
        expect(controller.state.requireValue.shifts, isEmpty);
        expect(
          controller.state.requireValue.colleagues.single.id,
          'c-imported',
        );

        // Failed save returns false so UI won't clear timer
        repo.failNextSave = true;
        final failedSave = await controller.saveShift(
          date: DateTime(2026, 6, 2),
          kind: ShiftKind.extra,
          start: DateTime(2026, 6, 2, 9),
          end: DateTime(2026, 6, 2, 21),
          colleagueIds: const [],
          revenueMinor: 0,
          comment: 'Should fail',
        );
        expect(failedSave, isFalse);
        expect(controller.state.requireValue.shifts, isEmpty);
      },
    );

    test(
      'deleteWorkplace cleans recurringExpenses, activeShiftTimer, activeWorkplaceId and preserves index on update',
      () async {
        final wp1 = Workplace(
          id: 'wp-1',
          name: 'Coffee 1',
          colorValue: 0xFF2F80ED,
          schedule: _baseState().schedule,
          payment: _baseState().payment,
        );
        final wp2 = Workplace(
          id: 'wp-2',
          name: 'Coffee 2',
          colorValue: 0xFF27AE60,
          schedule: _baseState().schedule,
          payment: _baseState().payment,
        );
        final initial = _baseState().copyWith(
          settings: _baseState().settings.copyWith(
            activeWorkplaceId: 'wp-1',
            activeShiftTimer: ActiveShiftTimer(
              id: 't1',
              startedAt: DateTime(2026, 6, 5, 9),
              workplaceId: 'wp-1',
            ),
          ),
          workplaces: [wp1, wp2],
          recurringExpenses: const [
            RecurringExpenseRule(
              id: 'r-wp1',
              title: 'Lunch wp1',
              category: ExpenseCategory.food,
              amountMinor: 30000,
              frequency: RecurringExpenseFrequency.perShift,
              workplaceId: 'wp-1',
            ),
            RecurringExpenseRule(
              id: 'r-global',
              title: 'Phone',
              category: ExpenseCategory.other,
              amountMinor: 50000,
              frequency: RecurringExpenseFrequency.monthly,
              workplaceId: null,
            ),
          ],
        );
        final controller = AppController(_MemoryAppRepository(initial));
        addTearDown(controller.dispose);
        await controller.initialize();

        // Updating wp1 keeps it at index 0 instead of appending to end
        await controller.saveWorkplace(
          id: 'wp-1',
          name: 'Coffee 1 Renamed',
          colorValue: wp1.colorValue,
          schedule: wp1.schedule,
          payment: wp1.payment,
        );
        expect(
          controller.state.requireValue.workplaces.map((w) => w.id).toList(),
          ['wp-1', 'wp-2'],
        );

        // Archiving active workplace clears activeWorkplaceId
        await controller.saveWorkplace(
          id: 'wp-1',
          name: 'Coffee 1 Renamed',
          colorValue: wp1.colorValue,
          schedule: wp1.schedule,
          payment: wp1.payment,
          archived: true,
        );
        expect(
          controller.state.requireValue.settings.activeWorkplaceId,
          isNull,
        );

        // Deleting wp-1 removes r-wp1 and clears activeShiftTimer belonging to wp-1
        await controller.deleteWorkplace('wp-1');
        final afterDelete = controller.state.requireValue;
        expect(afterDelete.workplaces.map((w) => w.id).toList(), ['wp-2']);
        expect(afterDelete.recurringExpenses.map((r) => r.id).toList(), [
          'r-global',
        ]);
        expect(afterDelete.settings.activeShiftTimer, isNull);
      },
    );

    test(
      'split shifts create distinct per-shift auto-expenses and deleting or making shift non-working cleans them up',
      () async {
        final initial = _baseState().copyWith(
          recurringExpenses: const [
            RecurringExpenseRule(
              id: 'meal',
              title: 'Meal',
              category: ExpenseCategory.food,
              amountMinor: 20000,
              frequency: RecurringExpenseFrequency.perShift,
            ),
          ],
        );
        final controller = AppController(_MemoryAppRepository(initial));
        addTearDown(controller.dispose);
        await controller.initialize();

        final day = DateTime(2026, 6, 10);
        await controller.saveShift(
          date: day,
          kind: ShiftKind.scheduled,
          start: DateTime(2026, 6, 10, 9),
          end: DateTime(2026, 6, 10, 14),
          colleagueIds: const [],
          revenueMinor: 0,
          comment: 'Morning',
        );
        await controller.saveShift(
          date: day,
          kind: ShiftKind.extra,
          start: DateTime(2026, 6, 10, 16),
          end: DateTime(2026, 6, 10, 21),
          colleagueIds: const [],
          revenueMinor: 0,
          comment: 'Evening',
        );

        final shifts = controller.state.requireValue.shifts;
        expect(shifts, hasLength(2));
        expect(controller.state.requireValue.expenses, hasLength(2));

        // Turning one shift into dayOff removes only its auto-expense
        final morning = shifts.firstWhere((s) => s.comment == 'Morning');
        await controller.saveShift(
          id: morning.id,
          date: day,
          kind: ShiftKind.dayOff,
          start: morning.actualStart,
          end: morning.actualEnd,
          colleagueIds: const [],
          revenueMinor: 0,
          comment: 'Morning off',
        );
        expect(controller.state.requireValue.expenses, hasLength(1));

        // Deleting the remaining working shift removes its auto-expense too
        final evening = controller.state.requireValue.shifts.firstWhere(
          (s) => s.comment == 'Evening',
        );
        await controller.deleteShift(evening.id);
        expect(controller.state.requireValue.expenses, isEmpty);
      },
    );

    test(
      'recalculateShiftsForPayout supports hourly salary mode proportionally by durationHours',
      () async {
        final d1 = DateTime(2026, 5, 4);
        final d2 = DateTime(2026, 5, 5);
        final payout = Payout(
          id: 'p-hourly',
          date: DateTime(2026, 5, 15),
          kind: PayoutKind.salary,
          amountMinor:
              120000, // 1200 RUB for 12 total hours -> 100 RUB/h (10000 minor)
          comment: '',
          createdAt: d2,
          updatedAt: d2,
        );
        final state = _baseState(
          payment: const PaymentSettings(
            dailyRateMinor: 0,
            hourlyRateMinor: 8000,
            revenuePercent: 0,
            trackRevenue: false,
            salaryMode: SalaryCalculationMode.hourly,
            payoutCycle: PayoutCycle.monthly,
            advanceDay: 30,
            salaryDay: 15,
          ),
          shifts: [
            Shift(
              id: 'h4',
              date: d1,
              kind: ShiftKind.scheduled,
              actualStart: DateTime(2026, 5, 4, 9),
              actualEnd: DateTime(2026, 5, 4, 13), // 4h
              colleagueIds: const [],
              revenueMinor: 0,
              earningsMinor: 32000,
              comment: '',
              createdAt: d1,
              updatedAt: d1,
            ),
            Shift(
              id: 'h8',
              date: d2,
              kind: ShiftKind.scheduled,
              actualStart: DateTime(2026, 5, 5, 9),
              actualEnd: DateTime(2026, 5, 5, 17), // 8h
              colleagueIds: const [],
              revenueMinor: 0,
              earningsMinor: 64000,
              comment: '',
              createdAt: d2,
              updatedAt: d2,
            ),
          ],
          payouts: [payout],
        );
        final controller = AppController(_MemoryAppRepository(state));
        addTearDown(controller.dispose);
        await controller.initialize();

        final newHourlyRate = await controller.recalculateShiftsForPayout(
          payout: payout,
          actualAmountMinor: 120000,
        );
        expect(newHourlyRate, 10000);
        final updated = controller.state.requireValue.shifts;
        expect(updated.singleWhere((s) => s.id == 'h4').earningsMinor, 40000);
        expect(updated.singleWhere((s) => s.id == 'h8').earningsMinor, 80000);
      },
    );

    test(
      'AQSI connect/sync/disconnect preserves offline shifts and controls visibility cleanly',
      () async {
        final offlineShift = Shift(
          id: 'off-1',
          date: DateTime(2026, 6, 1),
          kind: ShiftKind.scheduled,
          actualStart: DateTime(2026, 6, 1, 9),
          actualEnd: DateTime(2026, 6, 1, 21),
          colleagueIds: const [],
          revenueMinor: 0,
          earningsMinor: 400000,
          comment: 'My manual shift',
          createdAt: DateTime(2026, 6, 1),
          updatedAt: DateTime(2026, 6, 1),
          origin: DataOrigin.offline,
        );
        const meJson = '''
      {
        "me": {"name": "Иван Петров", "role": "Бариста"},
        "today": "2026-06-05",
        "months": ["2026-06"],
        "days": [
          {"date": "2026-06-01", "status": "work", "planned": false, "pay": 2500},
          {"date": "2026-06-06", "status": "work", "planned": true, "base": 3000}
        ]
      }
      ''';
        final secretStore = _InMemoryAqsiSecretStore();
        final client = MockClient((request) async {
          if (request.url.path == '/accept') {
            return http.Response(
              '{"tab":"proof-1"}',
              200,
              headers: {
                'set-cookie': 'aqsi_sid=abc123; Path=/; HttpOnly',
                'content-type': 'application/json',
              },
            );
          }
          if (request.url.path == '/me') {
            return http.Response(
              meJson,
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/logout') {
            return http.Response('{}', 200);
          }
          return http.Response('Not found', 404);
        });

        final controller = AppController(
          _MemoryAppRepository(_baseState(shifts: [offlineShift])),
          aqsiSyncService: AqsiSyncService(
            httpClient: client,
            secretStore: secretStore,
          ),
        );
        addTearDown(controller.dispose);
        await controller.initialize();

        const invite =
            'https://aqsi.example.com/#invite=abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQ';
        final result = await controller.connectAqsiInvite(invite);
        expect(result.addedCount, 2);
        final afterConnect = controller.state.requireValue;
        expect(afterConnect.settings.onlineSyncEnabled, isTrue);
        expect(afterConnect.settings.aqsiStaffName, 'Иван Петров');
        // Offline shift on 2026-06-01 was NOT overwritten by online shift
        expect(
          afterConnect.shifts
              .where((s) => s.origin == DataOrigin.offline)
              .single
              .earningsMinor,
          400000,
        );
        // Planned online shift on 2026-06-06 keeps earningsMinor 0 until worked
        final plannedOnline = afterConnect.shifts.singleWhere(
          (s) => s.origin == DataOrigin.online && s.externalPlanned,
        );
        expect(plannedOnline.earningsMinor, 0);

        await controller.setDataVisibilityMode(DataVisibilityMode.offlineOnly);
        expect(
          controller.state.requireValue.settings.dataVisibilityMode,
          DataVisibilityMode.offlineOnly,
        );

        await controller.disconnectAqsi(removeOnlineShifts: true);
        final afterDisconnect = controller.state.requireValue;
        expect(afterDisconnect.settings.onlineSyncEnabled, isFalse);
        expect(
          afterDisconnect.shifts.where((s) => s.origin == DataOrigin.online),
          isEmpty,
        );
        expect(
          afterDisconnect.shifts.where((s) => s.origin == DataOrigin.offline),
          hasLength(1),
        );
      },
    );
  });
}
