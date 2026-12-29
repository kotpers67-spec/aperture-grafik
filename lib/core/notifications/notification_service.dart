import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../../domain/finance_service.dart';
import '../../domain/models.dart';
import '../../domain/schedule_service.dart';
import '../../domain/shift_reminder_target.dart';
import '../../domain/update_service.dart';

enum PayoutNotificationType {
  eve, // 18:00 on the day before
  dayOf, // 10:00 on the payout day
  followUp, // 10:00 on subsequent days if unrecorded
}

class PayoutNotificationEvent {
  const PayoutNotificationEvent({
    required this.kind,
    required this.type,
    required this.payoutDate,
    required this.triggerTime,
    this.daysOverdue = 0,
    this.workplaceId,
    this.workplaceName,
  });

  final PayoutKind kind;
  final PayoutNotificationType type;
  final DateTime payoutDate;
  final DateTime triggerTime;
  final int daysOverdue;
  final String? workplaceId;
  final String? workplaceName;
}

typedef _NotificationScope = ({
  String? workplaceId,
  String? workplaceName,
  Schedule schedule,
  PaymentSettings payment,
});

class ShiftReminderAction {
  const ShiftReminderAction(this.target, this.dayOff);
  final ShiftReminderTarget target;
  final bool dayOff;
}

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();
  static const _endNotificationId = 1000;
  static const _firstRepeatNotificationId = 1001;
  static const _repeatReminderCount = 96;

  static const _firstPayoutNotificationId = 2000;
  static const _maxPayoutReminderCount = 48;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static const ScheduleService _schedule = ScheduleService();
  final pendingShiftAction = ValueNotifier<ShiftReminderAction?>(null);

  static const workedActionId = 'shift_worked_v1';
  static const dayOffActionId = 'shift_day_off_v1';

  void _receiveResponse(NotificationResponse response) {
    final payload = response.payload?.trim();
    if (payload != null && payload.toLowerCase().endsWith('.apk')) {
      unawaited(() async {
        try {
          await const UpdateService().installApk(payload);
        } catch (_) {}
      }());
      return;
    }
    final target = ShiftReminderTarget.fromPayload(response.payload);
    if (target == null) return;
    final action = response.actionId;
    if (action != null &&
        action.isNotEmpty &&
        action != workedActionId &&
        action != dayOffActionId) {
      return;
    }
    pendingShiftAction.value = ShiftReminderAction(
      target,
      action == dayOffActionId,
    );
  }

  static const FinanceService _finance = FinanceService();

  bool _initialized = false;
  bool _tzInitialized = false;
  Future<void> _scheduleTail = Future<void>.value();
  int _scheduleGeneration = 0;

  static bool _scheduleChanged(Schedule a, Schedule b) =>
      a.type != b.type ||
      a.anchorDate != b.anchorDate ||
      a.start.hour != b.start.hour ||
      a.start.minute != b.start.minute ||
      a.end.hour != b.end.hour ||
      a.end.minute != b.end.minute ||
      a.customWorkDays != b.customWorkDays ||
      a.customRestDays != b.customRestDays ||
      a.weekdays.length != b.weekdays.length ||
      !a.weekdays.containsAll(b.weekdays);

  static bool _paymentChanged(PaymentSettings a, PaymentSettings b) =>
      a.advanceDay != b.advanceDay ||
      a.salaryDay != b.salaryDay ||
      a.payoutCycle != b.payoutCycle ||
      a.shiftWeekendPayout != b.shiftWeekendPayout;

  static bool shouldRescheduleForStateChange(AppState previous, AppState next) {
    final a = previous.settings;
    final b = next.settings;
    if (a.language != b.language ||
        a.privacyHidden != b.privacyHidden ||
        a.notificationsEnabled != b.notificationsEnabled ||
        a.payoutNotificationsEnabled != b.payoutNotificationsEnabled ||
        a.activeWorkplaceId != b.activeWorkplaceId ||
        a.featureModules.multiWorkplaceEnabled !=
            b.featureModules.multiWorkplaceEnabled) {
      return true;
    }

    if (_scheduleChanged(previous.schedule, next.schedule)) {
      return true;
    }

    if (_paymentChanged(previous.payment, next.payment)) {
      return true;
    }

    if (previous.workplaces.length != next.workplaces.length ||
        previous.workplaces.any((oldWp) {
          final newWp = next.workplaces
              .where((w) => w.id == oldWp.id)
              .firstOrNull;
          return newWp == null ||
              oldWp.archived != newWp.archived ||
              oldWp.name != newWp.name ||
              _scheduleChanged(oldWp.schedule, newWp.schedule) ||
              _paymentChanged(oldWp.payment, newWp.payment);
        })) {
      return true;
    }

    if (previous.shifts.length != next.shifts.length ||
        previous.shifts.any((oldShift) {
          final newShift = next.shifts
              .where((shift) => shift.id == oldShift.id)
              .firstOrNull;
          return newShift == null ||
              oldShift.date != newShift.date ||
              oldShift.actualStart != newShift.actualStart ||
              oldShift.actualEnd != newShift.actualEnd ||
              oldShift.kind != newShift.kind ||
              oldShift.workplaceId != newShift.workplaceId;
        })) {
      return true;
    }

    if (previous.payouts.length != next.payouts.length ||
        previous.payouts.any((oldPayout) {
          final newPayout = next.payouts
              .where((payout) => payout.id == oldPayout.id)
              .firstOrNull;
          return newPayout == null ||
              oldPayout.date != newPayout.date ||
              oldPayout.kind != newPayout.kind ||
              oldPayout.workplaceId != newPayout.workplaceId ||
              oldPayout.periodMonthIso != newPayout.periodMonthIso;
        })) {
      return true;
    }

    return false;
  }

  static tz.Location _resolveDeviceLocation() {
    final now = DateTime.now();
    final tzName = now.timeZoneName;
    if (tz.timeZoneDatabase.locations.containsKey(tzName)) {
      return tz.getLocation(tzName);
    }
    // Prefer fixed DST-free Etc/GMT±H zone for whole-hour offsets so Android
    // short abbreviations (e.g. 'MSK', '+03') never resolve to a zone with
    // opposite seasonal DST transitions.
    if (now.timeZoneOffset.inMinutes % 60 == 0) {
      final offsetHours = now.timeZoneOffset.inHours;
      final etcName = offsetHours == 0
          ? 'Etc/GMT'
          : (offsetHours > 0
                ? 'Etc/GMT-$offsetHours'
                : 'Etc/GMT+${-offsetHours}');
      if (tz.timeZoneDatabase.locations.containsKey(etcName)) {
        return tz.getLocation(etcName);
      }
    }
    final offsetMs = now.timeZoneOffset.inMilliseconds;
    for (final entry in tz.timeZoneDatabase.locations.entries) {
      final candidate = tz.TZDateTime.from(now.toUtc(), entry.value);
      if (candidate.timeZoneOffset.inMilliseconds == offsetMs) {
        return entry.value;
      }
    }
    return tz.getLocation('Europe/Moscow');
  }

  void refreshLocalTimezone() {
    try {
      if (!_tzInitialized) {
        tz.initializeTimeZones();
        _tzInitialized = true;
      }
      tz.setLocalLocation(_resolveDeviceLocation());
    } catch (_) {}
  }

  Future<void> initialize() async {
    try {
      refreshLocalTimezone();
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings(
            '@drawable/ic_launcher_monochrome_swiss',
          ),
        ),
        onDidReceiveNotificationResponse: _receiveResponse,
      );
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true &&
          launch?.notificationResponse != null) {
        _receiveResponse(launch!.notificationResponse!);
      }
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.requestNotificationsPermission();
      _initialized = true;
    } catch (_) {
      _initialized = false;
    }
  }

  Future<void> scheduleAll(AppState state) {
    final generation = ++_scheduleGeneration;
    final op = _scheduleTail.then((_) async {
      if (!_initialized || generation != _scheduleGeneration) return;
      refreshLocalTimezone();
      await scheduleNextEndReminder(state, generation: generation);
      if (generation != _scheduleGeneration) return;
      await schedulePayoutReminders(state, generation: generation);
    });
    _scheduleTail = op.catchError((Object _) {});
    return op;
  }

  Future<void> _safeZonedSchedule(
    int id,
    String title,
    String body,
    tz.TZDateTime scheduledDate,
    NotificationDetails details, {
    String? payload,
  }) async {
    try {
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        scheduledDate,
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: payload,
      );
    } catch (_) {
      // Ignore scheduling failures on restricted devices or missing permissions.
    }
  }

  /// Schedules the end notification and 30-minute reminders for the next two
  /// days. Saving a shift updates [AppState], which cancels the batch; opening
  /// the app with an unfinished shift refreshes the two-day reminder window.
  Future<void> scheduleNextEndReminder(
    AppState state, {
    int? generation,
  }) async {
    if (!_initialized) return;
    refreshLocalTimezone();
    await _cancelShiftReminders();
    if (generation != null && generation != _scheduleGeneration) return;
    if (!state.settings.notificationsEnabled) return;

    final now = DateTime.now();
    final reminder = nextIncompleteShift(state, now);
    if (reminder == null) return;
    final target = reminder.end;
    final dateLabel =
        '${reminder.date.day.toString().padLeft(2, '0')}.${reminder.date.month.toString().padLeft(2, '0')}';
    final workplace = state.settings.privacyHidden
        ? null
        : reminder.workplace(state)?.name;
    final label = workplace == null ? dateLabel : '$dateLabel · $workplace';

    final isRussian = state.settings.language == AppLanguage.russian;
    final nowBeforeEnd = DateTime.now();
    if (target.isAfter(nowBeforeEnd)) {
      await _safeZonedSchedule(
        _endNotificationId,
        isRussian ? 'Смена закончилась · $label' : 'Shift has ended · $label',
        isRussian
            ? 'Заполните коллег, выручку и комментарий за смену.'
            : 'Add colleagues, revenue, and an optional comment.',
        tz.TZDateTime.from(target, tz.local),
        _shiftNotificationDetails(isRussian),
        payload: reminder.payload,
      );
    }

    final scheduleNow = DateTime.now();
    final firstReminder = target.isAfter(scheduleNow)
        ? target.add(const Duration(minutes: 30))
        : nextHalfHourAfter(scheduleNow);
    for (var index = 0; index < _repeatReminderCount; index++) {
      if (generation != null && generation != _scheduleGeneration) return;
      final scheduledAt = firstReminder.add(Duration(minutes: 30 * index));
      if (!scheduledAt.isAfter(DateTime.now())) {
        continue;
      }
      await _safeZonedSchedule(
        _firstRepeatNotificationId + index,
        isRussian
            ? 'Заполните данные о смене · $label'
            : 'Complete shift details · $label',
        isRussian
            ? 'Напоминание: укажите коллег и выручку за завершённую смену.'
            : 'Reminder: add colleagues and revenue for the finished shift.',
        tz.TZDateTime.from(
          firstReminder.add(Duration(minutes: 30 * index)),
          tz.local,
        ),
        _shiftNotificationDetails(isRussian),
        payload: reminder.payload,
      );
    }
  }

  /// Schedules advance and salary payout notifications for upcoming months.
  /// Fires at 18:00 the day before, 10:00 on the payout day, and subsequent days
  /// at 10:00 until the user records the payout in the app.
  Future<void> schedulePayoutReminders(
    AppState state, {
    int? generation,
  }) async {
    if (!_initialized) return;
    refreshLocalTimezone();
    await _cancelPayoutReminders();
    if (generation != null && generation != _scheduleGeneration) return;
    if (!state.settings.notificationsEnabled ||
        !state.settings.payoutNotificationsEnabled) {
      return;
    }

    final now = DateTime.now();
    final isRussian = state.settings.language == AppLanguage.russian;
    final events = computeUpcomingPayoutEvents(
      state,
      now,
      count: _maxPayoutReminderCount,
    );

    for (var i = 0; i < events.length && i < _maxPayoutReminderCount; i++) {
      if (generation != null && generation != _scheduleGeneration) return;
      final event = events[i];
      if (!event.triggerTime.isAfter(DateTime.now())) continue;
      final title = _eventTitle(event, isRussian);
      final body = _eventBody(event, isRussian, i);

      await _safeZonedSchedule(
        _firstPayoutNotificationId + i,
        title,
        body,
        tz.TZDateTime.from(event.triggerTime, tz.local),
        _payoutNotificationDetails,
      );
    }
  }

  static List<_NotificationScope> _activeScopes(AppState state) {
    if (state.settings.featureModules.multiWorkplaceEnabled) {
      final nonArchived = state.workplaces.where((w) => !w.archived).toList();
      if (nonArchived.isNotEmpty) {
        return nonArchived
            .map(
              (w) => (
                workplaceId: w.id,
                workplaceName: w.name,
                schedule: w.schedule,
                payment: w.payment,
              ),
            )
            .toList();
      }
      final wpId = state.settings.activeWorkplaceId;
      final wpName = wpId == null
          ? null
          : state.workplaces.where((w) => w.id == wpId).firstOrNull?.name;
      return [
        (
          workplaceId: wpId,
          workplaceName: wpName,
          schedule: _finance.scheduleForWorkplace(state, wpId),
          payment: _finance.paymentForWorkplace(state, wpId),
        ),
      ];
    }
    return [
      (
        workplaceId: null,
        workplaceName: null,
        schedule: state.schedule,
        payment: state.payment,
      ),
    ];
  }

  static DateTime _adjustWeekendPayout(DateTime date, bool shiftWeekend) {
    if (!shiftWeekend) return date;
    if (date.weekday == DateTime.saturday) {
      return DateTime(date.year, date.month, date.day - 1);
    }
    if (date.weekday == DateTime.sunday) {
      return DateTime(date.year, date.month, date.day - 2);
    }
    return date;
  }

  static int _calendarDaysBetween(DateTime from, DateTime to) =>
      DateTime.utc(to.year, to.month, to.day)
          .difference(DateTime.utc(from.year, from.month, from.day))
          .inDays;

  static bool hasRecordedPayout(
    AppState state,
    PayoutKind kind,
    int year,
    int month, {
    String? workplaceId,
  }) {
    final payment = _finance.paymentForWorkplace(state, workplaceId);
    return state.payouts.any((p) {
      if (workplaceId != null && p.workplaceId != workplaceId) return false;
      if (p.kind != kind) return false;
      final accrual = _finance.payoutAccrualMonthFor(p, payment);
      return accrual.year == year && accrual.month == month;
    });
  }

  static void _appendEventGroup({
    required List<PayoutNotificationEvent> results,
    required DateTime now,
    required DateTime today,
    required PayoutKind kind,
    required DateTime payoutDate,
    String? workplaceId,
    String? workplaceName,
  }) {
    final eveTrigger = DateTime(
      payoutDate.year,
      payoutDate.month,
      payoutDate.day - 1,
      18,
      0,
    );
    if (eveTrigger.isAfter(now)) {
      results.add(
        PayoutNotificationEvent(
          kind: kind,
          type: PayoutNotificationType.eve,
          payoutDate: payoutDate,
          triggerTime: eveTrigger,
          workplaceId: workplaceId,
          workplaceName: workplaceName,
        ),
      );
    }

    final dayOfTrigger = DateTime(
      payoutDate.year,
      payoutDate.month,
      payoutDate.day,
      10,
      0,
    );
    if (dayOfTrigger.isAfter(now)) {
      results.add(
        PayoutNotificationEvent(
          kind: kind,
          type: PayoutNotificationType.dayOf,
          payoutDate: payoutDate,
          triggerTime: dayOfTrigger,
          workplaceId: workplaceId,
          workplaceName: workplaceName,
        ),
      );
    }

    for (var dayOffset = 1; dayOffset <= 4; dayOffset++) {
      final followUpDate = DateTime(
        payoutDate.year,
        payoutDate.month,
        payoutDate.day + dayOffset,
      );
      final followUpTrigger = DateTime(
        followUpDate.year,
        followUpDate.month,
        followUpDate.day,
        10,
        0,
      );
      if (followUpTrigger.isAfter(now) &&
          _calendarDaysBetween(today, followUpDate) <= 180) {
        results.add(
          PayoutNotificationEvent(
            kind: kind,
            type: PayoutNotificationType.followUp,
            payoutDate: payoutDate,
            triggerTime: followUpTrigger,
            daysOverdue: dayOffset,
            workplaceId: workplaceId,
            workplaceName: workplaceName,
          ),
        );
      }
    }
  }

  static List<PayoutNotificationEvent> computeUpcomingPayoutEvents(
    AppState state,
    DateTime now, {
    int count = 24,
  }) {
    final results = <PayoutNotificationEvent>[];
    final today = DateTime(now.year, now.month, now.day);
    final scopes = _activeScopes(state);

    for (final scope in scopes) {
      final payment = scope.payment;
      final wpId = scope.workplaceId;
      final wpName = scope.workplaceName;

      switch (payment.payoutCycle) {
        case PayoutCycle.daily:
          break;
        case PayoutCycle.twiceMonthly:
        case PayoutCycle.monthly:
          final kinds = payment.payoutCycle == PayoutCycle.twiceMonthly
              ? const [PayoutKind.advance, PayoutKind.salary]
              : const [PayoutKind.salary];
          for (var mOffset = -1; mOffset <= 5; mOffset++) {
            var year = now.year;
            var month = now.month + mOffset;
            while (month < 1) {
              year--;
              month += 12;
            }
            while (month > 12) {
              year++;
              month -= 12;
            }

            for (final kind in kinds) {
              if (hasRecordedPayout(
                state,
                kind,
                year,
                month,
                workplaceId: wpId,
              )) {
                continue;
              }
              final targetDay = kind == PayoutKind.advance
                  ? payment.advanceDay
                  : payment.salaryDay;
              final logicalDate = resolveMonthDay(year, month, targetDay);
              final payoutDate = _adjustWeekendPayout(
                logicalDate,
                payment.shiftWeekendPayout,
              );
              _appendEventGroup(
                results: results,
                now: now,
                today: today,
                kind: kind,
                payoutDate: payoutDate,
                workplaceId: wpId,
                workplaceName: wpName,
              );
            }
          }
        case PayoutCycle.weekly:
          final targetWeekday =
              (payment.salaryDay >= 1 && payment.salaryDay <= 7)
              ? payment.salaryDay
              : DateTime.friday;
          final daysBack = (today.weekday - targetWeekday) % 7;
          final base = DateTime(today.year, today.month, today.day - daysBack);
          for (var w = -1; w <= 8; w++) {
            final logical = DateTime(base.year, base.month, base.day + w * 7);
            final payoutDate = _adjustWeekendPayout(
              logical,
              payment.shiftWeekendPayout,
            );
            final winStart = DateTime(
              logical.year,
              logical.month,
              logical.day - 3,
            );
            final winEnd = DateTime(
              logical.year,
              logical.month,
              logical.day + 3,
            );
            final closed = state.payouts.any((p) {
              if (wpId != null && p.workplaceId != wpId) return false;
              final pd = DateTime(p.date.year, p.date.month, p.date.day);
              return !pd.isBefore(winStart) && !pd.isAfter(winEnd);
            });
            if (closed) continue;
            _appendEventGroup(
              results: results,
              now: now,
              today: today,
              kind: PayoutKind.salary,
              payoutDate: payoutDate,
              workplaceId: wpId,
              workplaceName: wpName,
            );
          }
        case PayoutCycle.biweekly:
          final anchor = DateTime(
            scope.schedule.anchorDate.year,
            scope.schedule.anchorDate.month,
            scope.schedule.anchorDate.day,
          );
          final diff = _calendarDaysBetween(anchor, today);
          final startStep = diff > 0 ? (diff ~/ 14) : 1;
          for (var step = startStep; step <= startStep + 5; step++) {
            if (step < 1) continue;
            final logical = DateTime(
              anchor.year,
              anchor.month,
              anchor.day + step * 14,
            );
            final payoutDate = _adjustWeekendPayout(
              logical,
              payment.shiftWeekendPayout,
            );
            final winStart = DateTime(
              logical.year,
              logical.month,
              logical.day - 6,
            );
            final winEnd = DateTime(
              logical.year,
              logical.month,
              logical.day + 6,
            );
            final closed = state.payouts.any((p) {
              if (wpId != null && p.workplaceId != wpId) return false;
              final pd = DateTime(p.date.year, p.date.month, p.date.day);
              return !pd.isBefore(winStart) && !pd.isAfter(winEnd);
            });
            if (closed) continue;
            _appendEventGroup(
              results: results,
              now: now,
              today: today,
              kind: PayoutKind.salary,
              payoutDate: payoutDate,
              workplaceId: wpId,
              workplaceName: wpName,
            );
          }
      }
    }

    results.sort((a, b) => a.triggerTime.compareTo(b.triggerTime));
    return results.take(count).toList();
  }

  static DateTime resolveMonthDay(int year, int month, int targetDay) {
    final lastDay = DateTime(year, month + 1, 0).day;
    final clampedDay = targetDay.clamp(1, lastDay);
    return DateTime(year, month, clampedDay);
  }

  static String _eventTitle(PayoutNotificationEvent event, bool isRussian) {
    final base = switch (event.type) {
      PayoutNotificationType.eve =>
        event.kind == PayoutKind.advance
            ? (isRussian ? 'Завтра аванс' : 'Advance tomorrow')
            : (isRussian ? 'Завтра зарплата' : 'Payday tomorrow'),
      PayoutNotificationType.dayOf =>
        event.kind == PayoutKind.advance
            ? (isRussian ? 'День аванса' : 'Advance payout day')
            : (isRussian ? 'День зарплаты' : 'Salary payout day'),
      PayoutNotificationType.followUp =>
        event.kind == PayoutKind.advance
            ? (isRussian ? 'Напоминание об авансе' : 'Advance reminder')
            : (isRussian ? 'Напоминание о зарплате' : 'Salary reminder'),
    };
    final wp = event.workplaceName?.trim();
    if (wp != null && wp.isNotEmpty) {
      return '$base · $wp';
    }
    return base;
  }

  static String _eventBody(
    PayoutNotificationEvent event,
    bool isRussian,
    int seed,
  ) {
    if (isRussian) {
      switch (event.type) {
        case PayoutNotificationType.eve:
          if (event.kind == PayoutKind.advance) {
            const options = [
              'Завтра плановый день аванса. Проверьте свои смены и начисления в приложении.',
              'Завтра выплата аванса. Расчётная сумма уже доступна в графике.',
              'Напоминание: завтра день аванса. Сверьте смены перед выплатой.',
            ];
            return options[seed % options.length];
          } else {
            const options = [
              'Завтра день зарплаты. Проверьте смены и расчёт периода в приложении.',
              'Завтра плановая выплата зарплаты. Загляните в итоговую сводку периода.',
              'Расчётный период подходит к концу: завтра день зарплаты.',
            ];
            return options[seed % options.length];
          }
        case PayoutNotificationType.dayOf:
          if (event.kind == PayoutKind.advance) {
            const options = [
              'Проверьте поступление средств и отметьте получение аванса в приложении.',
              'Сегодня день аванса. Не забудьте зафиксировать выплату в графике.',
              'День аванса: проверьте счёт и внесите сумму выплаты для точного баланса.',
            ];
            return options[seed % options.length];
          } else {
            const options = [
              'Проверьте поступление средств и отметьте выплату зарплаты в приложении.',
              'Сегодня день зарплаты. Зафиксируйте полученную сумму для точной статистики.',
              'Период закрывается: проверьте зачисление и внесите зарплату в график.',
            ];
            return options[seed % options.length];
          }
        case PayoutNotificationType.followUp:
          if (event.kind == PayoutKind.advance) {
            const options = [
              'Аванс ещё не отмечен в приложении. Внесите выплату для актуального баланса.',
              'Напоминание: зафиксируйте полученный аванс в Aperture Grafik.',
              'Внесите сумму аванса в график, чтобы расчёт периода оставался точным.',
            ];
            return options[seed % options.length];
          } else {
            const options = [
              'Зарплата ещё не отмечена в приложении. Внесите выплату, чтобы закрыть период.',
              'Напоминание: отметьте выплату зарплаты в Aperture Grafik для точного учёта.',
              'Фиксируйте полученную зарплату в приложении для корректной аналитики.',
            ];
            return options[seed % options.length];
          }
      }
    } else {
      switch (event.type) {
        case PayoutNotificationType.eve:
          if (event.kind == PayoutKind.advance) {
            return 'Advance payout is scheduled for tomorrow. Review your shifts in the app.';
          } else {
            return 'Salary payout is scheduled for tomorrow. Check your period summary in the app.';
          }
        case PayoutNotificationType.dayOf:
          if (event.kind == PayoutKind.advance) {
            return 'Check your account and record the advance payout in the app.';
          } else {
            return 'Check your account and record the salary payout in the app.';
          }
        case PayoutNotificationType.followUp:
          if (event.kind == PayoutKind.advance) {
            return 'Advance payout is not recorded yet. Log it in the app to keep your balance accurate.';
          } else {
            return 'Salary payout is not recorded yet. Log it in the app to close the period.';
          }
      }
    }
  }

  Future<void> _cancelShiftReminders() async {
    if (!_initialized) return;
    for (
      var id = _endNotificationId;
      id < _firstRepeatNotificationId + _repeatReminderCount;
      id++
    ) {
      try {
        await _plugin.cancel(id);
      } catch (_) {}
    }
  }

  Future<void> _cancelPayoutReminders() async {
    if (!_initialized) return;
    for (
      var id = _firstPayoutNotificationId;
      id < _firstPayoutNotificationId + _maxPayoutReminderCount;
      id++
    ) {
      try {
        await _plugin.cancel(id);
      } catch (_) {}
    }
  }

  @visibleForTesting
  DateTime? nextIncompleteShiftEndForTest(AppState state, DateTime now) => nextIncompleteShift(state, now)?.end;

  static ShiftReminderTarget? nextIncompleteShift(
    AppState state,
    DateTime now,
  ) {
    final today = DateTime(now.year, now.month, now.day);
    ShiftReminderTarget? earliestPast;
    ShiftReminderTarget? earliestFuture;
    for (final scope in _activeScopes(state)) {
      // Preserve the workday, not the end day, for overnight shifts.
      for (var offset = -1; offset < 370; offset++) {
        final day = DateTime(today.year, today.month, today.day + offset);
        if (!_schedule.isWorkDay(scope.schedule, day)) continue;
        final reminder = ShiftReminderTarget(
          date: day,
          start: _schedule.startAt(scope.schedule, day),
          end: _schedule.endAt(scope.schedule, day),
          workplaceId: scope.workplaceId,
        );
        if (reminder.schedule(state) == null ||
            reminder.hasRecordedOutcome(state)) {
          continue;
        }
        if (!reminder.end.isAfter(now)) {
          if (earliestPast == null || reminder.end.isBefore(earliestPast.end)) {
            earliestPast = reminder;
          }
        } else {
          if (earliestFuture == null ||
              reminder.end.isBefore(earliestFuture.end)) {
            earliestFuture = reminder;
          }
          break;
        }
      }
    }
    return earliestPast ?? earliestFuture;
  }

  static DateTime nextHalfHourAfter(DateTime value) {
    final minute = value.minute < 30 ? 30 : 60;
    return DateTime(value.year, value.month, value.day, value.hour, minute);
  }

  static NotificationDetails _shiftNotificationDetails(bool isRussian) =>
      NotificationDetails(
        android: AndroidNotificationDetails(
          'shift_end',
          'Shift end reminders',
          channelDescription: 'Reminders to complete a finished shift',
          importance: Importance.high,
          priority: Priority.high,
          actions: [
            AndroidNotificationAction(
              workedActionId,
              isRussian ? 'Работал' : 'Worked',
              showsUserInterface: true,
            ),
            AndroidNotificationAction(
              dayOffActionId,
              isRussian ? 'Смены не было' : 'No shift',
              showsUserInterface: true,
            ),
          ],
        ),
      );

  static const _payoutNotificationDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'payout_reminders',
      'Payout reminders',
      channelDescription: 'Reminders on advance and salary payout days',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  static const _downloadNotificationId = 3000;

  Future<void> showDownloadProgress({
    required int percent,
    required String etaText,
    required bool isRussian,
  }) async {
    if (!_initialized) return;
    final title = isRussian ? 'Загрузка обновления' : 'Downloading update';
    final body = isRussian
        ? '$percent% · Осталось: $etaText'
        : '$percent% · Remaining: $etaText';

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'app_updates',
        isRussian ? 'Обновления приложения' : 'App updates',
        channelDescription: isRussian
            ? 'Прогресс скачивания обновлений'
            : 'Download progress of app updates',
        importance: Importance.low,
        priority: Priority.low,
        onlyAlertOnce: true,
        showProgress: true,
        maxProgress: 100,
        progress: percent,
        ongoing: true,
        autoCancel: false,
      ),
    );

    try {
      await _plugin.show(_downloadNotificationId, title, body, details);
    } catch (_) {}
  }

  Future<void> showDownloadCompleted({
    required bool isRussian,
    String? apkPath,
  }) async {
    if (!_initialized) return;
    final title = isRussian ? 'Обновление загружено' : 'Update downloaded';
    final body = isRussian
        ? 'Откройте приложение для установки'
        : 'Open the app to install';

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'app_updates',
        isRussian ? 'Обновления приложения' : 'App updates',
        channelDescription: isRussian
            ? 'Прогресс скачивания обновлений'
            : 'Download progress of app updates',
        importance: Importance.high,
        priority: Priority.high,
        autoCancel: true,
      ),
    );

    try {
      await _plugin.show(
        _downloadNotificationId,
        title,
        body,
        details,
        payload: apkPath,
      );
    } catch (_) {}
  }

  Future<void> cancelDownloadNotification() async {
    if (!_initialized) return;
    try {
      await _plugin.cancel(_downloadNotificationId);
    } catch (_) {}
  }
}
