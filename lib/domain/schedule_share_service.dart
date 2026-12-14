import 'package:intl/intl.dart';

import 'finance_service.dart';
import 'models.dart';
import 'schedule_service.dart';

class ScheduleShareService {
  const ScheduleShareService({
    this.scheduleService = const ScheduleService(),
    this.finance = const FinanceService(),
  });

  final ScheduleService scheduleService;
  final FinanceService finance;

  String buildIcsCalendar(
    AppState state,
    DateTime month, {
    String? workplaceId,
    bool isRussian = true,
  }) {
    final targetMonth = DateTime(month.year, month.month, 1);
    final nextMonth = DateTime(month.year, month.month + 1, 1);
    final schedule = finance.scheduleForWorkplace(state, workplaceId);
    final workplaceName = workplaceId == null
        ? null
        : state.workplaces
              .where((w) => w.id == workplaceId)
              .firstOrNull
              ?.name;

    final buf = StringBuffer()
      ..writeln('BEGIN:VCALENDAR')
      ..writeln('VERSION:2.0')
      ..writeln('PRODID:-//Aperture Grafik//Schedule Export//EN')
      ..writeln('CALSCALE:GREGORIAN')
      ..writeln('METHOD:PUBLISH');

    final stamp = _icsDateTimeUtc(DateTime.now().toUtc());
    for (
      var day = targetMonth;
      day.isBefore(nextMonth);
      day = day.add(const Duration(days: 1))
    ) {
      final recorded = state.shifts.where((s) {
        if (workplaceId != null && s.workplaceId != workplaceId) return false;
        return s.date.year == day.year &&
            s.date.month == day.month &&
            s.date.day == day.day;
      }).firstOrNull;

      DateTime? start;
      DateTime? end;
      var summary = '';
      var description = '';

      if (recorded != null) {
        if (!recorded.kind.isWorking) {
          start = DateTime(day.year, day.month, day.day, 9, 0);
          end = DateTime(day.year, day.month, day.day, 18, 0);
          summary = _shiftKindLabel(recorded.kind, isRussian);
        } else {
          start = recorded.actualStart;
          end = recorded.actualEnd.isBefore(recorded.actualStart)
              ? recorded.actualEnd.add(const Duration(days: 1))
              : recorded.actualEnd;
          summary = isRussian ? 'Рабочая смена' : 'Work shift';
        }
        description = recorded.comment;
      } else if (scheduleService.isWorkDay(schedule, day)) {
        start = scheduleService.startAt(schedule, day);
        end = scheduleService.endAt(schedule, day);
        summary = isRussian ? 'Смена по графику' : 'Scheduled shift';
      }

      if (start == null || end == null) continue;
      if (workplaceName != null && workplaceName.isNotEmpty) {
        summary = '$summary ($workplaceName)';
      }

      final uid =
          'ag-${DateFormat('yyyyMMdd').format(day)}-${workplaceId ?? 'main'}@aperturegrafik.app';
      buf
        ..writeln('BEGIN:VEVENT')
        ..writeln('UID:$uid')
        ..writeln('DTSTAMP:$stamp')
        ..writeln('DTSTART:${_icsLocalDateTime(start)}')
        ..writeln('DTEND:${_icsLocalDateTime(end)}')
        ..writeln('SUMMARY:${_escapeIcs(summary)}')
        ..writeln(
          'DESCRIPTION:${_escapeIcs(description.isEmpty ? 'Aperture Grafik' : description)}',
        )
        ..writeln('END:VEVENT');
    }

    buf.writeln('END:VCALENDAR');
    return buf.toString();
  }

  String buildReadableScheduleText(
    AppState state,
    DateTime month, {
    String? workplaceId,
    bool isRussian = true,
  }) {
    final targetMonth = DateTime(month.year, month.month, 1);
    final nextMonth = DateTime(month.year, month.month + 1, 1);
    final schedule = finance.scheduleForWorkplace(state, workplaceId);
    final locale = isRussian ? 'ru_RU' : 'en_US';
    final title = DateFormat('LLLL yyyy', locale).format(targetMonth);
    final dayFmt = DateFormat('dd.MM (EE)', locale);
    final timeFmt = DateFormat('HH:mm');

    final lines = <String>[
      isRussian
          ? 'График смен — $title'
          : 'Work schedule — $title',
    ];

    for (
      var day = targetMonth;
      day.isBefore(nextMonth);
      day = day.add(const Duration(days: 1))
    ) {
      final recorded = state.shifts.where((s) {
        if (workplaceId != null && s.workplaceId != workplaceId) return false;
        return s.date.year == day.year &&
            s.date.month == day.month &&
            s.date.day == day.day;
      }).firstOrNull;

      if (recorded != null) {
        if (!recorded.kind.isWorking) {
          lines.add('${dayFmt.format(day)} — ${_shiftKindLabel(recorded.kind, isRussian)}');
        } else {
          lines.add(
            '${dayFmt.format(day)} — ${timeFmt.format(recorded.actualStart)}–${timeFmt.format(recorded.actualEnd)}',
          );
        }
      } else if (scheduleService.isWorkDay(schedule, day)) {
        final s = scheduleService.startAt(schedule, day);
        final e = scheduleService.endAt(schedule, day);
        lines.add('${dayFmt.format(day)} — ${timeFmt.format(s)}–${timeFmt.format(e)}');
      }
    }

    if (lines.length == 1) {
      lines.add(isRussian ? 'Нет смен в этом месяце' : 'No shifts this month');
    }
    return lines.join('\n');
  }

  String _icsLocalDateTime(DateTime dt) =>
      DateFormat("yyyyMMdd'T'HHmmss").format(dt);

  String _icsDateTimeUtc(DateTime dt) =>
      DateFormat("yyyyMMdd'T'HHmmss'Z'").format(dt);

  String _escapeIcs(String raw) => raw
      .replaceAll('\\', '\\\\')
      .replaceAll('\n', '\\n')
      .replaceAll(',', '\\,')
      .replaceAll(';', '\\;');

  String _shiftKindLabel(ShiftKind kind, bool isRussian) {
    switch (kind) {
      case ShiftKind.scheduled:
        return isRussian ? 'По графику' : 'Scheduled';
      case ShiftKind.extra:
        return isRussian ? 'Подработка' : 'Extra';
      case ShiftKind.sickLeave:
        return isRussian ? 'Больничный' : 'Sick leave';
      case ShiftKind.vacation:
        return isRussian ? 'Отпуск' : 'Vacation';
      case ShiftKind.dayOff:
        return isRussian ? 'Отгул' : 'Day off';
      case ShiftKind.swap:
        return isRussian ? 'Обмен' : 'Swap';
      case ShiftKind.missed:
        return isRussian ? 'Пропуск' : 'Missed';
    }
  }
}
