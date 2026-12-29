import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../domain/finance_service.dart';
import '../../domain/models.dart';
import '../../domain/schedule_service.dart';
import '../formatting/currency_formatter.dart';
import '../theme/app_theme.dart';

class HomeWidgetBridge {
  const HomeWidgetBridge._();

  static const MethodChannel _channel = MethodChannel(
    'app.aperturegrafik.mobile/widget',
  );

  static Future<void> updateFromState(AppState state) async {
    try {
      final modules = state.settings.featureModules;
      final isRu = state.settings.language == AppLanguage.russian;
      final designStyle = _resolveWidgetDesignStyle(state.settings);
      final themeData = AppTheme.forMode(
        state.settings.themeMode,
        designStyle: designStyle,
      );
      final appIsDark =
          state.settings.themeMode == AppThemeMode.chamber ||
          ThemeData.estimateBrightnessForColor(themeData.colorScheme.surface) ==
              Brightness.dark;
      final isDark = state.settings.widgetDarkModeFollowApp ? appIsDark : true;
      final accentColor = themeData.colorScheme.primary.toARGB32();
      final languageCode = state.settings.onboardingComplete
          ? (isRu ? 'ru' : 'en')
          : null;

      final now = DateTime.now();
      final monthIso = _isoMonth(now);

      if (!modules.homeWidgetEnabled) {
        final payload = <String, Object?>{
          'enabled': false,
          'style': designStyle.name,
          'isDark': isDark,
          'accentColor': accentColor,
          'title': 'Aperture Grafik',
          'monthIso': monthIso,
          'hasGoal': false,
          'shiftLine': isRu
              ? 'Виджет отключён в настройках'
              : 'Widget disabled in settings',
          'moneyLine': '',
          'payoutLine': '',
        };
        if (languageCode != null) {
          payload['language'] = languageCode;
        }
        await _channel.invokeMethod<void>('updateWidgets', payload);
        return;
      }

      const finance = FinanceService();
      const scheduleService = ScheduleService();
      final today = DateTime(now.year, now.month, now.day);
      final activeWorkplaceId = modules.multiWorkplaceEnabled
          ? state.settings.activeWorkplaceId
          : null;
      final workplaceName = activeWorkplaceId == null
          ? ''
          : (state.workplaces
                    .where((w) => w.id == activeWorkplaceId)
                    .firstOrNull
                    ?.name ??
                '');
      final schedule = finance.scheduleForWorkplace(state, activeWorkplaceId);
      final status = finance.calculatePayoutStatus(
        state: state,
        now: now,
        workplaceId: activeWorkplaceId,
      );

      // Respect DataVisibilityMode (combined / offlineOnly / onlineOnly) and workplace filter.
      final scopedVisibleShifts = finance.visibleShifts(
        state,
        workplaceId: activeWorkplaceId,
      );

      List<Shift> shiftsForDay(DateTime day) => scopedVisibleShifts.where((s) {
        return s.date.year == day.year &&
            s.date.month == day.month &&
            s.date.day == day.day;
      }).toList();

      final locale = isRu ? 'ru_RU' : 'en_US';

      // Build a 21-day rolling window (today..today+20) so the native 7-day strip stays fresh offline.
      final calendarDays = <Map<String, Object>>[];
      for (var offset = 0; offset < 21; offset++) {
        final day = DateTime(today.year, today.month, today.day + offset);
        final dayShifts = shiftsForDay(day);
        final (kindStr, isWork) = _calendarKindForDay(
          day: day,
          dayShifts: dayShifts,
          schedule: schedule,
          scheduleService: scheduleService,
          visibilityMode: state.settings.dataVisibilityMode,
        );
        calendarDays.add({
          'dateIso': _isoDate(day),
          'weekday': _shortWeekday(day, locale),
          'dayNumber': '${day.day}',
          'kind': kindStr,
          'isWork': isWork,
          'isToday': offset == 0,
        });
      }

      // Resolve next working shift taking real visible shifts, absences & DataVisibilityMode into account.
      final nextShiftInfo = _resolveNextShift(
        today: today,
        now: now,
        shiftsForDay: shiftsForDay,
        schedule: schedule,
        scheduleService: scheduleService,
        visibilityMode: state.settings.dataVisibilityMode,
      );
      final String shiftStatus;
      final String shiftDateIso;
      final String shiftTime;
      final String shiftLine;
      if (nextShiftInfo == null) {
        shiftStatus = isRu ? 'Нет смен' : 'No shifts';
        shiftDateIso = '';
        shiftTime = '';
        shiftLine = isRu ? 'Нет ближайших смен' : 'No upcoming shifts';
      } else {
        final (nextDay, startTime, endTime) = nextShiftInfo;
        final diffDays = nextDay.difference(today).inDays;
        shiftDateIso = _isoDate(nextDay);
        shiftTime = '$startTime–$endTime';
        if (diffDays == 0) {
          shiftStatus = isRu ? 'Сегодня' : 'Today';
        } else if (diffDays == 1) {
          shiftStatus = isRu ? 'Завтра' : 'Tomorrow';
        } else {
          shiftStatus = DateFormat(
            isRu ? 'dd.MM' : 'MM/dd',
            locale,
          ).format(nextDay);
        }
        shiftLine = isRu
            ? 'Смена: ${DateFormat('dd.MM (EE)', locale).format(nextDay)} $shiftTime'
            : 'Shift: ${DateFormat('MM/dd (EE)', locale).format(nextDay)} $shiftTime';
      }

      // Honest month earnings & hours: visible working shifts in current month up to today.
      final monthShifts = scopedVisibleShifts.where((s) {
        if (!s.kind.isWorking) return false;
        final d = DateTime(s.date.year, s.date.month, s.date.day);
        return d.year == now.year && d.month == now.month && !d.isAfter(today);
      }).toList();
      final monthEarningsMinor = monthShifts.fold<int>(
        0,
        (sum, s) => sum + s.earningsMinor,
      );
      final monthWorkedHours = monthShifts.fold<double>(
        0.0,
        (sum, s) => sum + s.durationHours,
      );
      final workedHoursStr = isRu
          ? '${monthWorkedHours.toStringAsFixed(1)} ч'
          : '${monthWorkedHours.toStringAsFixed(1)}h';
      final shiftsCountStr = isRu
          ? '${monthShifts.length} см.'
          : '${monthShifts.length} sh.';

      final mode = state.settings.widgetPrivacyMode;
      final privacyModeStr = switch (mode) {
        WidgetPrivacyMode.alwaysShow => 'full',
        WidgetPrivacyMode.respectPrivacy => 'respectPrivacy',
        WidgetPrivacyMode.scheduleOnly => 'scheduleOnly',
      };
      final hideMoney =
          mode == WidgetPrivacyMode.scheduleOnly ||
          (mode == WidgetPrivacyMode.respectPrivacy &&
              (state.settings.privacyHidden || state.settings.appLockEnabled));

      final currency = state.settings.currency;
      final nextPayoutLabel = status.nextKind == PayoutKind.advance
          ? (isRu ? 'Аванс' : 'Advance')
          : (isRu ? 'Зарплата' : 'Salary');
      final nextPayoutDateStr = DateFormat(
        isRu ? 'dd.MM' : 'MM/dd',
      ).format(status.nextDate);

      final String monthEarningsStr;
      final String nextPayoutAmountStr;
      final String moneyLine;
      final String payoutLine;
      if (mode == WidgetPrivacyMode.scheduleOnly) {
        monthEarningsStr = '—';
        nextPayoutAmountStr = '—';
        moneyLine = isRu ? 'Только расписание' : 'Schedule only';
        payoutLine = '';
      } else if (hideMoney) {
        monthEarningsStr = '•••• ${currency.symbol}';
        nextPayoutAmountStr = '•••• ${currency.symbol}';
        moneyLine = isRu
            ? 'Месяц: •••• ${currency.symbol}'
            : 'Month: •••• ${currency.symbol}';
        payoutLine = '$nextPayoutLabel: ••••';
      } else {
        final monthFormatted = formatMoneyMinor(
          monthEarningsMinor,
          currency: currency,
          isRussian: isRu,
        );
        final payoutFormatted = formatMoneyMinor(
          status.estimatedNextPayoutMinor,
          currency: currency,
          isRussian: isRu,
        );
        monthEarningsStr = monthFormatted;
        nextPayoutAmountStr = payoutFormatted;
        moneyLine = isRu ? 'Месяц: $monthFormatted' : 'Month: $monthFormatted';
        payoutLine = '$nextPayoutLabel: $payoutFormatted ($nextPayoutDateStr)';
      }

      // Active goal snapshot scoped cleanly to activeWorkplaceId and privacy policy.
      var hasGoal = false;
      var goalProgressValue = 0.0;
      var goalText = '';
      var goalRemaining = '';
      var paceText = '';
      if (modules.goalsEnabled && state.goals.isNotEmpty) {
        final activeGoal = activeWorkplaceId == null
            ? state.goals.first
            : (state.goals
                      .where((g) => g.workplaceId == activeWorkplaceId)
                      .firstOrNull ??
                  state.goals.where((g) => g.workplaceId == null).firstOrNull);
        if (activeGoal != null) {
          hasGoal = true;
          if (mode == WidgetPrivacyMode.scheduleOnly) {
            goalProgressValue = 0.0;
            goalText = '';
            goalRemaining = '';
            paceText = '';
          } else if (hideMoney) {
            // Hide both goal progress bar and target title when privacy lock/mask is active.
            goalProgressValue = 0.0;
            goalText = '';
            goalRemaining = '•••• ${currency.symbol}';
            paceText = '••••';
          } else {
            final progress = finance.calculateGoalProgress(activeGoal, state, now);
            goalProgressValue = progress.percent.clamp(0.0, 1.0);
            goalText = activeGoal.title;
            if (progress.isCompleted) {
              goalRemaining = isRu ? 'Достигнута' : 'Reached';
              paceText = '100%';
            } else {
              goalRemaining = formatMoneyMinor(
                progress.remainingMinor,
                currency: currency,
                isRussian: isRu,
              );
              final perShift = formatMoneyMinor(
                progress.neededPerShiftMinor,
                currency: currency,
                isRussian: isRu,
              );
              paceText = isRu ? '$perShift/см.' : '$perShift/shift';
            }
          }
        }
      }

      final payload = <String, Object?>{
        'enabled': true,
        'privacyMode': privacyModeStr,
        'hideMoney': hideMoney,
        'style': designStyle.name,
        'isDark': isDark,
        'accentColor': accentColor,
        'title': 'Aperture Grafik',
        'monthIso': monthIso,
        'shiftStatus': shiftStatus,
        'shiftDateIso': shiftDateIso,
        'shiftTime': shiftTime,
        'workplaceName': workplaceName,
        'shiftLine': shiftLine,
        'monthEarnings': monthEarningsStr,
        'nextPayoutLabel': nextPayoutLabel,
        'nextPayoutAmount': nextPayoutAmountStr,
        'nextPayoutDate': nextPayoutDateStr,
        'moneyLine': moneyLine,
        'payoutLine': payoutLine,
        'workedHours': workedHoursStr,
        'shiftsCount': shiftsCountStr,
        'hasGoal': hasGoal,
        'goalProgress': goalProgressValue,
        'goalText': goalText,
        'goalRemaining': goalRemaining,
        'paceText': paceText,
        'calendarDays': calendarDays,
      };
      if (languageCode != null) {
        payload['language'] = languageCode;
      }

      await _channel.invokeMethod<void>('updateWidgets', payload);
    } catch (_) {
      // Safe no-op on tests / unsupported platforms
    }
  }

  static AppDesignStyle _resolveWidgetDesignStyle(AppSettings settings) {
    return switch (settings.widgetStyleSync) {
      WidgetStyleSync.followApp => settings.designStyle,
      WidgetStyleSync.swiss => AppDesignStyle.swiss,
      WidgetStyleSync.liquidGlass => AppDesignStyle.liquidGlass,
      WidgetStyleSync.skeuomorphism => AppDesignStyle.skeuomorphism,
      WidgetStyleSync.neumorphism => AppDesignStyle.neumorphism,
      WidgetStyleSync.neobrutalism => AppDesignStyle.neobrutalism,
      WidgetStyleSync.claymorphism => AppDesignStyle.claymorphism,
    };
  }

  static (String, bool) _calendarKindForDay({
    required DateTime day,
    required List<Shift> dayShifts,
    required Schedule schedule,
    required ScheduleService scheduleService,
    required DataVisibilityMode visibilityMode,
  }) {
    if (dayShifts.isNotEmpty) {
      final primary =
          dayShifts.where((s) => s.kind.isWorking).firstOrNull ??
          dayShifts.first;
      return switch (primary.kind) {
        ShiftKind.scheduled => ('work', true),
        ShiftKind.extra => ('extra', true),
        ShiftKind.vacation => ('vacation', false),
        ShiftKind.sickLeave => ('sick', false),
        ShiftKind.dayOff || ShiftKind.swap || ShiftKind.missed => ('off', false),
      };
    }
    if (visibilityMode != DataVisibilityMode.onlineOnly &&
        scheduleService.isWorkDay(schedule, day)) {
      return ('work', true);
    }
    return ('rest', false);
  }

  static (DateTime, String, String)? _resolveNextShift({
    required DateTime today,
    required DateTime now,
    required List<Shift> Function(DateTime day) shiftsForDay,
    required Schedule schedule,
    required ScheduleService scheduleService,
    required DataVisibilityMode visibilityMode,
  }) {
    for (var offset = 0; offset < 370; offset++) {
      final candidate = today.add(Duration(days: offset));
      final dayShifts = shiftsForDay(candidate);
      if (dayShifts.isNotEmpty) {
        final workingShifts = dayShifts.where((s) => s.kind.isWorking).toList();
        if (workingShifts.isEmpty) {
          // Recorded absence (vacation / sickLeave / dayOff / missed) overrides template.
          continue;
        }
        workingShifts.sort((a, b) => a.actualStart.compareTo(b.actualStart));
        final chosen = offset == 0
            ? (workingShifts
                      .where((s) => !s.actualEnd.isBefore(now))
                      .firstOrNull ??
                  workingShifts.first)
            : workingShifts.first;
        return (
          candidate,
          _hhMm(chosen.actualStart),
          _hhMm(chosen.actualEnd),
        );
      }

      if (visibilityMode != DataVisibilityMode.onlineOnly &&
          scheduleService.isWorkDay(schedule, candidate)) {
        return (
          candidate,
          schedule.start.format(),
          schedule.end.format(),
        );
      }
    }
    return null;
  }

  static String _shortWeekday(DateTime day, String locale) {
    final raw = DateFormat('EE', locale).format(day).replaceAll('.', '').trim();
    if (raw.isEmpty) return '';
    final two = raw.length <= 2 ? raw : raw.substring(0, 2);
    return two[0].toUpperCase() + two.substring(1).toLowerCase();
  }

  static String _isoDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  static String _isoMonth(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    return '$y-$m';
  }

  static String _hhMm(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}
