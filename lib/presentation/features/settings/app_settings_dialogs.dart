import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../application/app_controller.dart';
import '../../../core/formatting/currency_formatter.dart';
import '../../../core/l10n/strings.dart';
import '../../../domain/models.dart';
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
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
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
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(strings.scheduleTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CraftCard(
                onTap: () async {
                  final picked = await showCraftSelectorSheet<ScheduleType>(
                    context: context,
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
                  if (picked != null) {
                    setState(() => type = picked);
                  }
                },
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_view_week_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            scheduleName(type, isRu),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            scheduleDescription(type, isRu),
                            style: Theme.of(context).textTheme.bodySmall,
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
                      context: context,
                      initialTime: TimeOfDay(
                        hour: start.hour,
                        minute: start.minute,
                      ),
                    );
                    if (value != null) {
                      setState(() => start = WorkTime(value.hour, value.minute));
                    }
                  },
                ),
                end: TimeTile(
                  label: strings.endLabel,
                  value: end.format(),
                  onTap: () async {
                    final value = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: end.hour,
                        minute: end.minute,
                      ),
                    );
                    if (value != null) {
                      setState(() => end = WorkTime(value.hour, value.minute));
                    }
                  },
                ),
              ),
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
            onPressed: () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () {
              final w = (int.tryParse(workDaysCtrl.text.trim()) ?? customWorkDays).clamp(1, 365);
              final r = (int.tryParse(restDaysCtrl.text.trim()) ?? customRestDays).clamp(1, 365);
              Navigator.pop(
                context,
                data.schedule.copyWith(
                  type: type,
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
    await controller.updateSchedule(result);
  }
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
    text: data.payment.revenuePercent.toString(),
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
  bool trackRevenue = data.payment.trackRevenue;
  SalaryCalculationMode salaryMode = data.payment.salaryMode;
  AdvanceCalculationMode advanceMode = data.payment.advanceMode;
  PayoutCycle payoutCycle = data.payment.payoutCycle;
  bool shiftWeekendPayout = data.payment.shiftWeekendPayout;

  final result = await showDialog<PaymentSettings>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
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
                    context,
                    initialPayment: data.payment.copyWith(
                      salaryMode: salaryMode,
                      trackRevenue: trackRevenue,
                    ),
                    currency: currency,
                    isRussian: strings.isRu,
                    privacyHidden: data.settings.privacyHidden,
                  );
                  if (customResult != null && context.mounted) {
                    Navigator.pop(context, customResult);
                  }
                },
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  strings.trackRevenueLabel,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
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
                  color: Theme.of(context).colorScheme.primary,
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
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: strings.hourlyRateLabel,
                    suffixText: '${currency.symbol}/${strings.isRu ? "ч" : "h"}',
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (trackRevenue) ...[
                TextField(
                  controller: percent,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: strings.isRu ? 'Процент от выручки' : 'Revenue percent',
                    suffixText: '%',
                  ),
                ),
                const SizedBox(height: 12),
              ],
              const Divider(height: 20),
              Text(
                strings.payoutCycleLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              CraftCard(
                onTap: () async {
                  final picked = await showCraftSelectorSheet<PayoutCycle>(
                    context: context,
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
                  if (picked != null) {
                    setDialogState(() => payoutCycle = picked);
                  }
                },
                child: Row(
                  children: [
                    Icon(
                      Icons.event_repeat_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(strings.payoutCycleName(payoutCycle))),
                    const Icon(Icons.expand_more_rounded),
                  ],
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(strings.shiftWeekendPayoutLabel),
                subtitle: Text(strings.shiftWeekendPayoutSubtitle),
                value: shiftWeekendPayout,
                onChanged: (v) => setDialogState(() => shiftWeekendPayout = v),
              ),
              const Divider(height: 20),
              Text(
                strings.advanceModeLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              CraftInlineSelectorGrid<AdvanceCalculationMode>(
                items: [
                  CraftOptionItem(value: AdvanceCalculationMode.percent, title: strings.modePercent),
                  CraftOptionItem(value: AdvanceCalculationMode.shiftsWorked, title: strings.modeShiftsWorked),
                  CraftOptionItem(value: AdvanceCalculationMode.fixedAmount, title: strings.modeFixedAmount),
                  CraftOptionItem(value: AdvanceCalculationMode.hourly, title: strings.modeHourly),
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
                    labelText: strings.isRu ? 'Аванс от заработка' : 'Advance share',
                    suffixText: '%',
                    helperText: strings.isRu
                        ? 'Зарплата автоматически: ${(100 - (int.tryParse(advancePercent.text.trim()) ?? data.payment.advancePercent).clamp(0, 100))}%'
                        : 'Salary remainder: ${(100 - (int.tryParse(advancePercent.text.trim()) ?? data.payment.advancePercent).clamp(0, 100))}%',
                  ),
                ),
                const SizedBox(height: 12),
              ] else if (advanceMode == AdvanceCalculationMode.fixedAmount) ...[
                TextField(
                  controller: fixedAdvance,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
                  helperText: strings.isRu ? 'Число месяца (1–31)' : 'Day of month (1–31)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: salaryDay,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: strings.salaryDayLabel,
                  helperText: strings.isRu ? 'Число месяца (1–31)' : 'Day of month (1–31)',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () {
              final parsedAdv = int.tryParse(advanceDay.text.trim()) ?? data.payment.advanceDay;
              final parsedSal = int.tryParse(salaryDay.text.trim()) ?? data.payment.salaryDay;
              Navigator.pop(
                context,
                data.payment.copyWith(
                  dailyRateMinor: ((num.tryParse(rate.text.replaceAll(',', '.')) ?? 0) * 100).round(),
                  hourlyRateMinor: ((num.tryParse(hourlyRate.text.replaceAll(',', '.')) ?? 0) * 100).round(),
                  salaryMode: salaryMode,
                  revenuePercent: trackRevenue
                      ? (num.tryParse(percent.text.replaceAll(',', '.'))?.toDouble() ?? 0)
                      : 0,
                  advanceDay: parsedAdv.clamp(1, 31),
                  salaryDay: parsedSal.clamp(1, 31),
                  advancePercent: (int.tryParse(advancePercent.text.trim()) ?? data.payment.advancePercent).clamp(0, 100),
                  trackRevenue: trackRevenue,
                  advanceMode: advanceMode,
                  fixedAdvanceMinor: ((num.tryParse(fixedAdvance.text.replaceAll(',', '.')) ?? 0) * 100).round(),
                  payoutCycle: payoutCycle,
                  shiftWeekendPayout: shiftWeekendPayout,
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
  if (result != null) {
    await controller.updatePayment(result);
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
    builder: (context) => Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Consumer(
        builder: (context, ref, _) {
          final latest = ref.watch(appControllerProvider).requireValue;
          final strings = Strings(latest.settings.language);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                strings.colleaguesTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: latest.colleagues
                      .map(
                        (person) => ListTile(
                          leading: WorkAvatar(person: person),
                          title: Text(person.name),
                          trailing: IconButton(
                            onPressed: () =>
                                controller.deleteColleague(person.id),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: text,
                      decoration: InputDecoration(
                        hintText: strings.colleagueNameHint,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: () async {
                      await controller.addColleague(text.text);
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
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: const Icon(Icons.backup_outlined),
      title: Text(ru ? 'Автокопия перед обновлением' : 'Automatic backup'),
      content: Text(
        ru
            ? 'Перед запуском установки приложение автоматически сохраняет полный JSON-файл во внутреннюю папку данных. Если создать копию не удастся, установка обновления не начнётся. Хранятся 8 последних копий.'
            : 'Before opening the installer, the app saves a full JSON file in its local app data. If saving fails, installation will not start. The 8 latest copies are kept.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(ru ? 'Понятно' : 'Got it'),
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
  if (picked == null ||
      picked.files.isEmpty ||
      picked.files.first.bytes == null) {
    return;
  }
  final bytes = picked.files.first.bytes!;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(ru ? 'Заменить данные?' : 'Replace data?'),
      content: Text(
        ru
            ? 'Текущие локальные данные будут заменены содержимым backup.'
            : 'Current local data will be replaced by this backup.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(ru ? 'Отмена' : 'Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(ru ? 'Импортировать' : 'Import'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  try {
    await controller.importBackup(utf8.decode(bytes));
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
          subtitle: formatMoneyMinor(
            150000,
            currency: c,
            isRussian: isRu,
          ),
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
        title: isRu ? 'Только расписание (без денег)' : 'Schedule only (no money)',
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
