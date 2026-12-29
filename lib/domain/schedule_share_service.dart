import 'dart:convert';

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

    final lines = <String>[
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//Aperture Grafik//Schedule Export//EN',
      'CALSCALE:GREGORIAN',
      'METHOD:PUBLISH',
    ];

    final stamp = _icsDateTimeUtc(DateTime.now().toUtc());
    for (
      var day = targetMonth;
      day.isBefore(nextMonth);
      day = DateTime(day.year, day.month, day.day + 1)
    ) {
      final recordedShifts = _shiftsForDay(state, day, workplaceId: workplaceId);
      final dayStamp = DateFormat('yyyyMMdd').format(day);

      if (recordedShifts.isNotEmpty) {
        for (var i = 0; i < recordedShifts.length; i++) {
          final recorded = recordedShifts[i];
          final wpName =
              scopedWorkplaceName ?? _workplaceName(state, recorded.workplaceId);
          var summary = !recorded.kind.isWorking
              ? _shiftKindLabel(recorded.kind, isRussian)
              : (isRussian ? 'Рабочая смена' : 'Work shift');
          if (wpName != null && wpName.isNotEmpty) {
            summary = '$summary ($wpName)';
          }
          final uid = recorded.id.isNotEmpty
              ? 'ag-shift-${recorded.id}@aperturegrafik.app'
              : 'ag-$dayStamp-${workplaceId ?? 'main'}-$i@aperturegrafik.app';
          if (!recorded.kind.isWorking) {
            final startDay = DateTime(day.year, day.month, day.day);
            final endDay = DateTime(day.year, day.month, day.day + 1);
            _writeIcsEvent(
              lines: lines,
              uid: uid,
              stamp: stamp,
              start: startDay,
              end: endDay,
              allDay: true,
              summary: summary,
              description: recorded.comment,
            );
          } else {
            final start = recorded.actualStart;
            final end = !recorded.actualEnd.isAfter(recorded.actualStart)
                ? DateTime(
                    recorded.actualEnd.year,
                    recorded.actualEnd.month,
                    recorded.actualEnd.day + 1,
                    recorded.actualEnd.hour,
                    recorded.actualEnd.minute,
                  )
                : recorded.actualEnd;
            _writeIcsEvent(
              lines: lines,
              uid: uid,
              stamp: stamp,
              start: start,
              end: end,
              allDay: false,
              summary: summary,
              description: recorded.comment,
            );
          }
        }
      } else if (state.settings.dataVisibilityMode !=
              DataVisibilityMode.onlineOnly &&
          scheduleService.isWorkDay(schedule, day)) {
        final start = scheduleService.startAt(schedule, day);
        final end = scheduleService.endAt(schedule, day);
        var summary = isRussian ? 'Смена по графику' : 'Scheduled shift';
        if (scopedWorkplaceName != null && scopedWorkplaceName.isNotEmpty) {
          summary = '$summary ($scopedWorkplaceName)';
        }
        final uid =
            'ag-$dayStamp-${workplaceId ?? 'main'}-sched@aperturegrafik.app';
        _writeIcsEvent(
          lines: lines,
          uid: uid,
          stamp: stamp,
          start: start,
          end: end,
          allDay: false,
          summary: summary,
          description: '',
        );
      }
    }

    lines.add('END:VCALENDAR');
    return '${lines.map(_foldIcsLine).join('\r\n')}\r\n';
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
      day = DateTime(day.year, day.month, day.day + 1)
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
            final endResolved = !recorded.actualEnd.isAfter(recorded.actualStart)
                ? DateTime(
                    recorded.actualEnd.year,
                    recorded.actualEnd.month,
                    recorded.actualEnd.day + 1,
                    recorded.actualEnd.hour,
                    recorded.actualEnd.minute,
                  )
                : recorded.actualEnd;
            final spansNextDay =
                endResolved.year != recorded.actualStart.year ||
                endResolved.month != recorded.actualStart.month ||
                endResolved.day != recorded.actualStart.day;
            final nextSuffix = spansNextDay
                ? (isRussian ? ' (+1д)' : ' (+1d)')
                : '';
            lines.add(
              '${dayFmt.format(day)} — ${timeFmt.format(recorded.actualStart)}–${timeFmt.format(endResolved)}$nextSuffix$wpSuffix',
            );
          }
        }
      } else if (state.settings.dataVisibilityMode !=
              DataVisibilityMode.onlineOnly &&
          scheduleService.isWorkDay(schedule, day)) {
        final s = scheduleService.startAt(schedule, day);
        final e = scheduleService.endAt(schedule, day);
        final spansNextDay =
            e.year != s.year || e.month != s.month || e.day != s.day;
        final nextSuffix = spansNextDay
            ? (isRussian ? ' (+1д)' : ' (+1d)')
            : '';
        final wpSuffix =
            (scopedWorkplaceName != null && scopedWorkplaceName.isNotEmpty)
            ? ' ($scopedWorkplaceName)'
            : '';
        lines.add(
          '${dayFmt.format(day)} — ${timeFmt.format(s)}–${timeFmt.format(e)}$nextSuffix$wpSuffix',
        );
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
    final list = finance
        .visibleShifts(state, workplaceId: workplaceId)
        .where(
          (s) =>
              s.date.year == day.year &&
              s.date.month == day.month &&
              s.date.day == day.day,
        )
        .toList()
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
    required List<String> lines,
    required String uid,
    required String stamp,
    required DateTime start,
    required DateTime end,
    required bool allDay,
    required String summary,
    required String description,
  }) {
    lines.add('BEGIN:VEVENT');
    lines.add('UID:$uid');
    lines.add('DTSTAMP:$stamp');
    if (allDay) {
      lines.add('DTSTART;VALUE=DATE:${DateFormat('yyyyMMdd').format(start)}');
      lines.add('DTEND;VALUE=DATE:${DateFormat('yyyyMMdd').format(end)}');
    } else {
      lines.add('DTSTART:${_icsLocalDateTime(start)}');
      lines.add('DTEND:${_icsLocalDateTime(end)}');
    }
    lines.add('SUMMARY:${_escapeIcs(summary)}');
    lines.add(
      'DESCRIPTION:${_escapeIcs(description.isEmpty ? 'Aperture Grafik' : description)}',
    );
    lines.add('END:VEVENT');
  }

  String _foldIcsLine(String line) {
    final bytes = utf8.encode(line);
    if (bytes.length <= 75) return line;
    final out = StringBuffer();
    var firstChunk = true;
    var chunkBytes = 0;
    for (final rune in line.runes) {
      final char = String.fromCharCode(rune);
      final len = utf8.encode(char).length;
      final limit = firstChunk ? 75 : 74;
      if (chunkBytes + len > limit && chunkBytes > 0) {
        out.write('\r\n ');
        firstChunk = false;
        chunkBytes = 0;
      }
      out.write(char);
      chunkBytes += len;
    }
    return out.toString();
  }

  String _icsLocalDateTime(DateTime dt) =>
      DateFormat("yyyyMMdd'T'HHmmss").format(dt);

  String _icsDateTimeUtc(DateTime dt) =>
      DateFormat("yyyyMMdd'T'HHmmss'Z'").format(dt);

  String _escapeIcs(String raw) => raw
      .replaceAll('\\', '\\\\')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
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
