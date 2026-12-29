import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../application/app_controller.dart';
import '../../../core/formatting/currency_formatter.dart';
import '../../../core/l10n/strings.dart';
import '../../../domain/models.dart';
import '../../../domain/update_backup_service.dart';
import '../../../shared/widgets/craft_selectors.dart';
import '../../../shared/widgets/craft_surface.dart';
import '../../shared/app_ui_helpers.dart';
import 'formula_builder_sheet.dart';

Future<void> showRatingDialog(
  BuildContext context,
  Strings strings,
  AppController controller,
  AppState data,
) async {
  int selectedStars = 5;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (modalContext) {
      return StatefulBuilder(
        builder: (context, setModalState) {
          final isHigh = selectedStars >= 4;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.star_rounded,
                      size: 34,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    strings.rateDialogTitle,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    strings.rateDialogSubtitle,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(5, (starIndex) {
                      final starNumber = starIndex + 1;
                      final isFilled = starNumber <= selectedStars;
                      return IconButton(
                        iconSize: 42,
                        icon: Icon(
                          isFilled
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          color: isFilled
                              ? Colors.amber.shade600
                              : Theme.of(context).colorScheme.outlineVariant,
                        ),
                        onPressed: () {
                          setModalState(() {
                            selectedStars = starNumber;
                          });
                        },
                      );
                    }),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isHigh ? strings.ratingHighNotice : strings.ratingLowNotice,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 18),
                  if (isHigh) ...[
                    FilledButton.icon(
                      onPressed: () async {
                        controller.updateSettings(
                          data.settings.copyWith(hasRatedProject: true),
                        );
                        await openExternalUrl(
                          'https://github.com/kotpers67-spec/aperture-grafik',
                        );
                        if (context.mounted) Navigator.pop(context);
                      },
                      icon: const Icon(Icons.star_rounded),
                      label: Text(strings.starOnGitHub),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await openExternalUrl('https://t.me/SantiLA213');
                      if (context.mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: const Text('Telegram @SantiLA213'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await openExternalUrl('https://t.me/Spirit5449');
                      if (context.mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: const Text('Telegram @Spirit5449'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

Future<void> selectLanguage(
  BuildContext context,
  AppState data,
  AppController controller,
) async {
  final strings = Strings(data.settings.language);
  final result = await showCraftSelectorSheet<AppLanguage>(
    context: context,
    title: strings.languageDialogTitle,
    selectedValue: data.settings.language,
    items: const [
      CraftOptionItem<AppLanguage>(
        value: AppLanguage.russian,
        title: 'Русский',
        subtitle: 'Russian · Основной интерфейс и расчёты',
        badge: 'RU',
        icon: Icons.translate_rounded,
      ),
      CraftOptionItem<AppLanguage>(
        value: AppLanguage.english,
        title: 'English',
        subtitle: 'English · Full UI and payroll reports',
        badge: 'EN',
        icon: Icons.language_rounded,
      ),
    ],
  );
  if (result != null) {
    await controller.updateSettings(data.settings.copyWith(language: result));
  }
}

Future<void> selectTheme(
  BuildContext context,
  AppState data,
  AppController controller,
) async {
  final ru = data.settings.language == AppLanguage.russian;
  final result = await showCraftSelectorSheet<AppThemeMode>(
    context: context,
    title: ru ? 'Цветовая палитра' : 'Color palette',
    searchable: true,
    searchHint: ru ? 'Поиск палитры...' : 'Search palette...',
    selectedValue: data.settings.themeMode,
    items: [
      for (final item in AppThemeMode.values)
        CraftOptionItem<AppThemeMode>(
          value: item,
          title: themeName(item, ru),
          subtitle: item == AppThemeMode.chamber
              ? (ru ? 'Тёмная палитра' : 'Dark palette')
              : (ru ? 'Светлая палитра' : 'Light palette'),
          leading: ThemePreview(mode: item),
        ),
    ],
  );
  if (result != null) {
    await controller.updateSettings(data.settings.copyWith(themeMode: result));
  }
}

Future<void> showSupportDialog(BuildContext context, bool isRussian) async {
  const endpoints = [
    _SupportAddress(
      titleRu: 'Bitcoin (BTC)',
      titleEn: 'Bitcoin (BTC)',
      networkRu: 'Сеть Bitcoin',
      networkEn: 'Bitcoin network',
      value: 'bc1qhft9dxkn0g07zm9ht8zrfqyrh85djhueu4q49k',
    ),
    _SupportAddress(
      titleRu: 'Ethereum (ETH)',
      titleEn: 'Ethereum (ETH)',
      networkRu: 'Сеть Ethereum',
      networkEn: 'Ethereum network',
      value: '0x5311B0318A24F63196A572b447609bc336A4C7b2',
    ),
    _SupportAddress(
      titleRu: 'Solana (SOL)',
      titleEn: 'Solana (SOL)',
      networkRu: 'Сеть Solana',
      networkEn: 'Solana network',
      value: '9i76uPGouNh8KVB8LtippfFY7p6kG2ZSLbtLwPqb6i76',
    ),
    _SupportAddress(
      titleRu: 'USDT (Tether)',
      titleEn: 'USDT (Tether)',
      networkRu: 'Только сеть Solana (SPL)',
      networkEn: 'Solana network (SPL) only',
      value: '9i76uPGouNh8KVB8LtippfFY7p6kG2ZSLbtLwPqb6i76',
    ),
  ];
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(isRussian ? 'Поддержать разработку' : 'Support development'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isRussian
                    ? 'Проверяйте сеть перед отправкой. Нажмите на значок, чтобы скопировать адрес.'
                    : 'Verify the network before sending. Tap the icon to copy an address.',
              ),
              const SizedBox(height: 12),
              ...endpoints.map(
                (endpoint) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(isRussian ? endpoint.titleRu : endpoint.titleEn),
                  subtitle: Text(
                    '${isRussian ? endpoint.networkRu : endpoint.networkEn}\n${endpoint.value}',
                  ),
                  isThreeLine: true,
                  trailing: IconButton(
                    tooltip: isRussian ? 'Скопировать адрес' : 'Copy address',
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: endpoint.value),
                      );
                      if (dialogContext.mounted) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(
                            content: Text(
                              isRussian ? 'Адрес скопирован' : 'Address copied',
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_outlined),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(isRussian ? 'Закрыть' : 'Close'),
        ),
      ],
    ),
  );
}

class _SupportAddress {
  const _SupportAddress({
    required this.titleRu,
    required this.titleEn,
    required this.networkRu,
    required this.networkEn,
    required this.value,
  });

  final String titleRu;
  final String titleEn;
  final String networkRu;
  final String networkEn;
  final String value;
}

Future<void> editScheduleDialog(
  BuildContext context,
  AppState data,
  AppController controller,
) async {
  ScheduleType type = data.schedule.type;
  DateTime anchorDate = data.schedule.anchorDate;
  WorkTime start = data.schedule.start;
  WorkTime end = data.schedule.end;
  final days = {...data.schedule.weekdays};
  int customWorkDays = data.schedule.customWorkDays;
  int customRestDays = data.schedule.customRestDays;
  final strings = Strings(data.settings.language);
  final isRu = strings.isRu;
  final workDaysCtrl = TextEditingController(text: '$customWorkDays');
  final restDaysCtrl = TextEditingController(text: '$customRestDays');
  final result = await showDialog<Schedule>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (dialogCtx, setState) => AlertDialog(
        title: Text(strings.scheduleTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CraftCard(
                onTap: () async {
                  final picked = await showCraftSelectorSheet<ScheduleType>(
                    context: dialogCtx,
                    title: strings.scheduleTitle,
                    selectedValue: type,
                    items: [
                      for (final item in ScheduleType.values)
                        CraftOptionItem<ScheduleType>(
                          value: item,
                          title: scheduleName(item, isRu),
                          subtitle: scheduleDescription(item, isRu),
                          icon: Icons.calendar_view_week_outlined,
                        ),
                    ],
                  );
                  if (!dialogCtx.mounted || picked == null) return;
                  setState(() => type = picked);
                },
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_view_week_outlined,
                      color: Theme.of(dialogCtx).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            scheduleName(type, isRu),
                            style: Theme.of(dialogCtx).textTheme.titleSmall,
                          ),
                          Text(
                            scheduleDescription(type, isRu),
                            style: Theme.of(dialogCtx).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.expand_more_rounded),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              AdaptiveTimeFields(
                start: TimeTile(
                  label: strings.startLabel,
                  value: start.format(),
                  onTap: () async {
                    final value = await showTimePicker(
                      context: dialogCtx,
                      initialTime: TimeOfDay(
                        hour: start.hour,
                        minute: start.minute,
                      ),
                    );
                    if (!dialogCtx.mounted || value == null) return;
                    setState(() => start = WorkTime(value.hour, value.minute));
                  },
                ),
                end: TimeTile(
                  label: strings.endLabel,
                  value: end.format(),
                  onTap: () async {
                    final value = await showTimePicker(
                      context: dialogCtx,
                      initialTime: TimeOfDay(
                        hour: end.hour,
                        minute: end.minute,
                      ),
                    );
                    if (!dialogCtx.mounted || value == null) return;
                    setState(() => end = WorkTime(value.hour, value.minute));
                  },
                ),
              ),
              if (type != ScheduleType.weekdays &&
                  type != ScheduleType.manual) ...[
                const SizedBox(height: 12),
                CraftCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: dialogCtx,
                      initialDate: anchorDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (!dialogCtx.mounted || picked == null) return;
                    setState(
                      () => anchorDate = DateTime(
                        picked.year,
                        picked.month,
                        picked.day,
                      ),
                    );
                  },
                  child: Row(
                    children: [
                      Icon(
                        Icons.event_rounded,
                        size: 20,
                        color: Theme.of(dialogCtx).colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          strings.anchorDateLabel,
                          style: Theme.of(dialogCtx).textTheme.bodyMedium,
                        ),
                      ),
                      Text(
                        DateFormat('dd.MM.yyyy').format(anchorDate),
                        style: Theme.of(dialogCtx).textTheme.titleSmall
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                    ],
                  ),
                ),
              ],
              if (type == ScheduleType.weekdays)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: CraftDayMatrixSelector(
                    selectedWeekdays: days,
                    onChanged: (next) => setState(() {
                      days
                        ..clear()
                        ..addAll(next);
                    }),
                    isRussian: isRu,
                  ),
                ),
              if (type == ScheduleType.customCycle) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: workDaysCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: strings.customWorkDaysLabel,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: restDaysCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: strings.customRestDaysLabel,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () {
              if (type == ScheduleType.weekdays && days.isEmpty) {
                ScaffoldMessenger.of(dialogCtx).showSnackBar(
                  SnackBar(
                    content: Text(
                      isRu
                          ? 'Выберите хотя бы один день недели'
                          : 'Select at least one weekday',
                    ),
                  ),
                );
                return;
              }
              final parsedW = int.tryParse(workDaysCtrl.text.trim());
              final parsedR = int.tryParse(restDaysCtrl.text.trim());
              if (type == ScheduleType.customCycle &&
                  (parsedW == null ||
                      parsedW < 1 ||
                      parsedW > 365 ||
                      parsedR == null ||
                      parsedR < 1 ||
                      parsedR > 365)) {
                ScaffoldMessenger.of(dialogCtx).showSnackBar(
                  SnackBar(
                    content: Text(
                      isRu
                          ? 'Укажите количество дней цикла от 1 до 365'
                          : 'Enter cycle days between 1 and 365',
                    ),
                  ),
                );
                return;
              }
              final w = (parsedW ?? customWorkDays).clamp(1, 365);
              final r = (parsedR ?? customRestDays).clamp(1, 365);
              Navigator.pop(
                dialogCtx,
                data.schedule.copyWith(
                  type: type,
                  anchorDate: anchorDate,
                  start: start,
                  end: end,
                  weekdays: days,
                  customWorkDays: w,
                  customRestDays: r,
                ),
              );
            },
            child: Text(strings.save),
          ),
        ],
      ),
    ),
  );
  workDaysCtrl.dispose();
  restDaysCtrl.dispose();
  if (result != null) {
    final saved = await controller.updateSchedule(result);
    if (!saved && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(strings.saveFailedError)));
    }
  }
}

double? _parseDialogNonNegativeDouble(String raw, {double emptyDefault = 0.0}) {
  final clean = raw.replaceAll(RegExp(r'\s+'), '').replaceAll(',', '.');
  if (clean.isEmpty) return emptyDefault;
  final value = double.tryParse(clean);
  if (value == null || !value.isFinite || value < 0) return null;
  return value;
}

String _formatDialogDouble(double value) {
  if (!value.isFinite) return '0';
  if (value == value.roundToDouble()) return '${value.round()}';
  return value.toStringAsFixed(
    value * 10 == (value * 10).roundToDouble() ? 1 : 2,
  );
}

Future<void> editPaymentDialog(
  BuildContext context,
  AppState data,
  AppController controller,
) async {
  final strings = Strings(data.settings.language);
  final currency = data.settings.currency;
  final rate = TextEditingController(
    text: (data.payment.dailyRateMinor / 100).toStringAsFixed(2),
  );
  final hourlyRate = TextEditingController(
    text: (data.payment.hourlyRateMinor / 100).toStringAsFixed(2),
  );
  final percent = TextEditingController(
    text: _formatDialogDouble(data.payment.revenuePercent),
  );
  final advanceDay = TextEditingController(
    text: data.payment.advanceDay.toString(),
  );
  final salaryDay = TextEditingController(
    text: data.payment.salaryDay.toString(),
  );
  final advancePercent = TextEditingController(
    text: data.payment.advancePercent.toString(),
  );
  final fixedAdvance = TextEditingController(
    text: (data.payment.fixedAdvanceMinor / 100).toStringAsFixed(2),
  );
  final nightBonusCtrl = TextEditingController(
    text: _formatDialogDouble(data.payment.nightBonusPercent),
  );
  final overtimeThresholdCtrl = TextEditingController(
    text: data.payment.overtimeThresholdHours != null
        ? _formatDialogDouble(data.payment.overtimeThresholdHours!)
        : '',
  );
  final overtimeMultiplierCtrl = TextEditingController(
    text: _formatDialogDouble(data.payment.overtimeMultiplier),
  );
  final holidayMultiplierCtrl = TextEditingController(
    text: _formatDialogDouble(data.payment.holidayMultiplier),
  );

  bool trackRevenue = data.payment.trackRevenue;
  bool pricesAreNet = data.payment.pricesAreNet;
  SalaryCalculationMode salaryMode = data.payment.salaryMode;
  AdvanceCalculationMode advanceMode = data.payment.advanceMode;
  PayoutCycle payoutCycle = data.payment.payoutCycle;
  bool shiftWeekendPayout = data.payment.shiftWeekendPayout;
  int weeklyWeekday =
      (data.payment.salaryDay >= 1 && data.payment.salaryDay <= 7)
      ? data.payment.salaryDay
      : DateTime.friday;
  String? customFormula = data.payment.customFormula;
  List<RevenueTier> revenueTiers = data.payment.revenueTiers;

  final weekdayLabels = strings.isRu
      ? const ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс']
      : const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  PaymentSettings buildDraftForFormula() {
    final parsedDaily = _parseDialogNonNegativeDouble(rate.text);
    final parsedHourly = _parseDialogNonNegativeDouble(hourlyRate.text);
    final parsedPct = _parseDialogNonNegativeDouble(percent.text);
    final parsedFixedAdv = _parseDialogNonNegativeDouble(fixedAdvance.text);
    final parsedNight = _parseDialogNonNegativeDouble(nightBonusCtrl.text);
    final parsedOtThresh = overtimeThresholdCtrl.text.trim().isEmpty
        ? null
        : _parseDialogNonNegativeDouble(overtimeThresholdCtrl.text);
    final parsedOtMult = _parseDialogNonNegativeDouble(
      overtimeMultiplierCtrl.text,
      emptyDefault: data.payment.overtimeMultiplier,
    );
    final parsedHolMult = _parseDialogNonNegativeDouble(
      holidayMultiplierCtrl.text,
      emptyDefault: data.payment.holidayMultiplier,
    );
    final parsedAdvDay = int.tryParse(advanceDay.text.trim());
    final parsedSalDay = payoutCycle == PayoutCycle.weekly
        ? weeklyWeekday
        : int.tryParse(salaryDay.text.trim());
    final parsedAdvPct = int.tryParse(advancePercent.text.trim());

    return data.payment.copyWith(
      dailyRateMinor: parsedDaily != null
          ? (parsedDaily * 100).round()
          : data.payment.dailyRateMinor,
      hourlyRateMinor: parsedHourly != null
          ? (parsedHourly * 100).round()
          : data.payment.hourlyRateMinor,
      revenuePercent: parsedPct ?? data.payment.revenuePercent,
      salaryMode: salaryMode,
      trackRevenue: trackRevenue,
      pricesAreNet: pricesAreNet,
      advanceDay: (parsedAdvDay ?? data.payment.advanceDay).clamp(1, 31),
      salaryDay: (parsedSalDay ?? data.payment.salaryDay).clamp(1, 31),
      advancePercent: (parsedAdvPct ?? data.payment.advancePercent).clamp(
        0,
        100,
      ),
      advanceMode: advanceMode,
      fixedAdvanceMinor: parsedFixedAdv != null
          ? (parsedFixedAdv * 100).round()
          : data.payment.fixedAdvanceMinor,
      payoutCycle: payoutCycle,
      shiftWeekendPayout: shiftWeekendPayout,
      nightBonusPercent: (parsedNight ?? data.payment.nightBonusPercent).clamp(
        0.0,
        200.0,
      ),
      overtimeThresholdHours: parsedOtThresh,
      clearOvertimeThresholdHours: overtimeThresholdCtrl.text.trim().isEmpty,
      overtimeMultiplier: (parsedOtMult ?? data.payment.overtimeMultiplier)
          .clamp(1.0, 5.0),
      holidayMultiplier: (parsedHolMult ?? data.payment.holidayMultiplier)
          .clamp(1.0, 5.0),
      customFormula: customFormula,
      clearCustomFormula:
          customFormula == null || customFormula!.trim().isEmpty,
      revenueTiers: revenueTiers,
    );
  }

  final result = await showDialog<PaymentSettings>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (dialogCtx, setDialogState) => AlertDialog(
        title: Text(strings.isRu ? 'Ставка и выплаты' : 'Rate and payouts'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CraftButton(
                secondary: true,
                expand: true,
                icon: Icons.functions_rounded,
                label: strings.formulaBuilderTitle,
                onPressed: () async {
                  final customResult = await showFormulaBuilderSheet(
                    dialogCtx,
                    initialPayment: buildDraftForFormula(),
                    currency: currency,
                    isRussian: strings.isRu,
                    privacyHidden: data.settings.privacyHidden,
                  );
                  if (!dialogCtx.mounted || customResult == null) return;
                  setDialogState(() {
                    salaryMode = customResult.salaryMode;
                    trackRevenue = customResult.trackRevenue;
                    customFormula = customResult.customFormula;
                    revenueTiers = customResult.revenueTiers;
                    rate.text = (customResult.dailyRateMinor / 100)
                        .toStringAsFixed(2);
                    hourlyRate.text = (customResult.hourlyRateMinor / 100)
                        .toStringAsFixed(2);
                    percent.text = _formatDialogDouble(
                      customResult.revenuePercent,
                    );
                  });
                },
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  strings.trackRevenueLabel,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                subtitle: Text(
                  strings.trackRevenueSubtitle,
                  style: const TextStyle(fontSize: 12),
                ),
                value: trackRevenue,
                onChanged: (val) {
                  setDialogState(() => trackRevenue = val);
                },
              ),
              const Divider(height: 20),
              Text(
                strings.salaryModeLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(dialogCtx).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              CraftInlineSelectorGrid<SalaryCalculationMode>(
                items: [
                  for (final m in SalaryCalculationMode.values)
                    CraftOptionItem<SalaryCalculationMode>(
                      value: m,
                      title: strings.salaryModeName(m),
                      icon: m == SalaryCalculationMode.customFormula
                          ? Icons.functions_rounded
                          : Icons.payments_outlined,
                    ),
                ],
                selectedValue: salaryMode,
                onChanged: (m) => setDialogState(() => salaryMode = m),
              ),
              const SizedBox(height: 14),
              if (salaryMode == SalaryCalculationMode.daily ||
                  salaryMode == SalaryCalculationMode.combined) ...[
                TextField(
                  controller: rate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: strings.isRu ? 'Оклад за смену' : 'Shift rate',
                    suffixText: currency.symbol,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (salaryMode == SalaryCalculationMode.hourly ||
                  salaryMode == SalaryCalculationMode.combined) ...[
                TextField(
                  controller: hourlyRate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: strings.hourlyRateLabel,
                    suffixText:
                        '${currency.symbol}/${strings.isRu ? "ч" : "h"}',
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (trackRevenue) ...[
                TextField(
                  controller: percent,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: strings.isRu
                        ? 'Процент от выручки'
                        : 'Revenue percent',
                    suffixText: '%',
                  ),
                ),
                const SizedBox(height: 12),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  strings.pricesAreNetLabel,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                subtitle: Text(
                  pricesAreNet
                      ? (strings.isRu
                            ? 'Включено: налог считается сверху (ставки на руки)'
                            : 'On: rates are net take-home pay')
                      : strings.pricesAreGrossLabel,
                  style: const TextStyle(fontSize: 12),
                ),
                value: pricesAreNet,
                onChanged: (val) => setDialogState(() => pricesAreNet = val),
              ),
              Theme(
                data: Theme.of(
                  dialogCtx,
                ).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 6, bottom: 8),
                  leading: const Icon(Icons.tune_rounded),
                  title: Text(
                    strings.isRu
                        ? 'Переработка, ночь и праздники'
                        : 'Overtime, night & holiday rates',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  children: [
                    TextField(
                      controller: nightBonusCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.nightBonusPercentLabel,
                        suffixText: '%',
                        helperText: '0–200%',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: overtimeThresholdCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.overtimeThresholdLabel,
                        suffixText: strings.isRu ? 'ч' : 'h',
                        helperText: strings.isRu
                            ? 'Пусто — без порога (0.25–24 ч)'
                            : 'Leave blank to disable (0.25–24 h)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: overtimeMultiplierCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.overtimeMultiplierLabel,
                        prefixText: '×',
                        helperText: '1.0–5.0',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: holidayMultiplierCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.holidayMultiplierLabel,
                        prefixText: '×',
                        helperText: '1.0–5.0',
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 20),
              Text(
                strings.payoutCycleLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(dialogCtx).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              CraftCard(
                onTap: () async {
                  final picked = await showCraftSelectorSheet<PayoutCycle>(
                    context: dialogCtx,
                    title: strings.payoutCycleLabel,
                    selectedValue: payoutCycle,
                    items: [
                      for (final c in PayoutCycle.values)
                        CraftOptionItem<PayoutCycle>(
                          value: c,
                          title: strings.payoutCycleName(c),
                          subtitle: strings.payoutCycleDescription(c),
                          icon: Icons.event_repeat_rounded,
                        ),
                    ],
                  );
                  if (!dialogCtx.mounted || picked == null) return;
                  setDialogState(() => payoutCycle = picked);
                },
                child: Row(
                  children: [
                    Icon(
                      Icons.event_repeat_rounded,
                      color: Theme.of(dialogCtx).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(strings.payoutCycleName(payoutCycle))),
                    const Icon(Icons.expand_more_rounded),
                  ],
                ),
              ),
              if (payoutCycle != PayoutCycle.daily)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(strings.shiftWeekendPayoutLabel),
                  subtitle: Text(strings.shiftWeekendPayoutSubtitle),
                  value: shiftWeekendPayout,
                  onChanged: (v) =>
                      setDialogState(() => shiftWeekendPayout = v),
                ),
              if (payoutCycle == PayoutCycle.twiceMonthly) ...[
                const Divider(height: 20),
                Text(
                  strings.advanceModeLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(dialogCtx).colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 8),
                CraftInlineSelectorGrid<AdvanceCalculationMode>(
                  items: [
                    CraftOptionItem(
                      value: AdvanceCalculationMode.percent,
                      title: strings.modePercent,
                    ),
                    CraftOptionItem(
                      value: AdvanceCalculationMode.shiftsWorked,
                      title: strings.modeShiftsWorked,
                    ),
                    CraftOptionItem(
                      value: AdvanceCalculationMode.fixedAmount,
                      title: strings.modeFixedAmount,
                    ),
                    CraftOptionItem(
                      value: AdvanceCalculationMode.hourly,
                      title: strings.modeHourly,
                    ),
                  ],
                  selectedValue: advanceMode,
                  onChanged: (m) => setDialogState(() => advanceMode = m),
                ),
                const SizedBox(height: 14),
                if (advanceMode == AdvanceCalculationMode.percent) ...[
                  TextField(
                    controller: advancePercent,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: InputDecoration(
                      labelText: strings.isRu
                          ? 'Аванс от заработка'
                          : 'Advance share',
                      suffixText: '%',
                      helperText: strings.isRu
                          ? 'Зарплата автоматически: ${(100 - (int.tryParse(advancePercent.text.trim()) ?? data.payment.advancePercent).clamp(0, 100))}%'
                          : 'Salary remainder: ${(100 - (int.tryParse(advancePercent.text.trim()) ?? data.payment.advancePercent).clamp(0, 100))}%',
                    ),
                  ),
                  const SizedBox(height: 12),
                ] else if (advanceMode ==
                    AdvanceCalculationMode.fixedAmount) ...[
                  TextField(
                    controller: fixedAdvance,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.fixedAdvanceLabel,
                      suffixText: currency.symbol,
                      helperText: strings.isRu
                          ? 'Точная сумма выплачиваемого аванса'
                          : 'Exact advance payout amount',
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: advanceDay,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: strings.advanceDayLabel,
                    helperText: strings.isRu
                        ? 'Число месяца (1–31)'
                        : 'Day of month (1–31)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: salaryDay,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: strings.salaryDayLabel,
                    helperText: strings.isRu
                        ? 'Число месяца (1–31)'
                        : 'Day of month (1–31)',
                  ),
                ),
              ] else if (payoutCycle == PayoutCycle.monthly) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: salaryDay,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: strings.salaryDayLabel,
                    helperText: strings.isRu
                        ? 'Число месяца (1–31)'
                        : 'Day of month (1–31)',
                  ),
                ),
              ] else if (payoutCycle == PayoutCycle.weekly) ...[
                const SizedBox(height: 12),
                Text(
                  strings.payoutWeekdayLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(dialogCtx).colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var wd = DateTime.monday; wd <= DateTime.sunday; wd++)
                      ChoiceChip(
                        label: Text(weekdayLabels[wd - 1]),
                        selected: weeklyWeekday == wd,
                        onSelected: (_) =>
                            setDialogState(() => weeklyWeekday = wd),
                      ),
                  ],
                ),
              ] else if (payoutCycle == PayoutCycle.biweekly) ...[
                const SizedBox(height: 8),
                Text(
                  strings.biweeklyAnchorHint,
                  style: Theme.of(dialogCtx).textTheme.bodySmall?.copyWith(
                    color: Theme.of(dialogCtx).colorScheme.onSurfaceVariant,
                  ),
                ),
              ] else ...[
                const SizedBox(height: 8),
                Text(
                  strings.payoutCycleDescription(PayoutCycle.daily),
                  style: Theme.of(dialogCtx).textTheme.bodySmall?.copyWith(
                    color: Theme.of(dialogCtx).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () {
              void showErr(String msg) {
                ScaffoldMessenger.of(
                  dialogCtx,
                ).showSnackBar(SnackBar(content: Text(msg)));
              }

              final parsedDaily = _parseDialogNonNegativeDouble(rate.text);
              final parsedHourly = _parseDialogNonNegativeDouble(
                hourlyRate.text,
              );
              final parsedPercent = _parseDialogNonNegativeDouble(percent.text);
              final parsedFixedAdv = _parseDialogNonNegativeDouble(
                fixedAdvance.text,
              );
              final parsedNightBonus = _parseDialogNonNegativeDouble(
                nightBonusCtrl.text,
              );
              final otRaw = overtimeThresholdCtrl.text.trim();
              final parsedOtThreshold = otRaw.isEmpty
                  ? null
                  : _parseDialogNonNegativeDouble(otRaw);
              final parsedOtMult = _parseDialogNonNegativeDouble(
                overtimeMultiplierCtrl.text,
                emptyDefault: data.payment.overtimeMultiplier,
              );
              final parsedHolMult = _parseDialogNonNegativeDouble(
                holidayMultiplierCtrl.text,
                emptyDefault: data.payment.holidayMultiplier,
              );

              if (parsedDaily == null ||
                  parsedHourly == null ||
                  parsedPercent == null ||
                  parsedPercent > 100 ||
                  parsedFixedAdv == null ||
                  parsedNightBonus == null ||
                  parsedNightBonus > 200 ||
                  (otRaw.isNotEmpty &&
                      (parsedOtThreshold == null ||
                          parsedOtThreshold < 0.25 ||
                          parsedOtThreshold > 24.0)) ||
                  parsedOtMult == null ||
                  parsedOtMult < 1.0 ||
                  parsedOtMult > 5.0 ||
                  parsedHolMult == null ||
                  parsedHolMult < 1.0 ||
                  parsedHolMult > 5.0) {
                showErr(
                  strings.isRu
                      ? 'Проверьте ставки, проценты и коэффициенты (значения вне допустимого диапазона)'
                      : 'Check rates, percents, and multipliers (values out of valid range)',
                );
                return;
              }

              int resolvedAdvDay = data.payment.advanceDay;
              int resolvedSalDay = data.payment.salaryDay;
              int resolvedAdvPct = data.payment.advancePercent;

              if (payoutCycle == PayoutCycle.twiceMonthly) {
                final pAdv = int.tryParse(advanceDay.text.trim());
                final pSal = int.tryParse(salaryDay.text.trim());
                final pAdvPct = int.tryParse(advancePercent.text.trim());
                if (pAdv == null ||
                    pAdv < 1 ||
                    pAdv > 31 ||
                    pSal == null ||
                    pSal < 1 ||
                    pSal > 31 ||
                    (advanceMode == AdvanceCalculationMode.percent &&
                        (pAdvPct == null || pAdvPct < 0 || pAdvPct > 100))) {
                  showErr(
                    strings.isRu
                        ? 'Дни выплат должны быть от 1 до 31, а процент аванса — от 0 до 100'
                        : 'Payout days must be 1–31 and advance share 0–100%',
                  );
                  return;
                }
                resolvedAdvDay = pAdv;
                resolvedSalDay = pSal;
                resolvedAdvPct = pAdvPct ?? data.payment.advancePercent;
              } else if (payoutCycle == PayoutCycle.monthly) {
                final pSal = int.tryParse(salaryDay.text.trim());
                if (pSal == null || pSal < 1 || pSal > 31) {
                  showErr(
                    strings.isRu
                        ? 'День зарплаты должен быть от 1 до 31'
                        : 'Salary day must be between 1 and 31',
                  );
                  return;
                }
                resolvedSalDay = pSal;
              } else if (payoutCycle == PayoutCycle.weekly) {
                resolvedSalDay = weeklyWeekday.clamp(1, 7);
              }

              Navigator.pop(
                dialogCtx,
                data.payment.copyWith(
                  dailyRateMinor: (parsedDaily * 100).round(),
                  hourlyRateMinor: (parsedHourly * 100).round(),
                  salaryMode: salaryMode,
                  revenuePercent: trackRevenue ? parsedPercent : 0,
                  advanceDay: resolvedAdvDay,
                  salaryDay: resolvedSalDay,
                  advancePercent: resolvedAdvPct,
                  trackRevenue: trackRevenue,
                  pricesAreNet: pricesAreNet,
                  advanceMode: advanceMode,
                  fixedAdvanceMinor: (parsedFixedAdv * 100).round(),
                  payoutCycle: payoutCycle,
                  shiftWeekendPayout: payoutCycle == PayoutCycle.daily
                      ? false
                      : shiftWeekendPayout,
                  nightBonusPercent: parsedNightBonus,
                  overtimeThresholdHours: parsedOtThreshold,
                  clearOvertimeThresholdHours: parsedOtThreshold == null,
                  overtimeMultiplier: parsedOtMult,
                  holidayMultiplier: parsedHolMult,
                  customFormula: customFormula,
                  clearCustomFormula:
                      customFormula == null || customFormula!.trim().isEmpty,
                  revenueTiers: revenueTiers,
                ),
              );
            },
            child: Text(strings.save),
          ),
        ],
      ),
    ),
  );
  rate.dispose();
  hourlyRate.dispose();
  percent.dispose();
  advanceDay.dispose();
  salaryDay.dispose();
  advancePercent.dispose();
  fixedAdvance.dispose();
  nightBonusCtrl.dispose();
  overtimeThresholdCtrl.dispose();
  overtimeMultiplierCtrl.dispose();
  holidayMultiplierCtrl.dispose();
  if (result != null) {
    final saved = await controller.updatePayment(result);
    if (!saved && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(strings.saveFailedError)));
    }
  }
}

Future<void> manageColleaguesDialog(
  BuildContext context,
  AppController controller,
) async {
  final text = TextEditingController();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetCtx) => SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 + MediaQuery.viewInsetsOf(sheetCtx).bottom,
        ),
        child: Consumer(
          builder: (ctx, ref, _) {
            final latest = ref.watch(appControllerProvider).requireValue;
            final strings = Strings(latest.settings.language);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        strings.colleaguesTitle,
                        style: Theme.of(ctx).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (latest.colleagues.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      strings.isRu
                          ? 'Коллег пока нет. Добавьте имя ниже.'
                          : 'No colleagues yet. Add a name below.',
                      textAlign: TextAlign.center,
                      style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: latest.colleagues
                          .map(
                            (person) => ListTile(
                              leading: WorkAvatar(person: person),
                              title: Text(person.name),
                              trailing: IconButton(
                                onPressed: () async {
                                  final deleted = await controller
                                      .deleteColleague(person.id);
                                  if (!deleted && ctx.mounted) {
                                    ScaffoldMessenger.of(ctx).showSnackBar(
                                      SnackBar(
                                        content: Text(strings.saveFailedError),
                                      ),
                                    );
                                  }
                                },
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: text,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) async {
                          if (text.text.trim().isEmpty) return;
                          final added = await controller.addColleague(
                            text.text,
                          );
                          if (!ctx.mounted) return;
                          if (!added) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(content: Text(strings.saveFailedError)),
                            );
                            return;
                          }
                          text.clear();
                        },
                        decoration: InputDecoration(
                          hintText: strings.colleagueNameHint,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: () async {
                        if (text.text.trim().isEmpty) return;
                        final added = await controller.addColleague(text.text);
                        if (!ctx.mounted) return;
                        if (!added) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text(strings.saveFailedError)),
                          );
                          return;
                        }
                        text.clear();
                      },
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
  text.dispose();
}

Future<void> exportBackup(
  BuildContext context,
  AppController controller,
  bool ru,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(ru ? 'Экспорт backup' : 'Export backup'),
      content: Text(
        ru
            ? 'Резервная копия создаётся в незашифрованном JSON-файле. Не передавайте его посторонним.'
            : 'The backup is an unencrypted JSON file. Do not share it with people you do not trust.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(ru ? 'Отмена' : 'Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(ru ? 'Продолжить' : 'Continue'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    final directory = await getTemporaryDirectory();
    final file = File(
      '${directory.path}${Platform.pathSeparator}aperture_grafik_backup_${DateTime.now().toIso8601String().replaceAll(':', '-')}.json',
    );
    await file.writeAsString(controller.exportBackup());
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: ru
            ? 'Резервная копия Aperture Grafik. Файл не зашифрован.'
            : 'Aperture Grafik backup. This file is unencrypted.',
      ),
    );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ru
                ? 'Не удалось экспортировать backup.'
                : 'Could not export backup.',
          ),
        ),
      );
    }
  }
}

Future<void> showAutomaticBackupInfo(BuildContext context, bool ru) async {
  final summaries = getApplicationDocumentsDirectory().then(
    (dir) =>
        const UpdateBackupService().inspectBackups(documentsDirectory: dir),
  );
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: const Icon(Icons.backup_outlined),
      title: Text(ru ? 'Автокопии перед обновлением' : 'Pre-update backups'),
      scrollable: true,
      content: FutureBuilder<List<LocalBackupSummary>>(
        future: summaries,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Text(
              ru
                  ? 'Не удалось прочитать список копий.'
                  : 'Could not read backups.',
            );
          }
          final items = snapshot.data ?? const <LocalBackupSummary>[];
          if (items.isEmpty) {
            return Text(
              ru
                  ? 'Автокопий нет. Они создаются только при обновлении через приложение, а не при ручной установке APK.'
                  : 'No backups. They are created by the in-app updater, not by manual APK installation.',
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                ru
                    ? 'Просмотр и экспорт не изменяют текущие данные. JSON не зашифрован. Перед импортом проверьте число смен.'
                    : 'Viewing or exporting does not modify current data. JSON is unencrypted. Check shift counts before importing.',
              ),
              const SizedBox(height: 12),
              for (final item in items)
                Card(
                  child: ListTile(
                    title: Text(
                      item.savedAt.year == 1970
                          ? (ru ? 'Дата неизвестна' : 'Unknown date')
                          : DateFormat(
                              'dd.MM.yyyy HH:mm',
                            ).format(item.savedAt.toLocal()),
                    ),
                    subtitle: Text(
                      item.valid
                          ? (ru
                                ? 'Смен: ${item.shiftCount} · выплат: ${item.payoutCount}'
                                : 'Shifts: ${item.shiftCount} · payouts: ${item.payoutCount}')
                          : (ru
                                ? 'Повреждённая копия (сохранена)'
                                : 'Unreadable backup (preserved)'),
                    ),
                    trailing: IconButton(
                      tooltip: ru ? 'Экспорт копии' : 'Export backup',
                      icon: const Icon(Icons.share_outlined),
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text(ru ? 'Экспорт JSON' : 'Export JSON'),
                            content: Text(
                              ru
                                  ? 'Файл содержит личные данные и не зашифрован. Сохраняйте его только в своём хранилище.'
                                  : 'The file contains private data and is unencrypted. Store it privately.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: Text(ru ? 'Отмена' : 'Cancel'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: Text(ru ? 'Экспорт' : 'Export'),
                              ),
                            ],
                          ),
                        );
                        if (ok != true || !context.mounted) return;
                        try {
                          await SharePlus.instance.share(
                            ShareParams(files: [XFile(item.file.path)]),
                          );
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  ru
                                      ? 'Не удалось экспортировать копию.'
                                      : 'Could not export backup.',
                                ),
                              ),
                            );
                          }
                        }
                      },
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(ru ? 'Закрыть' : 'Close'),
        ),
      ],
    ),
  );
}

Future<void> importBackup(
  BuildContext context,
  AppController controller,
  bool ru,
) async {
  final picked = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['json'],
    withData: true,
  );
  if (!context.mounted) return;
  if (picked == null || picked.files.isEmpty) {
    return;
  }
  final bytes = picked.files.first.bytes;
  if (bytes == null || bytes.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ru
              ? 'Не удалось прочитать выбранный файл (пустые данные).'
              : 'Could not read the selected file (empty bytes).',
        ),
      ),
    );
    return;
  }
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      title: Text(ru ? 'Заменить данные?' : 'Replace data?'),
      content: Text(
        ru
            ? 'Текущие локальные данные будут заменены содержимым backup.'
            : 'Current local data will be replaced by this backup.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx, false),
          child: Text(ru ? 'Отмена' : 'Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogCtx, true),
          child: Text(ru ? 'Импортировать' : 'Import'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    var decodedText = utf8.decode(bytes);
    if (decodedText.startsWith('\uFEFF')) {
      decodedText = decodedText.substring(1);
    }
    await controller.importBackup(decodedText);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ru ? 'Данные восстановлены.' : 'Data restored.'),
        ),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ru
                ? 'Неверный или несовместимый backup.'
                : 'Invalid or incompatible backup.',
          ),
        ),
      );
    }
  }
}

Future<void> selectCurrency(
  BuildContext context,
  AppState data,
  AppController controller,
) async {
  final isRu = data.settings.language == AppLanguage.russian;
  final selected = await showCraftSelectorSheet<Currency>(
    context: context,
    title: isRu ? 'Выберите валюту' : 'Select currency',
    selectedValue: data.settings.currency,
    items: [
      for (final c in Currency.values)
        CraftOptionItem<Currency>(
          value: c,
          title: '${c.symbol} · ${isRu ? c.labelRu : c.labelEn}',
          subtitle: formatMoneyMinor(150000, currency: c, isRussian: isRu),
          badge: c.code,
          icon: Icons.currency_exchange_rounded,
        ),
    ],
  );
  if (selected != null) {
    await controller.setCurrency(selected);
  }
}

Future<void> selectWidgetPrivacyMode(
  BuildContext context,
  AppState data,
  AppController controller,
) async {
  final isRu = data.settings.language == AppLanguage.russian;
  final selected = await showCraftSelectorSheet<WidgetPrivacyMode>(
    context: context,
    title: isRu ? 'Приватность виджета' : 'Widget privacy mode',
    selectedValue: data.settings.widgetPrivacyMode,
    items: [
      CraftOptionItem<WidgetPrivacyMode>(
        value: WidgetPrivacyMode.respectPrivacy,
        title: isRu ? 'Уважать «глаз» и PIN' : 'Respect eye & PIN privacy',
        subtitle: isRu
            ? 'Прячет суммы как •••• при активной защите'
            : 'Hides amounts as •••• when privacy is active',
        icon: Icons.visibility_off_outlined,
      ),
      CraftOptionItem<WidgetPrivacyMode>(
        value: WidgetPrivacyMode.alwaysShow,
        title: isRu ? 'Всегда показывать суммы' : 'Always show amounts',
        subtitle: isRu
            ? 'На виджете всегда видны смена, месяц и выплата'
            : 'Always shows shift, month earnings and payout',
        icon: Icons.visibility_outlined,
      ),
      CraftOptionItem<WidgetPrivacyMode>(
        value: WidgetPrivacyMode.scheduleOnly,
        title: isRu
            ? 'Только расписание (без денег)'
            : 'Schedule only (no money)',
        subtitle: isRu
            ? 'Показывает только дату и время ближайшей смены'
            : 'Shows only next shift date and time',
        icon: Icons.calendar_today_outlined,
      ),
    ],
  );
  if (selected != null) {
    await controller.setWidgetPrivacyMode(selected);
  }
}
