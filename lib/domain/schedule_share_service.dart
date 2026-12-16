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
    final scopedWorkplaceName = _workplaceName(state, workplaceId);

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
      final recordedShifts = _shiftsForDay(state, day, workplaceId: workplaceId);
      final dayStamp = DateFormat('yyyyMMdd').format(day);

      if (recordedShifts.isNotEmpty) {
        for (var i = 0; i < recordedShifts.length; i++) {
          final recorded = recordedShifts[i];
          final DateTime start;
          final DateTime end;
          var summary = '';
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
          final wpName =
              scopedWorkplaceName ?? _workplaceName(state, recorded.workplaceId);
          if (wpName != null && wpName.isNotEmpty) {
            summary = '$summary ($wpName)';
          }
          final description = recorded.comment;
          final uid =
              'ag-$dayStamp-${workplaceId ?? 'main'}-$i@aperturegrafik.app';
          _writeIcsEvent(
            buf: buf,
            uid: uid,
            stamp: stamp,
            start: start,
            end: end,
            summary: summary,
            description: description,
          );
        }
      } else if (scheduleService.isWorkDay(schedule, day)) {
        final start = scheduleService.startAt(schedule, day);
        final end = scheduleService.endAt(schedule, day);
        var summary = isRussian ? 'Смена по графику' : 'Scheduled shift';
        if (scopedWorkplaceName != null && scopedWorkplaceName.isNotEmpty) {
          summary = '$summary ($scopedWorkplaceName)';
        }
        final uid =
            'ag-$dayStamp-${workplaceId ?? 'main'}-0@aperturegrafik.app';
        _writeIcsEvent(
          buf: buf,
          uid: uid,
          stamp: stamp,
          start: start,
          end: end,
          summary: summary,
          description: '',
        );
      }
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
    final scopedWorkplaceName = _workplaceName(state, workplaceId);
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
      final recordedShifts = _shiftsForDay(state, day, workplaceId: workplaceId);

      if (recordedShifts.isNotEmpty) {
        for (final recorded in recordedShifts) {
          final wpName = workplaceId == null
              ? _workplaceName(state, recorded.workplaceId)
              : scopedWorkplaceName;
          final wpSuffix =
              (wpName != null && wpName.isNotEmpty) ? ' ($wpName)' : '';
          if (!recorded.kind.isWorking) {
            lines.add(
              '${dayFmt.format(day)} — ${_shiftKindLabel(recorded.kind, isRussian)}$wpSuffix',
            );
          } else {
            lines.add(
              '${dayFmt.format(day)} — ${timeFmt.format(recorded.actualStart)}–${timeFmt.format(recorded.actualEnd)}$wpSuffix',
            );
          }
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

  List<Shift> _shiftsForDay(
    AppState state,
    DateTime day, {
    String? workplaceId,
  }) {
    final list = state.shifts.where((s) {
      if (workplaceId != null && s.workplaceId != workplaceId) return false;
      return s.date.year == day.year &&
          s.date.month == day.month &&
          s.date.day == day.day;
    }).toList()
      ..sort((a, b) {
        final byStart = a.actualStart.compareTo(b.actualStart);
        if (byStart != 0) return byStart;
        return a.createdAt.compareTo(b.createdAt);
      });
    return list;
  }

  String? _workplaceName(AppState state, String? workplaceId) {
    if (workplaceId == null) return null;
    for (final w in state.workplaces) {
      if (w.id == workplaceId) return w.name;
    }
    return null;
  }

  void _writeIcsEvent({
    required StringBuffer buf,
    required String uid,
    required String stamp,
    required DateTime start,
    required DateTime end,
    required String summary,
    required String description,
  }) {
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
