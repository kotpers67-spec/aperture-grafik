import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../domain/finance_service.dart';
import '../../domain/models.dart';
import '../../domain/schedule_service.dart';
import '../formatting/currency_formatter.dart';

class HomeWidgetBridge {
  const HomeWidgetBridge._();

  static const MethodChannel _channel = MethodChannel(
    'app.aperturegrafik.mobile/widget',
  );

  static Future<void> updateFromState(AppState state) async {
    try {
      final isRu = state.settings.language == AppLanguage.russian;
      final modules = state.settings.featureModules;
      if (!modules.homeWidgetEnabled) {
        await _channel.invokeMethod<void>('updateWidget', {
          'enabled': false,
          'title': 'Aperture Grafik',
          'shiftLine': isRu ? 'Виджет отключён в настройках' : 'Widget disabled in settings',
          'moneyLine': '',
          'payoutLine': '',
        });
        return;
      }

      const finance = FinanceService();
      const scheduleService = ScheduleService();
      final now = DateTime.now();
      final activeWorkplaceId = modules.multiWorkplaceEnabled
          ? state.settings.activeWorkplaceId
          : null;
      final schedule = finance.scheduleForWorkplace(state, activeWorkplaceId);
      final status = finance.calculatePayoutStatus(
        state: state,
        now: now,
        workplaceId: activeWorkplaceId,
      );

      final nextWorkDay = scheduleService.nextWorkDay(schedule, now);
      final locale = isRu ? 'ru_RU' : 'en_US';
      final shiftLine = nextWorkDay == null
          ? (isRu ? 'Нет ближайших смен' : 'No upcoming shifts')
          : (isRu
                ? 'Смена: ${DateFormat('dd.MM (EE)', locale).format(nextWorkDay)} ${schedule.start.format()}–${schedule.end.format()}'
                : 'Shift: ${DateFormat('MM/dd (EE)', locale).format(nextWorkDay)} ${schedule.start.format()}–${schedule.end.format()}');

      final monthEarnings = state.shifts
          .where((s) {
            if (activeWorkplaceId != null &&
                s.workplaceId != activeWorkplaceId) {
              return false;
            }
            return s.date.year == now.year && s.date.month == now.month;
          })
          .fold<int>(0, (sum, s) => sum + s.earningsMinor);

      final mode = state.settings.widgetPrivacyMode;
      final hideMoney =
          mode == WidgetPrivacyMode.scheduleOnly ||
          (mode == WidgetPrivacyMode.respectPrivacy &&
              (state.settings.privacyHidden || state.settings.appLockEnabled));

      final currency = state.settings.currency;
      final monthFormatted = formatMoneyMinor(
        monthEarnings,
        currency: currency,
        isRussian: isRu,
      );
      final payoutFormatted = formatMoneyMinor(
        status.estimatedNextPayoutMinor,
        currency: currency,
        isRussian: isRu,
      );

      final String moneyLine;
      final String payoutLine;
      if (mode == WidgetPrivacyMode.scheduleOnly) {
        moneyLine = isRu ? 'Только расписание' : 'Schedule only';
        payoutLine = '';
      } else if (hideMoney) {
        moneyLine = isRu ? 'Месяц: •••• ${currency.symbol}' : 'Month: •••• ${currency.symbol}';
        payoutLine = status.nextKind == PayoutKind.advance
            ? (isRu ? 'Аванс: ••••' : 'Advance: ••••')
            : (isRu ? 'Зарплата: ••••' : 'Salary: ••••');
      } else {
        moneyLine = isRu ? 'Месяц: $monthFormatted' : 'Month: $monthFormatted';
        final kindLabel = status.nextKind == PayoutKind.advance
            ? (isRu ? 'Аванс' : 'Advance')
            : (isRu ? 'Зарплата' : 'Salary');
        payoutLine = '$kindLabel: $payoutFormatted (${DateFormat('dd.MM').format(status.nextDate)})';
      }

      await _channel.invokeMethod<void>('updateWidget', {
        'enabled': true,
        'title': 'Aperture Grafik',
        'shiftLine': shiftLine,
        'moneyLine': moneyLine,
        'payoutLine': payoutLine,
      });
    } catch (_) {
      // Safe no-op on tests / unsupported platforms
    }
  }
}
