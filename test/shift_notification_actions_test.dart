import 'package:aperture_grafik/application/app_controller.dart';
import 'package:aperture_grafik/core/notifications/notification_service.dart';
import 'package:aperture_grafik/data/app_repository.dart';
import 'package:aperture_grafik/domain/models.dart';
import 'package:aperture_grafik/domain/shift_reminder_target.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryRepository implements AppRepository {
  MemoryRepository(this.value, {this.fail = false});
  AppState value;
  final bool fail;
  @override
  Future<AppState> load() async => value;
  @override
  Future<void> save(AppState state) async {
    if (fail) throw StateError('save failed');
    value = state;
  }

  @override
  Future<void> replace(AppState state) => save(state);
}

AppState fixture({bool overnight = false, bool multiple = false}) {
  final base = AppState.initial();
  final schedule = Schedule(
    type: ScheduleType.weekdays,
    anchorDate: DateTime(2026, 1, 1),
    weekdays: const {1, 2, 3, 4, 5, 6, 7},
    start: WorkTime(overnight ? 21 : 9, 0),
    end: WorkTime(overnight ? 6 : 17, 0),
  );
  return base.copyWith(
    schedule: schedule,
    settings: base.settings.copyWith(
      onboardingComplete: true,
      activeWorkplaceId: multiple ? 'b' : null,
      featureModules: FeatureModules(multiWorkplaceEnabled: multiple),
    ),
    workplaces: multiple
        ? [
            Workplace(
              id: 'a',
              name: 'A',
              colorValue: 0,
              schedule: schedule,
              payment: base.payment,
            ),
            Workplace(
              id: 'b',
              name: 'B',
              colorValue: 0,
              schedule: schedule,
              payment: base.payment,
            ),
          ]
        : [],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 25, 18);

  test('overnight notification keeps the starting date', () {
    final s = fixture(overnight: true);
    final target = NotificationService.nextIncompleteShift(
      s,
      DateTime(2026, 12, 25, 7),
    )!;
    expect(target.date, DateTime(2026, 12, 24));
    expect(target.end, DateTime(2026, 12, 25, 6));
    expect(ShiftReminderTarget.fromPayload(target.payload)!.date, target.date);
    expect(target.canResolve(s, DateTime(2026, 12, 25, 7)), isTrue);
  });

  test('reject malformed, future, stale, and already disabled targets', () {
    final s = fixture();
    final t = NotificationService.nextIncompleteShift(s, now)!;
    expect(ShiftReminderTarget.fromPayload('{}'), isNull);
    expect(
      ShiftReminderTarget.fromPayload(
        t.payload.replaceAll('shift_reminder_v1', 'payout'),
      ),
      isNull,
    );
    expect(
      t.canResolve(s, t.end.subtract(const Duration(minutes: 1))),
      isFalse,
    );
    expect(t.canResolve(s, t.end.add(const Duration(days: 5))), isFalse);
    expect(
      t.canResolve(
        s.copyWith(settings: s.settings.copyWith(notificationsEnabled: false)),
        now,
      ),
      isFalse,
    );
    expect(
      t.canResolve(
        s.copyWith(
          schedule: Schedule(
            type: ScheduleType.manual,
            anchorDate: t.date,
            weekdays: const {},
            start: const WorkTime(9, 0),
            end: const WorkTime(17, 0),
          ),
        ),
        now,
      ),
      isFalse,
    );
  });

  test(
    'day off persists zero earnings, zero time and no expense; duplicate taps no-op',
    () async {
      final s = fixture();
      final repo = MemoryRepository(s);
      final c = AppController(repo);
      await c.initialize();
      final t = NotificationService.nextIncompleteShift(s, now)!;
      final results = await Future.wait([
        c.markReminderDayOff(t, now: now),
        c.markReminderDayOff(t, now: now),
      ]);
      expect(results, [true, false]);
      final saved = repo.value.shifts.single;
      expect(saved.date, t.date);
      expect(saved.kind, ShiftKind.dayOff);
      expect(saved.earningsMinor, 0);
      expect(saved.revenueMinor, 0);
      expect(saved.actualStart, saved.actualEnd);
      expect(repo.value.expenses, isEmpty);
      expect(
        NotificationService.shouldRescheduleForStateChange(s, repo.value),
        isTrue,
      );
      expect(
        NotificationService.nextIncompleteShift(repo.value, now)?.date,
        isNot(t.date),
      );
      expect(t.canResolve(repo.value, now), isFalse);
      c.dispose();
    },
  );

  test(
    'two workplaces stay separate; current active workplace cannot redirect notification',
    () async {
      final s = fixture(multiple: true);
      final repo = MemoryRepository(s);
      final c = AppController(repo);
      await c.initialize();
      final t = NotificationService.nextIncompleteShift(s, now)!;
      expect(t.workplaceId, 'a');
      expect(await c.markReminderDayOff(t, now: now), isTrue);
      expect(repo.value.shifts.single.workplaceId, 'a');
      final second = NotificationService.nextIncompleteShift(repo.value, now)!;
      // The other workplace may be selected before the second date at A.
      expect(second.date, t.date);
      expect(second.workplaceId, 'b');
      c.dispose();
    },
  );

  test('failed write restores data and does not resolve target', () async {
    final s = fixture();
    final repo = MemoryRepository(s, fail: true);
    final c = AppController(repo);
    await c.initialize();
    final t = NotificationService.nextIncompleteShift(s, now)!;
    expect(await c.markReminderDayOff(t, now: now), isFalse);
    expect(repo.value.shifts, isEmpty);
    expect(t.canResolve(c.state.requireValue, now), isTrue);
    c.dispose();
  });

  test(
    'existing genuine worked shift and earnings are never overwritten',
    () async {
      final s = fixture();
      final repo = MemoryRepository(s);
      final c = AppController(repo);
      await c.initialize();
      final t = NotificationService.nextIncompleteShift(s, now)!;
      await c.saveShift(
        date: t.date,
        kind: ShiftKind.scheduled,
        start: t.start,
        end: t.end,
        colleagueIds: const [],
        revenueMinor: 100000,
        comment: 'worked',
      );
      final earnings = repo.value.shifts.single.earningsMinor;
      expect(earnings, greaterThan(0));
      expect(await c.markReminderDayOff(t, now: now), isFalse);
      expect(repo.value.shifts.single.earningsMinor, earnings);
      expect(repo.value.shifts.single.comment, 'worked');
      c.dispose();
    },
  );

  test('worked action has exact workplace and cannot double-log', () async {
    final s = fixture(multiple: true);
    final repo = MemoryRepository(s);
    final c = AppController(repo);
    await c.initialize();
    final t = NotificationService.nextIncompleteShift(s, DateTime.now())!;
    expect(t.end.isBefore(DateTime.now()), isTrue);
    Future<void> save() => c.saveShift(
      date: t.date,
      kind: ShiftKind.scheduled,
      start: t.start,
      end: t.end,
      colleagueIds: const [],
      revenueMinor: 0,
      comment: 'worked',
      reminderTarget: t,
    );
    await Future.wait([save(), save()]);
    expect(repo.value.shifts.single.workplaceId, t.workplaceId);
    expect(repo.value.shifts.single.earningsMinor, greaterThan(0));
    c.dispose();
  });
}
