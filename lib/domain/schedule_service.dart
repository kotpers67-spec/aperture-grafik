import 'models.dart';

class ScheduleService {
  const ScheduleService();

  DateTime day(DateTime value) => DateTime(value.year, value.month, value.day);

  int _calendarDayNumber(DateTime value) =>
      DateTime.utc(value.year, value.month, value.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;

  /// Returns whether [date] is a scheduled workday under [schedule].
  ///
  /// For [ScheduleType.twoTwoThree], uses the standard 14-day Panama 2-2-3
  /// rotation: 2 on, 2 off, 3 on, 2 off, 2 on, 3 off
  /// (working indices 0..1, 4..6, 9..10 modulo 14).
  /// For [ScheduleType.manual], always returns `false` because shifts are
  /// entered manually without a repeating template.
  bool isWorkDay(Schedule schedule, DateTime date) {
    final target = day(date);
    if (schedule.type == ScheduleType.manual) {
      return false;
    }
    if (schedule.type == ScheduleType.weekdays) {
      return schedule.weekdays.contains(target.weekday);
    }
    final anchor = day(schedule.anchorDate);
    final days = _calendarDayNumber(target) - _calendarDayNumber(anchor);
    if (schedule.type == ScheduleType.twoTwoThree) {
      final cycleDay = days % 14;
      return cycleDay < 2 ||
          (cycleDay >= 4 && cycleDay < 7) ||
          (cycleDay >= 9 && cycleDay < 11);
    }
    final (work, rest) = switch (schedule.type) {
      ScheduleType.threeThree => (3, 3),
      ScheduleType.twoTwo => (2, 2),
      ScheduleType.fiveTwo => (5, 2),
      ScheduleType.oneTwo => (1, 2),
      ScheduleType.oneThree => (1, 3),
      ScheduleType.fourTwo => (4, 2),
      ScheduleType.customCycle => (
        schedule.customWorkDays < 1 ? 1 : schedule.customWorkDays,
        schedule.customRestDays < 1 ? 1 : schedule.customRestDays,
      ),
      ScheduleType.weekdays ||
      ScheduleType.twoTwoThree ||
      ScheduleType.manual => throw StateError('Handled above'),
    };
    return days % (work + rest) < work;
  }

  DateTime startAt(Schedule schedule, DateTime date) => DateTime(
    date.year,
    date.month,
    date.day,
    schedule.start.hour,
    schedule.start.minute,
  );

  DateTime endAt(Schedule schedule, DateTime date) {
    final end = DateTime(
      date.year,
      date.month,
      date.day,
      schedule.end.hour,
      schedule.end.minute,
    );
    return schedule.end.minutesSinceMidnight <=
            schedule.start.minutesSinceMidnight
        ? DateTime(
            date.year,
            date.month,
            date.day + 1,
            schedule.end.hour,
            schedule.end.minute,
          )
        : end;
  }

  DateTime? nextWorkDay(Schedule schedule, DateTime from) {
    if (schedule.type == ScheduleType.manual) {
      return null;
    }
    if (schedule.type == ScheduleType.weekdays && schedule.weekdays.isEmpty) {
      return null;
    }
    for (var offset = 0; offset < 370; offset++) {
      final candidate = DateTime(from.year, from.month, from.day + offset);
      if (isWorkDay(schedule, candidate)) return candidate;
    }
    return null;
  }
}
