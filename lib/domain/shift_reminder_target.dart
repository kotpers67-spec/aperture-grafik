import 'dart:convert';
import 'models.dart';
import 'schedule_service.dart';

/// Identifies the exact scheduled shift even if its end is after midnight.
class ShiftReminderTarget {
  const ShiftReminderTarget({
    required this.date,
    required this.start,
    required this.end,
    required this.workplaceId,
  });

  final DateTime date;
  final DateTime start;
  final DateTime end;
  final String? workplaceId;

  String get payload => jsonEncode({
    'kind': 'shift_reminder_v1',
    'date': date.toIso8601String(),
    'start': start.toIso8601String(),
    'end': end.toIso8601String(),
    'workplace': workplaceId,
  });

  static ShiftReminderTarget? fromPayload(String? value) {
    if (value == null || value.length > 1024) return null;
    try {
      final raw = jsonDecode(value);
      if (raw is! Map<String, dynamic> ||
          raw.length != 5 ||
          raw['kind'] != 'shift_reminder_v1' ||
          !raw.containsKey('workplace')) {
        return null;
      }
      final date = DateTime.parse(raw['date'] as String);
      final start = DateTime.parse(raw['start'] as String);
      final end = DateTime.parse(raw['end'] as String);
      final workplace = raw['workplace'] as String?;
      if (date.isUtc ||
          start.isUtc ||
          end.isUtc ||
          date != DateTime(date.year, date.month, date.day) ||
          start.isBefore(date) ||
          !start.isBefore(DateTime(date.year, date.month, date.day + 1)) ||
          end.isBefore(start) ||
          end.difference(start) > const Duration(days: 1) ||
          (workplace != null && (workplace.isEmpty || workplace.length > 256))) {
        return null;
      }
      return ShiftReminderTarget(
        date: date,
        start: start,
        end: end,
        workplaceId: workplace,
      );
    } catch (_) {
      return null;
    }
  }

  /// Detects any already recorded outcome, including an explicitly missed shift,
  /// sick leave, vacation, and day off. No overwrites of recorded shifts.
  bool hasRecordedOutcome(AppState state) => state.shifts.any(
    (shift) =>
        (workplaceId == shift.workplaceId ||
            (workplaceId == null &&
                !state.settings.featureModules.multiWorkplaceEnabled)) &&
        date.year == shift.date.year &&
        date.month == shift.date.month &&
        date.day == shift.date.day,
  );

  Workplace? workplace(AppState state) => state.workplaces
      .where((w) => w.id == workplaceId && !w.archived)
      .firstOrNull;

  Schedule? schedule(AppState state) {
    if (!state.settings.featureModules.multiWorkplaceEnabled) {
      return workplaceId == null ? state.schedule : null;
    }
    final available = state.workplaces.where((w) => !w.archived);
    if (workplaceId == null) {
      return available.isEmpty && state.settings.activeWorkplaceId == null
          ? state.schedule
          : null;
    }
    return workplace(state)?.schedule;
  }

  /// Old, future, altered, or already processed notification payloads are inert.
  bool canResolve(AppState state, DateTime now) {
    if (!state.settings.onboardingComplete ||
        !state.settings.notificationsEnabled ||
        end.isAfter(now) ||
        now.difference(end) > const Duration(days: 4) ||
        hasRecordedOutcome(state)) {
      return false;
    }
    final value = schedule(state);
    const service = ScheduleService();
    return value != null &&
        service.isWorkDay(value, date) &&
        service.startAt(value, date) == start &&
        service.endAt(value, date) == end;
  }
}
