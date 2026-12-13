import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../../domain/finance_service.dart';
import '../../domain/models.dart';
import '../../domain/schedule_service.dart';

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
  });

  final PayoutKind kind;
  final PayoutNotificationType type;
  final DateTime payoutDate;
  final DateTime triggerTime;
  final int daysOverdue;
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
  final ScheduleService _schedule = const ScheduleService();
  static const FinanceService _finance = FinanceService();

  bool _initialized = false;
  Future<void> _scheduleTail = Future<void>.value();
  int _scheduleGeneration = 0;

  static bool shouldRescheduleForStateChange(AppState previous, AppState next) {
    final a = previous.settings;
    final b = next.settings;
    if (a.language != b.language ||
        a.notificationsEnabled != b.notificationsEnabled ||
        a.payoutNotificationsEnabled != b.payoutNotificationsEnabled) {
      return true;
    }

    final oldSchedule = previous.schedule;
    final newSchedule = next.schedule;
    if (oldSchedule.type != newSchedule.type ||
        oldSchedule.anchorDate != newSchedule.anchorDate ||
        oldSchedule.start.hour != newSchedule.start.hour ||
        oldSchedule.start.minute != newSchedule.start.minute ||
        oldSchedule.end.hour != newSchedule.end.hour ||
        oldSchedule.end.minute != newSchedule.end.minute ||
        oldSchedule.weekdays.length != newSchedule.weekdays.length ||
        !oldSchedule.weekdays.containsAll(newSchedule.weekdays)) {
      return true;
    }

    final oldPayment = previous.payment;
    final newPayment = next.payment;
    if (oldPayment.advanceDay != newPayment.advanceDay ||
        oldPayment.salaryDay != newPayment.salaryDay) {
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
              oldShift.actualEnd != newShift.actualEnd;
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
              oldPayout.kind != newPayout.kind;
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
    final offsetMs = now.timeZoneOffset.inMilliseconds;
    for (final entry in tz.timeZoneDatabase.locations.entries) {
      final candidate = tz.TZDateTime.from(now.toUtc(), entry.value);
      if (candidate.timeZoneOffset.inMilliseconds == offsetMs) {
        return entry.value;
      }
    }
    return tz.getLocation('Europe/Moscow');
  }

  Future<void> initialize() async {
    try {
      tz.initializeTimeZones();
      tz.setLocalLocation(_resolveDeviceLocation());
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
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
    NotificationDetails details,
  ) async {
    try {
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        scheduledDate,
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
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
    await _cancelShiftReminders();
    if (generation != null && generation != _scheduleGeneration) return;
    if (!state.settings.notificationsEnabled) return;

    final now = DateTime.now();
    final target = _nextIncompleteShiftEnd(state, now);
    if (target == null) return;

    final isRussian = state.settings.language == AppLanguage.russian;
    if (target.isAfter(now)) {
      await _safeZonedSchedule(
        _endNotificationId,
        isRussian ? 'Смена закончилась' : 'Shift has ended',
        isRussian
            ? 'Заполните коллег, выручку и комментарий за смену.'
            : 'Add colleagues, revenue, and an optional comment.',
        tz.TZDateTime.from(target, tz.local),
        _notificationDetails,
      );
    }

    final firstReminder = target.isAfter(now)
        ? target.add(const Duration(minutes: 30))
        : nextHalfHourAfter(now);
    for (var index = 0; index < _repeatReminderCount; index++) {
      if (generation != null && generation != _scheduleGeneration) return;
      await _safeZonedSchedule(
        _firstRepeatNotificationId + index,
        isRussian ? 'Заполните данные о смене' : 'Complete shift details',
        isRussian
            ? 'Напоминание: укажите коллег и выручку за завершённую смену.'
            : 'Reminder: add colleagues and revenue for the finished shift.',
        tz.TZDateTime.from(
          firstReminder.add(Duration(minutes: 30 * index)),
          tz.local,
        ),
        _notificationDetails,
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

  static bool hasRecordedPayout(
    AppState state,
    PayoutKind kind,
    int year,
    int month,
  ) {
    final advanceDay = state.payment.advanceDay;
    final salaryDay = state.payment.salaryDay;
    final isLateMonthAdvance = advanceDay > salaryDay;
    return state.payouts.any((p) {
      if (p.kind != kind) return false;
      final accrual = kind == PayoutKind.advance
          ? _finance.advanceAccrualMonth(
              p.date,
              advanceDay: advanceDay,
              salaryDay: salaryDay,
            )
          : DateTime(
              p.date.year,
              p.date.month - (isLateMonthAdvance ? 1 : 0),
              1,
            );
      return accrual.year == year && accrual.month == month;
    });
  }

  static List<PayoutNotificationEvent> computeUpcomingPayoutEvents(
    AppState state,
    DateTime now, {
    int count = 24,
  }) {
    final results = <PayoutNotificationEvent>[];
    final today = DateTime(now.year, now.month, now.day);

    // Look at past 1 month and next 5 months to catch unrecorded past payouts + future ones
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

      for (final kind in [PayoutKind.advance, PayoutKind.salary]) {
        // If user already recorded this payout, skip completely!
        if (hasRecordedPayout(state, kind, year, month)) {
          continue;
        }

        final targetDay = kind == PayoutKind.advance
            ? state.payment.advanceDay
            : state.payment.salaryDay;
        final payoutDate = resolveMonthDay(year, month, targetDay);

        // 1. Eve reminder (18:00 day before)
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
            ),
          );
        }

        // 2. Day-of reminder (10:00 on payout day)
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
            ),
          );
        }

        // 3. Follow-up reminders for subsequent days at 10:00 (up to 4 days after)
        for (var dayOffset = 1; dayOffset <= 4; dayOffset++) {
          final followUpDate = payoutDate.add(Duration(days: dayOffset));
          final followUpTrigger = DateTime(
            followUpDate.year,
            followUpDate.month,
            followUpDate.day,
            10,
            0,
          );

          // Only schedule if it's in the future and not unreasonably far
          if (followUpTrigger.isAfter(now) &&
              followUpTrigger.difference(today).inDays <= 180) {
            results.add(
              PayoutNotificationEvent(
                kind: kind,
                type: PayoutNotificationType.followUp,
                payoutDate: payoutDate,
                triggerTime: followUpTrigger,
                daysOverdue: dayOffset,
              ),
            );
          }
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
    switch (event.type) {
      case PayoutNotificationType.eve:
        if (event.kind == PayoutKind.advance) {
          return isRussian ? 'Завтра аванс! ⏳' : 'Advance tomorrow! ⏳';
        } else {
          return isRussian ? 'Завтра зарплата! ⏳' : 'Payday tomorrow! ⏳';
        }
      case PayoutNotificationType.dayOf:
        if (event.kind == PayoutKind.advance) {
          return isRussian ? 'День аванса! 💸' : 'Advance payout day! 💸';
        } else {
          return isRussian ? 'День зарплаты! 💰' : 'Salary payout day! 💰';
        }
      case PayoutNotificationType.followUp:
        if (event.kind == PayoutKind.advance) {
          return isRussian ? 'Напоминание об авансе ☕' : 'Advance reminder ☕';
        } else {
          return isRussian ? 'Напоминание о зарплате 💳' : 'Salary reminder 💳';
        }
    }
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
              'Завтра день аванса! Скоро пополнение карты, готовься отмечать ☕💸',
              'Завтра аванс! Финансы уже на подходе, проверь свои смены в приложении ✨',
              'Завтра шекели на базе! Приготовься встречать аванс и вкусный кофе ☕',
            ];
            return options[seed % options.length];
          } else {
            const options = [
              'Завтра день зарплаты! Проверь свои смены и готовься к выплате 💳✨',
              'Завтра зарплата! Расчётный период закрывается, скоро шекели на карте ☕💰',
              'Завтра день получки! Загляни в статистику и готовься принимать кэш ✨',
            ];
            return options[seed % options.length];
          }
        case PayoutNotificationType.dayOf:
          if (event.kind == PayoutKind.advance) {
            const options = [
              'Проверь деньги на карте и отметь получение аванса в приложении ☕',
              'Аванс на базе! Карта пополнена? Не забудь зафиксировать аванс в графике ☕✨',
              'Ура, день аванса! Проверь банковский счёт и внеси выплату в приложение 💳',
              'Аванс подъехал! Время проверить баланс и зафиксировать кэш в приложении! ☕💸',
            ];
            return options[seed % options.length];
          } else {
            const options = [
              'Проверь баланс на карте и отметь выплату в приложении 💳✨',
              'Зарплата прилетела! Бариста заслужил свой кэш — проверь счёт и отметь в приложении ☕💸',
              'Финал месяца закрыт! Проверь поступление зарплаты и зафиксируй её в графике 🪙',
              'Деньги на карте! Загляни в баланс и не забудь внести зарплату в приложение! 💳🔥',
            ];
            return options[seed % options.length];
          }
        case PayoutNotificationType.followUp:
          if (event.kind == PayoutKind.advance) {
            const options = [
              'Аванс ещё не отмечен в приложении! Проверь карту и внеси выплату ☕💳',
              'Не забудь зафиксировать получение аванса в Aperture Grafik ✨💸',
              'Напоминание: внеси полученный аванс в график для точной статистики! 📊☕',
            ];
            return options[seed % options.length];
          } else {
            const options = [
              'Зарплата ещё не внесена в приложение! Проверь карту и отметь выплату 💳✨',
              'Не забудь зафиксировать зарплату в Aperture Grafik для верного баланса ☕💰',
              'Напоминание: отметь выплату зарплаты в приложении, чтобы закрыть период! 📊🪙',
            ];
            return options[seed % options.length];
          }
      }
    } else {
      switch (event.type) {
        case PayoutNotificationType.eve:
          if (event.kind == PayoutKind.advance) {
            return 'Advance payout tomorrow! Get ready for the balance boost ☕💸';
          } else {
            return 'Salary payout tomorrow! End of the pay period, get ready 💳✨';
          }
        case PayoutNotificationType.dayOf:
          if (event.kind == PayoutKind.advance) {
            return 'Check your bank card and log the advance in the app ☕';
          } else {
            return 'Check your bank balance and mark the salary in the app 💳✨';
          }
        case PayoutNotificationType.followUp:
          if (event.kind == PayoutKind.advance) {
            return 'Advance not recorded yet! Check your card and log it in the app ☕';
          } else {
            return 'Salary not recorded yet! Check your card and log it in the app 💳';
          }
      }
    }
  }

  Future<void> _cancelShiftReminders() async {
    for (
      var id = _endNotificationId;
      id < _firstRepeatNotificationId + _repeatReminderCount;
      id++
    ) {
      await _plugin.cancel(id);
    }
  }

  Future<void> _cancelPayoutReminders() async {
    for (
      var id = _firstPayoutNotificationId;
      id < _firstPayoutNotificationId + _maxPayoutReminderCount;
      id++
    ) {
      await _plugin.cancel(id);
    }
  }

  DateTime? _nextIncompleteShiftEnd(AppState state, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    for (final day in <DateTime>[
      today,
      today.subtract(const Duration(days: 1)),
    ]) {
      if (_schedule.isWorkDay(state.schedule, day) &&
          !_hasCompletedShift(state, day)) {
        final end = _schedule.endAt(state.schedule, day);
        if (!end.isAfter(now)) return end;
      }
    }

    for (var offset = 0; offset < 370; offset++) {
      final day = today.add(Duration(days: offset));
      if (_schedule.isWorkDay(state.schedule, day) &&
          !_hasCompletedShift(state, day)) {
        return _schedule.endAt(state.schedule, day);
      }
    }
    return null;
  }

  bool _hasCompletedShift(AppState state, DateTime day) => state.shifts.any(
    (shift) =>
        shift.date.year == day.year &&
        shift.date.month == day.month &&
        shift.date.day == day.day,
  );

  static DateTime nextHalfHourAfter(DateTime value) {
    final minute = value.minute < 30 ? 30 : 60;
    return DateTime(value.year, value.month, value.day, value.hour, minute);
  }

  static const _notificationDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'shift_end',
      'Shift end reminders',
      channelDescription: 'Reminders to complete a finished shift',
      importance: Importance.high,
      priority: Priority.high,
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

    await _plugin.show(_downloadNotificationId, title, body, details);
  }

  Future<void> showDownloadCompleted({required bool isRussian}) async {
    final title = isRussian ? 'Обновление загружено' : 'Update downloaded';
    final body = isRussian
        ? 'Нажмите для завершения установки 🚀'
        : 'Tap to complete installation 🚀';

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

    await _plugin.show(_downloadNotificationId, title, body, details);
  }

  Future<void> cancelDownloadNotification() async {
    await _plugin.cancel(_downloadNotificationId);
  }
}
