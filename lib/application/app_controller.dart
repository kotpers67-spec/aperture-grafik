import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:uuid/uuid.dart';

import '../core/platform/home_widget_bridge.dart';
import '../core/security/app_lock_service.dart';
import '../core/sync/aqsi_sync_service.dart';
import '../core/sync/learned_shift_import.dart';
import '../data/app_repository.dart';
import '../data/sqlite_app_repository.dart';
import '../domain/finance_service.dart';
import '../domain/models.dart';
import '../domain/shift_reminder_target.dart';

final appRepositoryProvider = Provider<AppRepository>(
  (ref) => SqliteAppRepository(),
);

final aqsiSyncServiceProvider = Provider<AqsiSyncService>(
  (ref) => AqsiSyncService(),
);

final learnedTemplateStoreProvider = Provider<LearnedShiftTemplateStore>(
  (ref) => const LearnedShiftTemplateStore(),
);

final learnedJsonFetcherProvider = Provider<Future<String> Function(String)>(
  (ref) => LearnedShiftImporter.fetchJson,
);

final appSaveErrorProvider = NotifierProvider<AppSaveErrorNotifier, Object?>(
  AppSaveErrorNotifier.new,
);

class AppSaveErrorNotifier extends Notifier<Object?> {
  @override
  Object? build() => null;

  void report(Object? error) => state = error;
}

final appControllerProvider =
    StateNotifierProvider<AppController, AsyncValue<AppState>>(
      (ref) => AppController(
        ref.read(appRepositoryProvider),
        onSaveError: ref.read(appSaveErrorProvider.notifier).report,
        aqsiSyncService: ref.read(aqsiSyncServiceProvider),
        learnedTemplateStore: ref.read(learnedTemplateStoreProvider),
        learnedJsonFetcher: ref.read(learnedJsonFetcherProvider),
      ),
    );

void _ignoreSaveError(Object? _) {}

class AppController extends StateNotifier<AsyncValue<AppState>> {
  AppController(
    this._repository, {
    this.onSaveError = _ignoreSaveError,
    AqsiSyncService? aqsiSyncService,
    AppLockService? appLockService,
    LearnedShiftTemplateStore? learnedTemplateStore,
    Future<String> Function(String endpoint)? learnedJsonFetcher,
  }) : _aqsiSyncService = aqsiSyncService ?? AqsiSyncService(),
       _appLockService = appLockService ?? AppLockService.instance,
       _learnedStore =
           learnedTemplateStore ?? const LearnedShiftTemplateStore(),
       _learnedFetcher = learnedJsonFetcher ?? LearnedShiftImporter.fetchJson,
       super(const AsyncValue.loading()) {
    initialize();
  }

  final AppRepository _repository;
  final void Function(Object?) onSaveError;
  final AqsiSyncService _aqsiSyncService;
  final AppLockService _appLockService;
  final LearnedShiftTemplateStore _learnedStore;
  final Future<String> Function(String endpoint) _learnedFetcher;
  final _uuid = const Uuid();
  final _finance = const FinanceService();
  Future<void> _saveTail = Future<void>.value();
  Future<void> _autoSyncLearnedDone = Future<void>.value();
  AppState? _lastPersistedState;
  int _barrierVersion = 0;
  int _aqsiGeneration = 0;
  final Map<String, int> _learnedEpochs = {};

  Future<void> waitForLearnedAutoSync() async {
    await _saveTail;
    await _autoSyncLearnedDone;
  }

  int _learnedEpochFor(String sourceId) => _learnedEpochs[sourceId] ?? 0;

  void bumpLearnedEpoch(String sourceId) {
    _learnedEpochs[sourceId] = _learnedEpochFor(sourceId) + 1;
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    final next = _saveTail.then((_) async {
      try {
        final result = await action();
        if (!completer.isCompleted) completer.complete(result);
      } catch (error, stackTrace) {
        if (!completer.isCompleted) completer.completeError(error, stackTrace);
      }
    });
    _saveTail = next.catchError((Object _) {});
    return completer.future;
  }

  Future<void> initialize() async {
    return _enqueue(() async {
      try {
        final loaded = await _repository.load();
        if (!mounted) return;
        final safeLoaded = await _sanitizeImportedLock(loaded);
        if (!mounted) return;
        _barrierVersion++;
        _lastPersistedState = safeLoaded;
        state = AsyncValue.data(safeLoaded);
        unawaited(HomeWidgetBridge.updateFromState(safeLoaded));
        _autoSyncLearnedDone = _autoSyncLearnedOnLaunch();
        unawaited(_autoSyncLearnedDone);
        if (safeLoaded.settings.featureModules.expensesEnabled &&
            safeLoaded.settings.featureModules.recurringExpensesEnabled &&
            safeLoaded.recurringExpenses.isNotEmpty) {
          unawaited(applyMonthlyRecurringExpenses(DateTime.now()));
        }
        if (safeLoaded.settings.onlineSyncEnabled &&
            safeLoaded.settings.aqsiOriginUrl != null) {
          unawaited(_autoSyncAqsiOnLaunch());
        }
      } catch (error, stackTrace) {
        if (!mounted) return;
        state = AsyncValue.error(error, stackTrace);
      }
    });
  }

  Future<void> _autoSyncLearnedOnLaunch() async {
    try {
      final templates = await _learnedStore.load();
      for (final template in templates.where(
        (t) => t.autoSync && t.endpoint.isNotEmpty,
      )) {
        if (!mounted || !state.hasValue) return;
        final startEpoch = _learnedEpochFor(template.id);
        try {
          final raw = await _learnedFetcher(template.endpoint);
          if (!mounted ||
              !state.hasValue ||
              _learnedEpochFor(template.id) != startEpoch) {
            continue;
          }
          final freshTemplates = await _learnedStore.load();
          final currentTemplate = freshTemplates
              .where((t) => t.id == template.id)
              .firstOrNull;
          if (currentTemplate == null || !currentTemplate.autoSync) {
            continue;
          }
          final preview = LearnedShiftImporter.preview(raw, currentTemplate);
          await importLearnedShiftData(
            preview,
            currentTemplate.id,
            workplaceId: currentTemplate.workplaceId,
          );
        } catch (_) {
          // Unavailable/changed mapping must never erase data or stop offline use.
        }
      }
    } catch (_) {}
  }

  Future<void> _clearWorkplaceFromLearnedTemplates(String workplaceId) async {
    try {
      final templates = await _learnedStore.load();
      for (final template in templates) {
        if (template.workplaceId == workplaceId) {
          await _learnedStore.save(template.copyWith(clearWorkplaceId: true));
        }
      }
    } catch (_) {}
  }

  Future<void> _autoSyncAqsiOnLaunch() async {
    try {
      await syncAqsiOnline();
    } catch (_) {
      // Background auto-sync on launch is best-effort.
    }
  }

  Future<AppState> _sanitizeImportedLock(AppState candidate) async {
    if (!candidate.settings.appLockEnabled) return candidate;
    final hasPin = await _appLockService.hasPin();
    if (hasPin) return candidate;
    return candidate.copyWith(
      settings: candidate.settings.copyWith(appLockEnabled: false),
    );
  }

  AppState get _data => state.requireValue;

  String? _effectiveWorkplaceId(AppState current, String? explicitWorkplaceId) {
    if (!current.settings.featureModules.multiWorkplaceEnabled) {
      return null;
    }
    return explicitWorkplaceId ?? current.settings.activeWorkplaceId;
  }

  int _aqsiEpoch = 0;

  Future<bool> _mutateAndSave(
    AppState? Function(AppState current) transform, {
    bool useReplace = false,
  }) {
    if (!mounted || !state.hasValue) {
      return _enqueue(() async {
        if (!mounted || !state.hasValue) return false;
        final current = state.requireValue;
        final next = transform(current);
        if (next == null) return false;
        return _persistSnapshot(
          next,
          previous: _lastPersistedState ?? current,
          useReplace: useReplace,
        );
      });
    }
    final optimisticCurrent = state.requireValue;
    final optimisticNext = transform(optimisticCurrent);
    if (optimisticNext == null) return Future<bool>.value(false);
    final queuedBarrierVersion = _barrierVersion;
    onSaveError(null);
    state = AsyncValue.data(optimisticNext);

    return _enqueue(() async {
      if (!mounted || !state.hasValue) return false;
      final barrierChanged = _barrierVersion != queuedBarrierVersion;
      if (barrierChanged) {
        final latestCurrent = state.requireValue;
        final recomputed = transform(latestCurrent);
        if (recomputed == null) return false;
        return _persistSnapshot(
          recomputed,
          previous: _lastPersistedState ?? latestCurrent,
          useReplace: useReplace,
        );
      }
      return _persistSnapshot(
        optimisticNext,
        previous: _lastPersistedState ?? optimisticCurrent,
        useReplace: useReplace,
        applyToStateBeforeSave: false,
      );
    });
  }

  Future<bool> _persistSnapshot(
    AppState value, {
    AppState? previous,
    bool useReplace = false,
    bool applyToStateBeforeSave = true,
  }) async {
    if (!mounted) return false;
    onSaveError(null);
    if (applyToStateBeforeSave) {
      state = AsyncValue.data(value);
    }
    try {
      if (useReplace) {
        await _repository.replace(value);
      } else {
        await _repository.save(value);
      }
      _lastPersistedState = value;
      unawaited(HomeWidgetBridge.updateFromState(value));
      return true;
    } catch (error) {
      final persisted = _lastPersistedState ?? previous;
      if (mounted &&
          identical(state.asData?.value, value) &&
          persisted != null) {
        state = AsyncValue.data(persisted);
        onSaveError(error);
      }
      return false;
    }
  }

  Future<bool> completeOnboarding({
    required AppLanguage language,
    required Schedule schedule,
    required PaymentSettings payment,
    required List<String> colleagueNames,
  }) {
    return _mutateAndSave((current) {
      final now = DateTime.now();
      const colors = <int>[
        0xFF2F80ED,
        0xFF9B51E0,
        0xFFF2994A,
        0xFF27AE60,
        0xFFEB5757,
      ];
      final colleagues = colleagueNames
          .where((name) => name.trim().isNotEmpty)
          .toList()
          .asMap()
          .entries
          .map((entry) {
            return Colleague(
              id: _uuid.v4(),
              name: entry.value.trim(),
              colorValue: colors[entry.key % colors.length],
              createdAt: now,
              updatedAt: now,
            );
          })
          .toList();
      return current.copyWith(
        settings: current.settings.copyWith(
          language: language,
          onboardingComplete: true,
        ),
        schedule: schedule,
        payment: payment,
        colleagues: colleagues,
      );
    });
  }

  Future<bool> updateSettings(AppSettings settings) {
    if (!mounted || !state.hasValue) return Future<bool>.value(false);
    final optimisticCurrent = state.requireValue;
    final optimisticNext = _buildUpdatedSettingsState(
      optimisticCurrent,
      settings,
    );
    onSaveError(null);
    state = AsyncValue.data(optimisticNext);

    return _enqueue(() async {
      if (!mounted) return false;
      var effectiveSettings = settings;
      if (effectiveSettings.appLockEnabled && !await _appLockService.hasPin()) {
        effectiveSettings = effectiveSettings.copyWith(appLockEnabled: false);
      }
      if (!mounted) return false;
      final toSave = identical(effectiveSettings, settings)
          ? optimisticNext
          : _buildUpdatedSettingsState(optimisticCurrent, effectiveSettings);
      if (!identical(toSave, optimisticNext) &&
          identical(state.asData?.value, optimisticNext)) {
        state = AsyncValue.data(toSave);
      }
      try {
        await _repository.save(toSave);
        _lastPersistedState = toSave;
        unawaited(HomeWidgetBridge.updateFromState(toSave));
        return true;
      } catch (error) {
        final persisted = _lastPersistedState ?? optimisticCurrent;
        if (mounted && identical(state.asData?.value, toSave)) {
          state = AsyncValue.data(persisted);
          onSaveError(error);
        }
        return false;
      }
    });
  }

  AppState _buildUpdatedSettingsState(
    AppState current,
    AppSettings effectiveSettings,
  ) {
    final restoreAdaptiveEarnings =
        current.settings.adaptiveSalaryEnabled &&
        !effectiveSettings.adaptiveSalaryEnabled;
    if (!restoreAdaptiveEarnings) {
      return current.copyWith(settings: effectiveSettings);
    }
    final now = DateTime.now();
    final restoredShifts = current.shifts.map((shift) {
      if (shift.manualEarningsMinor != null) return shift;
      final payment = _finance.paymentForWorkplace(current, shift.workplaceId);
      return shift.copyWith(
        earningsMinor: _finance.earnings(
          revenueMinor: payment.trackRevenue ? shift.revenueMinor : 0,
          payment: payment,
          kind: shift.kind,
          customRevenuePercent: shift.customRevenuePercent,
          customDailyRateMinor: shift.customDailyRateMinor,
          customHourlyRateMinor: shift.customHourlyRateMinor,
          workedHours: shift.durationHours,
          tipsMinor: shift.tipsMinor,
          bonusMinor: shift.bonusMinor,
          penaltyMinor: shift.penaltyMinor,
          rateMultiplier: shift.rateMultiplier,
          isNightShift: shift.isNightShift,
          isHoliday: shift.isHoliday,
        ),
        updatedAt: now,
        clearAdaptiveEarningsOriginal: true,
      );
    }).toList();
    return current.copyWith(
      settings: effectiveSettings,
      shifts: restoredShifts,
    );
  }

  Future<bool> updateFeatureModules(FeatureModules modules) {
    return _mutateAndSave(
      (current) => current.copyWith(
        settings: current.settings.copyWith(featureModules: modules),
      ),
    );
  }

  Future<bool> togglePrivacyHidden() {
    return _mutateAndSave(
      (current) => current.copyWith(
        settings: current.settings.copyWith(
          privacyHidden: !current.settings.privacyHidden,
        ),
      ),
    );
  }

  Future<bool> setAppLockEnabled(bool enabled) {
    return _enqueue(() async {
      if (!mounted || !state.hasValue) return false;
      if (enabled && !await _appLockService.hasPin()) {
        return false;
      }
      if (!mounted || !state.hasValue) return false;
      final current = state.requireValue;
      return _persistSnapshot(
        current.copyWith(
          settings: current.settings.copyWith(appLockEnabled: enabled),
        ),
        previous: current,
      );
    });
  }

  Future<bool> setBiometricsEnabled(bool enabled) {
    return _mutateAndSave(
      (current) => current.copyWith(
        settings: current.settings.copyWith(biometricsEnabled: enabled),
      ),
    );
  }

  Future<bool> setActiveWorkplace(String? workplaceId) {
    return _mutateAndSave(
      (current) => current.copyWith(
        settings: workplaceId == null
            ? current.settings.copyWith(clearActiveWorkplaceId: true)
            : current.settings.copyWith(activeWorkplaceId: workplaceId),
      ),
    );
  }

  Future<bool> saveWorkplace({
    String? id,
    required String name,
    required int colorValue,
    required Schedule schedule,
    required PaymentSettings payment,
    bool archived = false,
  }) {
    if (name.trim().isEmpty) return Future<bool>.value(false);
    return _mutateAndSave((current) {
      final existingIndex = id == null
          ? -1
          : current.workplaces.indexWhere((w) => w.id == id);
      if (id != null && existingIndex == -1) return null;
      final workplace = Workplace(
        id: id ?? _uuid.v4(),
        name: name.trim(),
        colorValue: colorValue,
        schedule: schedule,
        payment: payment,
        archived: archived,
      );
      final updatedList = [...current.workplaces];
      if (existingIndex != -1) {
        updatedList[existingIndex] = workplace;
      } else {
        updatedList.add(workplace);
      }
      final shouldClearActive =
          archived && current.settings.activeWorkplaceId == workplace.id;
      return current.copyWith(
        workplaces: updatedList,
        settings: shouldClearActive
            ? current.settings.copyWith(clearActiveWorkplaceId: true)
            : current.settings,
      );
    });
  }

  Future<bool> deleteWorkplace(String id) async {
    final saved = await _mutateAndSave((current) {
      var nextSettings = current.settings;
      if (nextSettings.activeWorkplaceId == id) {
        nextSettings = nextSettings.copyWith(clearActiveWorkplaceId: true);
      }
      if (nextSettings.activeShiftTimer?.workplaceId == id) {
        nextSettings = nextSettings.copyWith(clearActiveShiftTimer: true);
      }
      if (nextSettings.aqsiWorkplaceId == id) {
        nextSettings = nextSettings.copyWith(clearAqsiWorkplaceId: true);
      }
      return current.copyWith(
        settings: nextSettings,
        workplaces: current.workplaces.where((w) => w.id != id).toList(),
        recurringExpenses: current.recurringExpenses
            .where((r) => r.workplaceId != id)
            .toList(),
      );
    });
    if (saved) {
      unawaited(_clearWorkplaceFromLearnedTemplates(id));
    }
    return saved;
  }

  Future<bool> saveGoal({
    String? id,
    required String title,
    required int targetMinor,
    required DateTime deadline,
    String? workplaceId,
  }) {
    if (title.trim().isEmpty) return Future<bool>.value(false);
    return _mutateAndSave((current) {
      final existingIndex = id == null
          ? -1
          : current.goals.indexWhere((g) => g.id == id);
      if (id != null && existingIndex == -1) return null;
      final existing = existingIndex == -1
          ? null
          : current.goals[existingIndex];
      final now = DateTime.now();
      final goal = FinancialGoal(
        id: id ?? _uuid.v4(),
        title: title.trim(),
        targetMinor: targetMinor < 0 ? 0 : targetMinor,
        deadline: DateTime(deadline.year, deadline.month, deadline.day),
        workplaceId: current.settings.featureModules.multiWorkplaceEnabled
            ? workplaceId
            : null,
        createdAt: existing?.createdAt ?? now,
      );
      final updatedList = [...current.goals];
      if (existingIndex != -1) {
        updatedList[existingIndex] = goal;
      } else {
        updatedList.add(goal);
      }
      return current.copyWith(goals: updatedList);
    });
  }

  Future<bool> deleteGoal(String id) {
    return _mutateAndSave(
      (current) => current.copyWith(
        goals: current.goals.where((g) => g.id != id).toList(),
      ),
    );
  }

  Future<bool> updateSchedule(Schedule schedule) {
    return _mutateAndSave((current) => current.copyWith(schedule: schedule));
  }

  Future<bool> updatePayment(PaymentSettings payment) {
    return _mutateAndSave((current) => current.copyWith(payment: payment));
  }

  Future<bool> addColleague(String name) {
    if (name.trim().isEmpty) return Future<bool>.value(false);
    return _mutateAndSave((current) {
      final now = DateTime.now();
      const colors = <int>[
        0xFF2F80ED,
        0xFF9B51E0,
        0xFFF2994A,
        0xFF27AE60,
        0xFFEB5757,
      ];
      final colleague = Colleague(
        id: _uuid.v4(),
        name: name.trim(),
        colorValue: colors[current.colleagues.length % colors.length],
        createdAt: now,
        updatedAt: now,
      );
      return current.copyWith(colleagues: [...current.colleagues, colleague]);
    });
  }

  Future<bool> deleteColleague(String id) {
    return _mutateAndSave(
      (current) => current.copyWith(
        colleagues: current.colleagues.where((item) => item.id != id).toList(),
        shifts: current.shifts
            .map(
              (shift) => shift.copyWith(
                colleagueIds: shift.colleagueIds
                    .where((colleagueId) => colleagueId != id)
                    .toList(),
              ),
            )
            .toList(),
      ),
    );
  }

  /// Records a day off only for the exact pending reminder; no earnings/expenses.
  Future<bool> markReminderDayOff(ShiftReminderTarget target, {DateTime? now}) {
    return _mutateAndSave((current) {
      final time = now ?? DateTime.now();
      if (!target.canResolve(current, time)) return null;
      final shift = Shift(
        id: _uuid.v4(),
        date: target.date,
        kind: ShiftKind.dayOff,
        actualStart: target.date,
        actualEnd: target.date,
        colleagueIds: const [],
        revenueMinor: 0,
        earningsMinor: 0,
        comment: '',
        workplaceId: target.workplaceId,
        createdAt: time,
        updatedAt: time,
      );
      return current.copyWith(
        shifts: [...current.shifts, shift]
          ..sort((a, b) => b.date.compareTo(a.date)),
      );
    });
  }

  Future<bool> saveShift({
    String? id,
    required DateTime date,
    required ShiftKind kind,
    required DateTime start,
    required DateTime end,
    required List<String> colleagueIds,
    required int revenueMinor,
    required String comment,
    double? customRevenuePercent,
    int? customDailyRateMinor,
    int? customHourlyRateMinor,
    int? manualEarningsMinor,
    String? workplaceId,
    int breakMinutes = 0,
    int tipsMinor = 0,
    int bonusMinor = 0,
    int penaltyMinor = 0,
    double? rateMultiplier,
    bool isNightShift = false,
    bool isHoliday = false,
    ShiftReminderTarget? reminderTarget,
  }) {
    return _mutateAndSave((current) {
      final existing = id == null
          ? null
          : current.shifts.where((item) => item.id == id).firstOrNull;
      if (id != null && existing == null) return null;
      final now = DateTime.now();
      if (reminderTarget != null &&
          (id != null ||
              date != reminderTarget.date ||
              !reminderTarget.canResolve(current, now) ||
              (workplaceId != null &&
                  workplaceId != reminderTarget.workplaceId))) {
        return null;
      }
      final effectiveWorkplaceId = reminderTarget != null
          ? reminderTarget.workplaceId
          : _effectiveWorkplaceId(
              current,
              workplaceId ?? existing?.workplaceId,
            );
      final payment = _finance.paymentForWorkplace(
        current,
        effectiveWorkplaceId,
      );
      final shiftEnd = end.isBefore(start)
          ? end.add(const Duration(days: 1))
          : end;
      final cleanBreak = breakMinutes.clamp(0, 720);
      final durationMinutes = shiftEnd.difference(start).inMinutes - cleanBreak;
      final workedHours = durationMinutes < 0 ? 0.0 : durationMinutes / 60.0;
      final cleanRevenueMinor =
          kind.isWorking && payment.trackRevenue && revenueMinor > 0
          ? revenueMinor
          : 0;
      final nextOrigin = existing?.origin ?? DataOrigin.offline;
      final shift = Shift(
        id: id ?? _uuid.v4(),
        date: DateTime(date.year, date.month, date.day),
        kind: kind,
        actualStart: start,
        actualEnd: shiftEnd,
        colleagueIds: colleagueIds,
        revenueMinor: cleanRevenueMinor,
        earningsMinor: _finance.earnings(
          revenueMinor: cleanRevenueMinor,
          payment: payment,
          kind: kind,
          customRevenuePercent: customRevenuePercent,
          customDailyRateMinor: customDailyRateMinor,
          customHourlyRateMinor: customHourlyRateMinor,
          manualEarningsMinor: manualEarningsMinor,
          workedHours: workedHours,
          tipsMinor: tipsMinor,
          bonusMinor: bonusMinor,
          penaltyMinor: penaltyMinor,
          rateMultiplier: rateMultiplier,
          isNightShift: isNightShift,
          isHoliday: isHoliday,
        ),
        comment: comment.trim(),
        customRevenuePercent: customRevenuePercent,
        customDailyRateMinor: customDailyRateMinor,
        customHourlyRateMinor: customHourlyRateMinor,
        manualEarningsMinor: manualEarningsMinor,
        workplaceId: effectiveWorkplaceId,
        breakMinutes: cleanBreak,
        tipsMinor: tipsMinor < 0 ? 0 : tipsMinor,
        bonusMinor: bonusMinor < 0 ? 0 : bonusMinor,
        penaltyMinor: penaltyMinor < 0 ? 0 : penaltyMinor,
        rateMultiplier: rateMultiplier,
        isNightShift: isNightShift,
        isHoliday: isHoliday,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
        origin: nextOrigin,
        externalId: existing?.externalId,
        externalPlanned: existing?.externalPlanned ?? false,
        externalTrips: existing?.externalTrips,
        externalPartial: existing?.externalPartial ?? false,
      );
      final others = current.shifts
          .where((item) => item.id != shift.id)
          .toList();
      var updatedExpenses = current.expenses;
      if (!shift.kind.isWorking) {
        updatedExpenses = _removeAutoExpensesForShift(shift, updatedExpenses);
      } else if (existing == null || !existing.kind.isWorking) {
        updatedExpenses = _appendPerShiftRecurringExpenses(
          current,
          shift,
          updatedExpenses,
          now,
        );
      }
      return current.copyWith(
        shifts: [...others, shift]..sort((a, b) => b.date.compareTo(a.date)),
        expenses: updatedExpenses,
      );
    });
  }

  Future<bool> bulkSaveShifts(List<Shift> shifts) {
    if (shifts.isEmpty) return Future<bool>.value(false);
    return _mutateAndSave((current) {
      final now = DateTime.now();
      final multiWp = current.settings.featureModules.multiWorkplaceEnabled;
      final incomingById = <String, Shift>{};
      for (final shift in shifts) {
        final id = shift.id.isEmpty ? _uuid.v4() : shift.id;
        final resolvedWp = multiWp ? shift.workplaceId : null;
        incomingById[id] = shift.id == id && shift.workplaceId == resolvedWp
            ? shift
            : Shift(
                id: id,
                date: shift.date,
                kind: shift.kind,
                actualStart: shift.actualStart,
                actualEnd: shift.actualEnd,
                colleagueIds: shift.colleagueIds,
                revenueMinor: shift.revenueMinor,
                earningsMinor: shift.earningsMinor,
                comment: shift.comment,
                createdAt: shift.createdAt,
                updatedAt: shift.updatedAt,
                customRevenuePercent: shift.customRevenuePercent,
                customDailyRateMinor: shift.customDailyRateMinor,
                customHourlyRateMinor: shift.customHourlyRateMinor,
                manualEarningsMinor: shift.manualEarningsMinor,
                adaptiveEarningsOriginalMinor:
                    shift.adaptiveEarningsOriginalMinor,
                workplaceId: resolvedWp,
                breakMinutes: shift.breakMinutes,
                tipsMinor: shift.tipsMinor,
                bonusMinor: shift.bonusMinor,
                penaltyMinor: shift.penaltyMinor,
                rateMultiplier: shift.rateMultiplier,
                isNightShift: shift.isNightShift,
                isHoliday: shift.isHoliday,
                origin: shift.origin,
                externalId: shift.externalId,
                externalPlanned: shift.externalPlanned,
                externalTrips: shift.externalTrips,
                externalPartial: shift.externalPartial,
              );
      }
      final kept = current.shifts
          .where((item) => !incomingById.containsKey(item.id))
          .toList();
      var nextExpenses = current.expenses;
      for (final shift in incomingById.values) {
        final existing = current.shifts
            .where((s) => s.id == shift.id)
            .firstOrNull;
        if (!shift.kind.isWorking) {
          nextExpenses = _removeAutoExpensesForShift(shift, nextExpenses);
        } else if (existing == null || !existing.kind.isWorking) {
          nextExpenses = _appendPerShiftRecurringExpenses(
            current,
            shift,
            nextExpenses,
            now,
          );
        }
      }
      return current.copyWith(
        shifts: [...kept, ...incomingById.values]
          ..sort((a, b) => b.date.compareTo(a.date)),
        expenses: nextExpenses,
      );
    });
  }

  Future<bool> deleteShift(String id) {
    return _mutateAndSave((current) {
      final target = current.shifts.where((item) => item.id == id).firstOrNull;
      if (target == null) return null;
      final remainingShifts = current.shifts
          .where((item) => item.id != id)
          .toList();
      final nextExpenses = _removeAutoExpensesForShift(
        target,
        current.expenses,
        remainingShifts: remainingShifts,
      );
      return current.copyWith(shifts: remainingShifts, expenses: nextExpenses);
    });
  }

  Future<bool> savePayout({
    String? id,
    required DateTime date,
    required PayoutKind kind,
    required int amountMinor,
    required String comment,
    String? workplaceId,
    String? periodMonthIso,
    bool? isNet,
    String? attachmentNote,
  }) {
    return _mutateAndSave((current) {
      final existing = id == null
          ? null
          : current.payouts.where((item) => item.id == id).firstOrNull;
      if (id != null && existing == null) return null;
      final now = DateTime.now();
      final effectiveWorkplaceId = _effectiveWorkplaceId(
        current,
        workplaceId ?? existing?.workplaceId,
      );
      final payout = Payout(
        id: id ?? _uuid.v4(),
        date: DateTime(date.year, date.month, date.day),
        kind: kind,
        amountMinor: amountMinor,
        comment: comment.trim(),
        workplaceId: effectiveWorkplaceId,
        periodMonthIso: periodMonthIso ?? existing?.periodMonthIso,
        isNet: isNet ?? existing?.isNet,
        attachmentNote: attachmentNote ?? existing?.attachmentNote,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      );
      final others = current.payouts
          .where((item) => item.id != payout.id)
          .toList();
      return current.copyWith(
        payouts: [...others, payout]..sort((a, b) => b.date.compareTo(a.date)),
      );
    });
  }

  /// Reconciles regular shifts in the accrual month of [payout] to the
  /// earnings implied by the actual payout. Repeating the operation is safe:
  /// the target earnings and period membership do not depend on the current
  /// calculated shift amounts.
  /// Returns the new base rate (minor units) written into the shifts.
  Future<int> recalculateShiftsForPayout({
    required Payout payout,
    required int actualAmountMinor,
  }) {
    return _enqueue(() async {
      if (!mounted || !state.hasValue) return 0;
      final current = state.requireValue;
      final scopedWpId = current.settings.featureModules.multiWorkplaceEnabled
          ? payout.workplaceId
          : null;
      final payment = _finance.paymentForWorkplace(current, scopedWpId);
      final periodMonth = _finance.payoutAccrualMonthFor(payout, payment);
      final periodStart = DateTime(periodMonth.year, periodMonth.month, 1);
      final periodEnd = DateTime(periodMonth.year, periodMonth.month + 1, 0);

      final periodShifts = _finance
          .visibleShifts(current, workplaceId: scopedWpId)
          .where((s) {
            final shiftDate = DateTime(s.date.year, s.date.month, s.date.day);
            return !shiftDate.isBefore(periodStart) &&
                !shiftDate.isAfter(periodEnd);
          })
          .toList();
      final excluded = periodShifts
          .where(
            (s) =>
                !s.kind.isWorking ||
                s.manualEarningsMinor != null ||
                s.customDailyRateMinor != null ||
                s.customHourlyRateMinor != null,
          )
          .toList();
      final included = periodShifts
          .where(
            (s) =>
                s.kind.isWorking &&
                s.manualEarningsMinor == null &&
                s.customDailyRateMinor == null &&
                s.customHourlyRateMinor == null,
          )
          .toList();

      if (included.isEmpty) return 0;

      final trackRevenue = payment.trackRevenue;
      int shiftRevenueShare(Shift s) => trackRevenue
          ? (s.revenueMinor *
                    (s.customRevenuePercent ??
                        _finance.effectiveRevenuePercent(
                          s.revenueMinor,
                          payment,
                        )) /
                    100)
                .round()
          : 0;
      final totalRevenue = included.fold<int>(
        0,
        (sum, s) => sum + shiftRevenueShare(s),
      );
      final excludedTotal = excluded.fold<int>(
        0,
        (sum, s) => sum + s.earningsMinor,
      );

      // Implied total period earnings based on payout type
      final int impliedTotalMinor;
      if (payout.kind == PayoutKind.advance) {
        if (payment.advanceMode == AdvanceCalculationMode.percent) {
          final share = payment.advancePercent / 100;
          impliedTotalMinor = share <= 0
              ? 0
              : (actualAmountMinor / share).round();
        } else {
          impliedTotalMinor = actualAmountMinor;
        }
      } else {
        // Salary = total − advances → total = salary + advances for periodMonth
        final advancesInPeriod = current.payouts
            .where((p) {
              if (p.kind != PayoutKind.advance || p.id == payout.id) {
                return false;
              }
              if (scopedWpId != null && p.workplaceId != scopedWpId) {
                return false;
              }
              final pPayment = _finance.paymentForWorkplace(
                current,
                p.workplaceId,
              );
              final accrual = _finance.payoutAccrualMonthFor(p, pPayment);
              return accrual.year == periodMonth.year &&
                  accrual.month == periodMonth.month;
            })
            .fold<int>(0, (sum, p) => sum + p.amountMinor);
        impliedTotalMinor = actualAmountMinor + advancesInPeriod;
      }

      final now = DateTime.now();

      if (payment.salaryMode == SalaryCalculationMode.customFormula) {
        final targetIncludedTotal = impliedTotalMinor - excludedTotal;
        if (targetIncludedTotal <= 0) return 0;
        final totalWeight = included.fold<int>(
          0,
          (sum, s) =>
              sum + (s.adaptiveEarningsOriginalMinor ?? s.earningsMinor),
        );
        final updatedIncluded = included.map((s) {
          final weight = s.adaptiveEarningsOriginalMinor ?? s.earningsMinor;
          final scaledEarnings = totalWeight > 0
              ? (targetIncludedTotal * (weight / totalWeight)).round()
              : (targetIncludedTotal / included.length).round();
          return s.copyWith(
            earningsMinor: scaledEarnings < 0 ? 0 : scaledEarnings,
            updatedAt: now,
            adaptiveEarningsOriginalMinor:
                s.adaptiveEarningsOriginalMinor ?? s.earningsMinor,
          );
        }).toList();
        final updatedById = {
          for (final shift in updatedIncluded) shift.id: shift,
        };
        final updatedShifts = current.shifts
            .map((shift) => updatedById[shift.id] ?? shift)
            .toList();
        final saved = await _persistSnapshot(
          current.copyWith(
            shifts: updatedShifts..sort((a, b) => b.date.compareTo(a.date)),
          ),
          previous: current,
        );
        return saved ? (targetIncludedTotal / included.length).round() : 0;
      }

      int shiftExtrasMinor(Shift s) =>
          (s.tipsMinor < 0 ? 0 : s.tipsMinor) +
          (s.bonusMinor < 0 ? 0 : s.bonusMinor) -
          (s.penaltyMinor < 0 ? 0 : s.penaltyMinor);

      double shiftMultiplier(Shift s, PaymentSettings shiftPayment) {
        final mult = s.rateMultiplier != null && s.rateMultiplier! > 0
            ? s.rateMultiplier!
            : (s.isHoliday ? shiftPayment.holidayMultiplier : 1.0);
        final nightFactor = s.isNightShift && shiftPayment.nightBonusPercent > 0
            ? (1.0 + shiftPayment.nightBonusPercent / 100.0)
            : 1.0;
        return mult * nightFactor;
      }

      final totalExtras = included.fold<int>(
        0,
        (sum, s) => sum + shiftExtrasMinor(s),
      );
      final adjustedTotal =
          impliedTotalMinor - excludedTotal - totalRevenue - totalExtras;
      if (adjustedTotal <= 0) return 0;

      if (payment.salaryMode == SalaryCalculationMode.hourly) {
        final totalWeightedHours = included.fold<double>(0.0, (sum, s) {
          final sp = _finance.paymentForWorkplace(current, s.workplaceId);
          final hrs = s.durationHours > 0 ? s.durationHours : 1.0;
          return sum + hrs * shiftMultiplier(s, sp);
        });
        final reconciledHourlyRate = totalWeightedHours > 0
            ? (adjustedTotal / totalWeightedHours).round()
            : (adjustedTotal / included.length).round();

        final updatedIncluded = included.map((s) {
          final sp = _finance.paymentForWorkplace(current, s.workplaceId);
          final hrs = s.durationHours > 0 ? s.durationHours : 1.0;
          final rev = shiftRevenueShare(s);
          final baseForShift =
              (reconciledHourlyRate * hrs * shiftMultiplier(s, sp)).round();
          final nextEarnings = baseForShift + rev + shiftExtrasMinor(s);
          return s.copyWith(
            earningsMinor: nextEarnings < 0 ? 0 : nextEarnings,
            updatedAt: now,
            adaptiveEarningsOriginalMinor:
                s.adaptiveEarningsOriginalMinor ?? s.earningsMinor,
          );
        }).toList();
        final updatedById = {
          for (final shift in updatedIncluded) shift.id: shift,
        };
        final updatedShifts = current.shifts
            .map((shift) => updatedById[shift.id] ?? shift)
            .toList();
        final saved = await _persistSnapshot(
          current.copyWith(
            shifts: updatedShifts..sort((a, b) => b.date.compareTo(a.date)),
          ),
          previous: current,
        );
        return saved ? reconciledHourlyRate : 0;
      }

      if (payment.salaryMode == SalaryCalculationMode.combined) {
        final totalMultiplierWeight = included.fold<double>(
          0.0,
          (sum, s) =>
              sum +
              shiftMultiplier(
                s,
                _finance.paymentForWorkplace(current, s.workplaceId),
              ),
        );
        final totalWeightedHours = included.fold<double>(0.0, (sum, s) {
          final sp = _finance.paymentForWorkplace(current, s.workplaceId);
          return sum + s.durationHours * shiftMultiplier(s, sp);
        });
        final baseDailyTotal = included.fold<int>(0, (sum, s) {
          final sp = _finance.paymentForWorkplace(current, s.workplaceId);
          return sum + (sp.dailyRateMinor * shiftMultiplier(s, sp)).round();
        });
        final baseHourlyTotal = included.fold<int>(0, (sum, s) {
          final sp = _finance.paymentForWorkplace(current, s.workplaceId);
          return sum +
              (sp.hourlyRateMinor * s.durationHours * shiftMultiplier(s, sp))
                  .round();
        });
        final totalConfiguredBase = baseDailyTotal + baseHourlyTotal;
        final dailyShareRatio = totalConfiguredBase > 0
            ? baseDailyTotal / totalConfiguredBase
            : 0.5;
        final targetDailyPool = (adjustedTotal * dailyShareRatio).round();
        final targetHourlyPool = adjustedTotal - targetDailyPool;
        final reconciledDailyRate = totalMultiplierWeight > 0
            ? (targetDailyPool / totalMultiplierWeight).round()
            : (targetDailyPool / included.length).round();
        final reconciledHourlyRate = totalWeightedHours > 0
            ? (targetHourlyPool / totalWeightedHours).round()
            : 0;

        final updatedIncluded = included.map((s) {
          final sp = _finance.paymentForWorkplace(current, s.workplaceId);
          final mult = shiftMultiplier(s, sp);
          final rev = shiftRevenueShare(s);
          final baseForShift =
              ((reconciledDailyRate + reconciledHourlyRate * s.durationHours) *
                      mult)
                  .round();
          final nextEarnings = baseForShift + rev + shiftExtrasMinor(s);
          return s.copyWith(
            earningsMinor: nextEarnings < 0 ? 0 : nextEarnings,
            updatedAt: now,
            adaptiveEarningsOriginalMinor:
                s.adaptiveEarningsOriginalMinor ?? s.earningsMinor,
          );
        }).toList();
        final updatedById = {
          for (final shift in updatedIncluded) shift.id: shift,
        };
        final updatedShifts = current.shifts
            .map((shift) => updatedById[shift.id] ?? shift)
            .toList();
        final saved = await _persistSnapshot(
          current.copyWith(
            shifts: updatedShifts..sort((a, b) => b.date.compareTo(a.date)),
          ),
          previous: current,
        );
        return saved ? reconciledDailyRate : 0;
      }

      final totalMultiplierWeight = included.fold<double>(
        0.0,
        (sum, s) =>
            sum +
            shiftMultiplier(
              s,
              _finance.paymentForWorkplace(current, s.workplaceId),
            ),
      );
      final reconciledPeriodRate = totalMultiplierWeight > 0
          ? (adjustedTotal / totalMultiplierWeight).round()
          : (adjustedTotal / included.length).round();

      final updatedIncluded = included.map((s) {
        final sp = _finance.paymentForWorkplace(current, s.workplaceId);
        final rev = shiftRevenueShare(s);
        final baseForShift = (reconciledPeriodRate * shiftMultiplier(s, sp))
            .round();
        final nextEarnings = baseForShift + rev + shiftExtrasMinor(s);
        // The entered payout is the source of truth for the reconciled rate;
        // do not cap it at the ordinary configured daily rate.
        return s.copyWith(
          earningsMinor: nextEarnings < 0 ? 0 : nextEarnings,
          updatedAt: now,
          adaptiveEarningsOriginalMinor:
              s.adaptiveEarningsOriginalMinor ?? s.earningsMinor,
        );
      }).toList();
      final updatedById = {
        for (final shift in updatedIncluded) shift.id: shift,
      };
      final updatedShifts = current.shifts
          .map((shift) => updatedById[shift.id] ?? shift)
          .toList();
      final saved = await _persistSnapshot(
        current.copyWith(
          shifts: updatedShifts..sort((a, b) => b.date.compareTo(a.date)),
        ),
        previous: current,
      );
      return saved ? reconciledPeriodRate : 0;
    });
  }

  Future<bool> deletePayout(String id) {
    return _mutateAndSave(
      (current) => current.copyWith(
        payouts: current.payouts.where((item) => item.id != id).toList(),
      ),
    );
  }

  Future<void> importBackup(String source) async {
    final normalized = source.startsWith('\uFEFF')
        ? source.substring(1)
        : source;
    final decoded = jsonDecode(normalized);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Backup must contain an object.');
    }
    final parsed = AppState.fromJson(decoded);
    final sanitized = await _sanitizeImportedLock(parsed);
    await _enqueue(() async {
      await _repository.replace(sanitized);
      _barrierVersion++;
      _aqsiEpoch++;
      _lastPersistedState = sanitized;
      if (!mounted) return;
      onSaveError(null);
      state = AsyncValue.data(sanitized);
      unawaited(HomeWidgetBridge.updateFromState(sanitized));
    });
  }

  Future<bool> resetState() {
    return _enqueue(() async {
      final fresh = AppState.initial();
      await _repository.replace(fresh);
      _barrierVersion++;
      _aqsiEpoch++;
      _lastPersistedState = fresh;
      if (!mounted) return false;
      onSaveError(null);
      state = AsyncValue.data(fresh);
      unawaited(HomeWidgetBridge.updateFromState(fresh));
      return true;
    });
  }

  Future<bool> setCurrency(Currency currency) {
    return _mutateAndSave(
      (current) => current.copyWith(
        settings: current.settings.copyWith(currency: currency),
      ),
    );
  }

  Future<bool> setWidgetPrivacyMode(WidgetPrivacyMode mode) {
    return _mutateAndSave(
      (current) => current.copyWith(
        settings: current.settings.copyWith(widgetPrivacyMode: mode),
      ),
    );
  }

  Future<bool> setLauncherIcon(LauncherIconStyle icon) {
    return _mutateAndSave(
      (current) => current.copyWith(
        settings: current.settings.copyWith(launcherIcon: icon),
      ),
    );
  }

  Future<bool> setWidgetStyleSync(
    WidgetStyleSync styleSync, {
    bool? darkFollowApp,
  }) {
    return _mutateAndSave(
      (current) => current.copyWith(
        settings: current.settings.copyWith(
          widgetStyleSync: styleSync,
          widgetDarkModeFollowApp: darkFollowApp,
        ),
      ),
    );
  }

  Future<bool> startShiftTimer({String? workplaceId}) {
    return _mutateAndSave((current) {
      final now = DateTime.now();
      final timer = ActiveShiftTimer(
        id: _uuid.v4(),
        startedAt: now,
        workplaceId: _effectiveWorkplaceId(current, workplaceId),
      );
      return current.copyWith(
        settings: current.settings.copyWith(activeShiftTimer: timer),
      );
    });
  }

  Future<bool> togglePauseShiftTimer() {
    return _mutateAndSave((current) {
      final timer = current.settings.activeShiftTimer;
      if (timer == null) return null;
      final now = DateTime.now();
      final ActiveShiftTimer updated;
      if (timer.isPaused) {
        final extraPause =
            timer.pausedAt != null && now.isAfter(timer.pausedAt!)
            ? now.difference(timer.pausedAt!).inSeconds
            : 0;
        updated = timer.copyWith(
          isPaused: false,
          clearPausedAt: true,
          accumulatedPauseSeconds: timer.accumulatedPauseSeconds + extraPause,
        );
      } else {
        updated = timer.copyWith(isPaused: true, pausedAt: now);
      }
      return current.copyWith(
        settings: current.settings.copyWith(activeShiftTimer: updated),
      );
    });
  }

  Future<bool> stopAndClearShiftTimer() {
    return _mutateAndSave((current) {
      if (current.settings.activeShiftTimer == null) return null;
      return current.copyWith(
        settings: current.settings.copyWith(clearActiveShiftTimer: true),
      );
    });
  }

  Future<bool> saveRecurringExpense({
    String? id,
    required String title,
    required ExpenseCategory category,
    required int amountMinor,
    required RecurringExpenseFrequency frequency,
    int dayOfMonth = 1,
    String? workplaceId,
    bool enabled = true,
  }) {
    if (title.trim().isEmpty) return Future<bool>.value(false);
    return _mutateAndSave((current) {
      final existingIndex = id == null
          ? -1
          : current.recurringExpenses.indexWhere((r) => r.id == id);
      if (id != null && existingIndex == -1) return null;
      final rule = RecurringExpenseRule(
        id: id ?? _uuid.v4(),
        title: title.trim(),
        category: category,
        amountMinor: amountMinor < 0 ? 0 : amountMinor,
        frequency: frequency,
        dayOfMonth: dayOfMonth.clamp(1, 31),
        workplaceId: current.settings.featureModules.multiWorkplaceEnabled
            ? workplaceId
            : null,
        enabled: enabled,
      );
      final updatedList = [...current.recurringExpenses];
      if (existingIndex != -1) {
        updatedList[existingIndex] = rule;
      } else {
        updatedList.add(rule);
      }
      return current.copyWith(recurringExpenses: updatedList);
    });
  }

  Future<bool> deleteRecurringExpense(String id) {
    return _mutateAndSave(
      (current) => current.copyWith(
        recurringExpenses: current.recurringExpenses
            .where((r) => r.id != id)
            .toList(),
      ),
    );
  }

  String _perShiftExpenseId(String ruleId, String shiftId) =>
      'rec_${ruleId}_shift_$shiftId';

  String _legacyPerShiftExpenseId(String ruleId, DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return 'rec_${ruleId}_$y-$m-$d';
  }

  String _monthlyExpenseId(String ruleId, DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    return 'rec_${ruleId}_$y-$m';
  }

  List<Expense> _removeAutoExpensesForShift(
    Shift shift,
    List<Expense> existingExpenses, {
    List<Shift>? remainingShifts,
  }) {
    final shiftDate = DateTime(
      shift.date.year,
      shift.date.month,
      shift.date.day,
    );
    final shiftSuffix = '_shift_${shift.id}';
    final y = shiftDate.year.toString().padLeft(4, '0');
    final m = shiftDate.month.toString().padLeft(2, '0');
    final d = shiftDate.day.toString().padLeft(2, '0');
    final legacyDateSuffix = '_$y-$m-$d';
    final hasOtherWorkingShiftOnSameDay = (remainingShifts ?? const []).any(
      (s) =>
          s.id != shift.id &&
          s.kind.isWorking &&
          s.workplaceId == shift.workplaceId &&
          s.date.year == shiftDate.year &&
          s.date.month == shiftDate.month &&
          s.date.day == shiftDate.day,
    );
    return existingExpenses.where((e) {
      if (!e.id.startsWith('rec_')) return true;
      if (e.id.endsWith(shiftSuffix)) return false;
      if (!hasOtherWorkingShiftOnSameDay &&
          e.id.endsWith(legacyDateSuffix) &&
          e.workplaceId == shift.workplaceId) {
        return false;
      }
      return true;
    }).toList();
  }

  List<Expense> _appendPerShiftRecurringExpenses(
    AppState current,
    Shift shift,
    List<Expense> existingExpenses,
    DateTime now,
  ) {
    if (!shift.kind.isWorking ||
        !current.settings.featureModules.expensesEnabled ||
        !current.settings.featureModules.recurringExpensesEnabled ||
        current.recurringExpenses.isEmpty) {
      return existingExpenses;
    }
    final shiftDate = DateTime(
      shift.date.year,
      shift.date.month,
      shift.date.day,
    );
    final added = <Expense>[];
    for (final rule in current.recurringExpenses) {
      if (!rule.enabled ||
          rule.frequency != RecurringExpenseFrequency.perShift ||
          rule.amountMinor <= 0) {
        continue;
      }
      if (rule.workplaceId != null && rule.workplaceId != shift.workplaceId) {
        continue;
      }
      final expenseId = _perShiftExpenseId(rule.id, shift.id);
      final legacyId = _legacyPerShiftExpenseId(rule.id, shiftDate);
      final exists =
          existingExpenses.any(
            (e) =>
                e.id == expenseId ||
                (e.id == legacyId &&
                    e.workplaceId == (shift.workplaceId ?? rule.workplaceId)),
          ) ||
          added.any((e) => e.id == expenseId);
      if (exists) continue;
      added.add(
        Expense(
          id: expenseId,
          date: shiftDate,
          category: rule.category,
          amountMinor: rule.amountMinor,
          comment: rule.title.trim(),
          workplaceId: shift.workplaceId ?? rule.workplaceId,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    if (added.isEmpty) return existingExpenses;
    return [...existingExpenses, ...added]
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  Future<bool> applyRecurringExpensesForShift(Shift shift) {
    return _mutateAndSave((current) {
      final now = DateTime.now();
      final updated = _appendPerShiftRecurringExpenses(
        current,
        shift,
        current.expenses,
        now,
      );
      if (updated.length == current.expenses.length) return null;
      return current.copyWith(expenses: updated);
    });
  }

  Future<bool> applyMonthlyRecurringExpenses(DateTime now) {
    return _mutateAndSave((current) {
      if (!current.settings.featureModules.expensesEnabled ||
          !current.settings.featureModules.recurringExpensesEnabled ||
          current.recurringExpenses.isEmpty) {
        return null;
      }
      final today = DateTime(now.year, now.month, now.day);
      final lastDayOfMonth = DateTime(now.year, now.month + 1, 0).day;
      final added = <Expense>[];
      for (final rule in current.recurringExpenses) {
        if (!rule.enabled ||
            rule.frequency != RecurringExpenseFrequency.monthly ||
            rule.amountMinor <= 0) {
          continue;
        }
        final targetDay = rule.dayOfMonth.clamp(1, lastDayOfMonth);
        final targetDate = DateTime(now.year, now.month, targetDay);
        if (targetDate.isAfter(today)) continue;
        final expenseId = _monthlyExpenseId(rule.id, targetDate);
        final exists =
            current.expenses.any((e) => e.id == expenseId) ||
            added.any((e) => e.id == expenseId);
        if (exists) continue;
        added.add(
          Expense(
            id: expenseId,
            date: targetDate,
            category: rule.category,
            amountMinor: rule.amountMinor,
            comment: rule.title.trim(),
            workplaceId: current.settings.featureModules.multiWorkplaceEnabled
                ? rule.workplaceId
                : null,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
      if (added.isEmpty) return null;
      final updated = [...current.expenses, ...added]
        ..sort((a, b) => b.date.compareTo(a.date));
      return current.copyWith(expenses: updated);
    });
  }

  Future<bool> saveExpense({
    String? id,
    required DateTime date,
    required ExpenseCategory category,
    required int amountMinor,
    required String comment,
    String? workplaceId,
    bool preserveNullWorkplace = false,
  }) {
    return _mutateAndSave((current) {
      final now = DateTime.now();
      final existing = id == null
          ? null
          : current.expenses.where((e) => e.id == id).firstOrNull;
      if (id != null && existing == null) return null;
      final multiWp = current.settings.featureModules.multiWorkplaceEnabled;
      final effectiveWorkplaceId = !multiWp
          ? null
          : (preserveNullWorkplace
                ? workplaceId
                : (workplaceId ??
                      existing?.workplaceId ??
                      current.settings.activeWorkplaceId));
      final item = Expense(
        id: id ?? _uuid.v4(),
        date: DateTime(date.year, date.month, date.day),
        category: category,
        amountMinor: amountMinor < 0 ? 0 : amountMinor,
        comment: comment.trim(),
        workplaceId: effectiveWorkplaceId,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      );
      final updated = [...current.expenses.where((e) => e.id != item.id), item]
        ..sort((a, b) => b.date.compareTo(a.date));
      return current.copyWith(expenses: updated);
    });
  }

  Future<bool> deleteExpense(String id) {
    return _mutateAndSave(
      (current) => current.copyWith(
        expenses: current.expenses.where((e) => e.id != id).toList(),
      ),
    );
  }

  // --- AQSI Online Sync & Offline/Online Separation ---

  /// Explicitly imported JSON for a learned template never changes AQSI credentials,
  /// settings or other sources and never removes a shift from another source.
  Future<bool> importLearnedShiftData(
    AqsiMePayload payload,
    String sourceId, {
    String? workplaceId,
  }) {
    if (!RegExp(r'^[0-9a-f-]{36}$').hasMatch(sourceId)) {
      return Future.value(false);
    }
    return _mutateAndSave((current) {
      final resolvedWp = current.settings.featureModules.multiWorkplaceEnabled
          ? workplaceId
          : null;
      if (resolvedWp != null &&
          !current.workplaces.any((w) => w.id == resolvedWp)) {
        return null;
      }
      return _aqsiSyncService
          .mergePayloadIntoState(
            current,
            payload,
            workplaceId: resolvedWp,
            learnedSourceId: sourceId,
          )
          .state;
    });
  }

  /// Synchronizes a saved learned template manually from its HTTPS endpoint or
  /// an explicit in-memory JSON string, preserving all AQSI and offline shifts.
  Future<AqsiSyncResult> syncLearnedTemplate(
    LearnedShiftTemplate template, {
    String? manualRawJson,
  }) async {
    template.validate();
    if (!mounted || !state.hasValue) {
      throw const LearnedImportException(
        LearnedImportErrorCode.invalidTemplate,
        'App state is not loaded',
      );
    }
    final startEpoch = _learnedEpochFor(template.id);
    final raw = manualRawJson ?? await _learnedFetcher(template.endpoint);
    final payload = LearnedShiftImporter.preview(raw, template);

    return _enqueue(() async {
      if (!mounted ||
          !state.hasValue ||
          _learnedEpochFor(template.id) != startEpoch) {
        throw const LearnedImportException(
          LearnedImportErrorCode.invalidTemplate,
          'Template was updated or removed while syncing',
        );
      }
      final current = state.requireValue;
      final resolvedWp = current.settings.featureModules.multiWorkplaceEnabled
          ? template.workplaceId
          : null;
      if (resolvedWp != null &&
          !current.workplaces.any((w) => w.id == resolvedWp)) {
        throw const LearnedImportException(
          LearnedImportErrorCode.invalidTemplate,
          'Bound workplace no longer exists',
        );
      }
      final result = _aqsiSyncService.mergePayloadIntoState(
        current,
        payload,
        workplaceId: resolvedWp,
        learnedSourceId: template.id,
      );
      _barrierVersion++;
      final persisted = await _persistSnapshot(result.state, previous: current);
      if (!persisted) {
        throw StateError('Failed to save learned shifts.');
      }
      return result;
    });
  }

  /// Deletes a saved learned template and optionally removes ONLY shifts tagged
  /// with `learned:<sourceId>:`, leaving AQSI, other templates, and offline data intact.
  Future<bool> deleteLearnedTemplate(
    String sourceId, {
    bool removeShifts = false,
  }) async {
    if (!RegExp(r'^[0-9a-f-]{36}$').hasMatch(sourceId)) {
      return false;
    }
    bumpLearnedEpoch(sourceId);
    await _learnedStore.delete(sourceId);
    if (!removeShifts) return true;
    final prefix = 'learned:$sourceId:';
    return _mutateAndSave((current) {
      final remaining = current.shifts
          .where(
            (s) =>
                !(s.origin == DataOrigin.online &&
                    (s.externalId?.startsWith(prefix) ?? false)),
          )
          .toList();
      final hasOnlineLeft = remaining.any((s) => s.origin == DataOrigin.online);
      final nextVis =
          (!hasOnlineLeft &&
              current.settings.dataVisibilityMode ==
                  DataVisibilityMode.onlineOnly)
          ? DataVisibilityMode.combined
          : current.settings.dataVisibilityMode;
      return current.copyWith(
        shifts: List<Shift>.unmodifiable(remaining),
        settings: current.settings.copyWith(dataVisibilityMode: nextVis),
      );
    });
  }

  Future<AqsiSyncResult> connectAqsiInvite(
    String rawInput, {
    String? workplaceId,
  }) async {
    if (!mounted || !state.hasValue) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.notConnected,
        'App state is not loaded.',
      );
    }
    final requestEpoch = ++_aqsiGeneration;
    final initialSnapshot = state.requireValue;
    final requestedWp = _resolveAqsiWorkplaceId(initialSnapshot, workplaceId);

    if (AqsiSyncService.looksLikeMeJson(rawInput)) {
      final payload = AqsiSyncService.parseBrowserImportJson(rawInput);
      return _commitAqsiPayload(
        payload: payload,
        workplaceId: requestedWp,
        requestEpoch: requestEpoch,
      );
    }

    // Perform HTTP accept/fetch OUTSIDE the persistence queue so slow networks
    // never stall user shift/payout saves.
    final creds = await _aqsiSyncService.acceptOrReuseInvite(rawInput);
    final payload = await _aqsiSyncService.fetchMe();
    return _commitAqsiPayload(
      payload: payload,
      workplaceId: requestedWp,
      originUrl: creds.origin,
      enableOnlineSync: true,
      requestEpoch: requestEpoch,
    );
  }

  Future<AqsiSyncResult> syncAqsiOnline({String? manualJson}) async {
    if (!mounted || !state.hasValue) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.notConnected,
        'App state is not loaded.',
      );
    }
    final requestEpoch = ++_aqsiGeneration;
    final initialSnapshot = state.requireValue;
    final requestedWp = _resolveAqsiWorkplaceId(
      initialSnapshot,
      initialSnapshot.settings.aqsiWorkplaceId,
    );

    if (manualJson != null && manualJson.trim().isNotEmpty) {
      final payload = AqsiSyncService.parseBrowserImportJson(manualJson);
      return _commitAqsiPayload(
        payload: payload,
        workplaceId: requestedWp,
        requestEpoch: requestEpoch,
      );
    }

    final creds = await _aqsiSyncService.loadSession();
    final payload = await _aqsiSyncService.fetchMe();
    return _commitAqsiPayload(
      payload: payload,
      workplaceId: requestedWp,
      originUrl: creds?.origin ?? initialSnapshot.settings.aqsiOriginUrl,
      enableOnlineSync: true,
      requestEpoch: requestEpoch,
    );
  }

  Future<AqsiSyncResult> _commitAqsiPayload({
    required AqsiMePayload payload,
    required String? workplaceId,
    required int requestEpoch,
    String? originUrl,
    bool? enableOnlineSync,
  }) {
    final startAqsiEpoch = _aqsiEpoch;
    return _enqueue(() async {
      if (!mounted || !state.hasValue) {
        throw const AqsiSyncException(
          AqsiSyncErrorCode.notConnected,
          'App state is not loaded.',
        );
      }
      if (_aqsiEpoch != startAqsiEpoch || _aqsiGeneration != requestEpoch) {
        throw const AqsiSyncException(
          AqsiSyncErrorCode.notConnected,
          'AQSI sync was superseded or disconnected while in flight.',
        );
      }
      final current = state.requireValue;
      final resolvedWp = _resolveAqsiWorkplaceId(current, workplaceId);
      final result = _aqsiSyncService.mergePayloadIntoState(
        current,
        payload,
        workplaceId: resolvedWp,
        originUrl: originUrl,
        enableOnlineSync: enableOnlineSync,
      );
      _barrierVersion++;
      final persisted = await _persistSnapshot(result.state, previous: current);
      if (!persisted) {
        throw StateError('Failed to save synced AQSI shifts.');
      }
      return result;
    });
  }

  Future<bool> disconnectAqsi({bool removeOnlineShifts = false}) {
    _aqsiGeneration++;
    _aqsiEpoch++;
    return _enqueue(() async {
      await _aqsiSyncService.logout();
      if (!mounted || !state.hasValue) return false;
      final current = state.requireValue;
      final next = _aqsiSyncService.clearOnlineData(
        current,
        removeOnlineShifts: removeOnlineShifts,
      );
      _barrierVersion++;
      return _persistSnapshot(next, previous: current);
    });
  }

  Future<bool> showAllShiftData() {
    return _mutateAndSave(
      (current) => current.copyWith(
        settings: current.settings.copyWith(
          dataVisibilityMode: DataVisibilityMode.combined,
          clearActiveWorkplaceId: true,
        ),
      ),
    );
  }

  Future<bool> setDataVisibilityMode(DataVisibilityMode mode) {
    return _mutateAndSave(
      (current) => current.copyWith(
        settings: current.settings.copyWith(dataVisibilityMode: mode),
      ),
    );
  }

  Future<bool> setAqsiWorkplaceId(String? workplaceId) {
    return _mutateAndSave((current) {
      final resolved = current.settings.featureModules.multiWorkplaceEnabled
          ? workplaceId
          : null;
      return current.copyWith(
        settings: resolved == null
            ? current.settings.copyWith(clearAqsiWorkplaceId: true)
            : current.settings.copyWith(aqsiWorkplaceId: resolved),
      );
    });
  }

  Future<bool> toggleOnlineSyncEnabled(bool enabled) {
    return _mutateAndSave(
      (current) => current.copyWith(
        settings: current.settings.copyWith(onlineSyncEnabled: enabled),
      ),
    );
  }

  String? _resolveAqsiWorkplaceId(AppState current, String? requested) {
    if (!current.settings.featureModules.multiWorkplaceEnabled) return null;
    return requested ?? current.settings.aqsiWorkplaceId;
  }

  String exportBackup() => _data.toBackupJson();
}
