import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../application/app_controller.dart';
import '../../../core/l10n/strings.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/models.dart';
import '../../../domain/schedule_service.dart';
import '../../../domain/shift_reminder_target.dart';
import '../../../shared/widgets/craft_selectors.dart';
import '../../shared/app_ui_helpers.dart';

Future<void> showShiftEditor(
  BuildContext context, {
  required AppState data,
  required DateTime date,
  required ShiftKind kind,
  Shift? existing,
  DateTime? initialStart,
  DateTime? initialEnd,
  int? initialBreakMinutes,
  VoidCallback? onSaved,
  ShiftReminderTarget? reminderTarget,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _ShiftEditor(
      data: data,
      date: date,
      kind: kind,
      existing: existing,
      initialStart: initialStart,
      initialEnd: initialEnd,
      initialBreakMinutes: initialBreakMinutes,
      onSaved: onSaved,
      reminderTarget: reminderTarget,
    ),
  );
}

class _ShiftEditor extends ConsumerStatefulWidget {
  const _ShiftEditor({
    required this.data,
    required this.date,
    required this.kind,
    this.existing,
    this.initialStart,
    this.initialEnd,
    this.initialBreakMinutes,
    this.onSaved,
    this.reminderTarget,
  });
  final AppState data;
  final DateTime date;
  final ShiftKind kind;
  final Shift? existing;
  final DateTime? initialStart;
  final DateTime? initialEnd;
  final int? initialBreakMinutes;
  final VoidCallback? onSaved;
  final ShiftReminderTarget? reminderTarget;

  @override
  ConsumerState<_ShiftEditor> createState() => _ShiftEditorState();
}

class _ShiftEditorState extends ConsumerState<_ShiftEditor> {
  late final TextEditingController revenue = TextEditingController(
    text: widget.existing == null
        ? ''
        : (widget.existing!.revenueMinor / 100).toStringAsFixed(2),
  );
  late final TextEditingController comment = TextEditingController(
    text: widget.existing?.comment ?? '',
  );
  late final TextEditingController customPercent = TextEditingController(
    text: widget.existing?.customRevenuePercent != null
        ? widget.existing!.customRevenuePercent.toString()
        : '',
  );
  late final TextEditingController customDailyRate = TextEditingController(
    text: widget.existing?.customDailyRateMinor != null
        ? (widget.existing!.customDailyRateMinor! / 100).toStringAsFixed(2)
        : '',
  );
  late final TextEditingController customHourlyRate = TextEditingController(
    text: widget.existing?.customHourlyRateMinor != null
        ? (widget.existing!.customHourlyRateMinor! / 100).toStringAsFixed(2)
        : '',
  );
  late final TextEditingController breakMinutesCtrl = TextEditingController(
    text: (widget.existing?.breakMinutes ?? widget.initialBreakMinutes ?? 0) > 0
        ? (widget.existing?.breakMinutes ?? widget.initialBreakMinutes ?? 0)
              .toString()
        : '',
  );
  late final TextEditingController tipsCtrl = TextEditingController(
    text: (widget.existing?.tipsMinor ?? 0) > 0
        ? (widget.existing!.tipsMinor / 100).toStringAsFixed(2)
        : '',
  );
  late final TextEditingController bonusCtrl = TextEditingController(
    text: (widget.existing?.bonusMinor ?? 0) > 0
        ? (widget.existing!.bonusMinor / 100).toStringAsFixed(2)
        : '',
  );
  late final TextEditingController penaltyCtrl = TextEditingController(
    text: (widget.existing?.penaltyMinor ?? 0) > 0
        ? (widget.existing!.penaltyMinor / 100).toStringAsFixed(2)
        : '',
  );
  late final TextEditingController rateMultiplierCtrl = TextEditingController(
    text: widget.existing?.rateMultiplier != null
        ? widget.existing!.rateMultiplier.toString()
        : '',
  );
  late ShiftKind shiftKind = widget.existing?.kind ?? widget.kind;
  late bool isNightShift = widget.existing?.isNightShift ?? false;
  late bool isHoliday = widget.existing?.isHoliday ?? false;
  late DateTime start =
      widget.existing?.actualStart ??
      widget.initialStart ??
      const ScheduleService().startAt(widget.data.schedule, widget.date);
  late DateTime end =
      widget.existing?.actualEnd ??
      widget.initialEnd ??
      const ScheduleService().endAt(widget.data.schedule, widget.date);
  late Set<String> people = widget.existing?.colleagueIds.toSet() ?? <String>{};

  @override
  void initState() {
    super.initState();
    revenue.addListener(_onFieldChanged);
    customPercent.addListener(_onFieldChanged);
    customDailyRate.addListener(_onFieldChanged);
    customHourlyRate.addListener(_onFieldChanged);
    breakMinutesCtrl.addListener(_onFieldChanged);
    tipsCtrl.addListener(_onFieldChanged);
    bonusCtrl.addListener(_onFieldChanged);
    penaltyCtrl.addListener(_onFieldChanged);
    rateMultiplierCtrl.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    revenue.removeListener(_onFieldChanged);
    customPercent.removeListener(_onFieldChanged);
    customDailyRate.removeListener(_onFieldChanged);
    customHourlyRate.removeListener(_onFieldChanged);
    breakMinutesCtrl.removeListener(_onFieldChanged);
    tipsCtrl.removeListener(_onFieldChanged);
    bonusCtrl.removeListener(_onFieldChanged);
    penaltyCtrl.removeListener(_onFieldChanged);
    rateMultiplierCtrl.removeListener(_onFieldChanged);
    revenue.dispose();
    comment.dispose();
    customPercent.dispose();
    customDailyRate.dispose();
    customHourlyRate.dispose();
    breakMinutesCtrl.dispose();
    tipsCtrl.dispose();
    bonusCtrl.dispose();
    penaltyCtrl.dispose();
    rateMultiplierCtrl.dispose();
    super.dispose();
  }

  Future<void> _time(bool isStart) async {
    final value = isStart ? start : end;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(value),
    );
    if (picked != null) {
      setState(() {
        final result = DateTime(
          widget.date.year,
          widget.date.month,
          widget.date.day,
          picked.hour,
          picked.minute,
        );
        if (isStart) {
          start = result;
        } else {
          end = result;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings(widget.data.settings.language);

    final parsedRevenue =
        ((num.tryParse(revenue.text.replaceAll(',', '.')) ?? 0) * 100).round();
    final parsedCustomPercent = num.tryParse(
      customPercent.text.replaceAll(',', '.'),
    )?.toDouble();
    final parsedCustomRate = customDailyRate.text.trim().isEmpty
        ? null
        : ((num.tryParse(customDailyRate.text.replaceAll(',', '.')) ?? 0) * 100)
              .round();
    final parsedCustomHourlyRate = customHourlyRate.text.trim().isEmpty
        ? null
        : ((num.tryParse(customHourlyRate.text.replaceAll(',', '.')) ?? 0) *
                  100)
              .round();

    final absencesEnabled =
        widget.data.settings.featureModules.absencesAndOvertimeEnabled;
    final parsedBreakMinutes = absencesEnabled
        ? (int.tryParse(breakMinutesCtrl.text.trim()) ?? 0).clamp(0, 720)
        : 0;
    final parsedTipsMinor = absencesEnabled
        ? ((num.tryParse(tipsCtrl.text.replaceAll(',', '.')) ?? 0) * 100)
              .round()
        : 0;
    final parsedBonusMinor = absencesEnabled
        ? ((num.tryParse(bonusCtrl.text.replaceAll(',', '.')) ?? 0) * 100)
              .round()
        : 0;
    final parsedPenaltyMinor = absencesEnabled
        ? ((num.tryParse(penaltyCtrl.text.replaceAll(',', '.')) ?? 0) * 100)
              .round()
        : 0;
    final parsedRateMultiplier = absencesEnabled
        ? num.tryParse(rateMultiplierCtrl.text.replaceAll(',', '.'))?.toDouble()
        : null;
    final rawWorkedMinutes = end.difference(start).inMinutes;
    final workedHours =
        (computeWorkedHours(start, end) - parsedBreakMinutes / 60.0).clamp(
          0.0,
          24.0,
        );
    final effectiveEnd = rawWorkedMinutes < 0
        ? end.add(const Duration(days: 1))
        : end;
    final liveEarningsMinor = const FinanceService().earnings(
      revenueMinor: widget.data.payment.trackRevenue ? parsedRevenue : 0,
      payment: widget.data.payment,
      kind: shiftKind,
      customRevenuePercent: parsedCustomPercent,
      customDailyRateMinor: parsedCustomRate,
      customHourlyRateMinor: parsedCustomHourlyRate,
      workedHours: workedHours,
      tipsMinor: parsedTipsMinor,
      bonusMinor: parsedBonusMinor,
      penaltyMinor: parsedPenaltyMinor,
      rateMultiplier: parsedRateMultiplier,
      isNightShift: absencesEnabled && isNightShift,
      isHoliday: absencesEnabled && isHoliday,
    );

    final showRevenueWarning =
        widget.data.payment.trackRevenue &&
        parsedCustomPercent != null &&
        parsedCustomPercent > 0 &&
        parsedRevenue <= 0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ListView(
        shrinkWrap: true,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.existing == null
                      ? strings.completeDay
                      : (strings.isRu ? 'Изменить смену' : 'Edit shift'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text(
            DateFormat.yMMMMd(
              strings.isRu ? 'ru_RU' : 'en_US',
            ).format(widget.date),
          ),
          if (widget.existing == null &&
              widget.data.shifts.any((s) => s.kind.isWorking)) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                avatar: const Icon(Icons.history_rounded, size: 16),
                label: Text(
                  strings.isRu ? 'Как в прошлую смену' : 'Copy last shift',
                ),
                onPressed: () {
                  final last = [...widget.data.shifts]
                    ..sort((a, b) => b.date.compareTo(a.date));
                  final src = last.where((s) => s.kind.isWorking).firstOrNull;
                  if (src == null) return;
                  setState(() {
                    start = DateTime(
                      widget.date.year,
                      widget.date.month,
                      widget.date.day,
                      src.actualStart.hour,
                      src.actualStart.minute,
                    );
                    end = DateTime(
                      widget.date.year,
                      widget.date.month,
                      widget.date.day,
                      src.actualEnd.hour,
                      src.actualEnd.minute,
                    );
                    revenue.text = src.revenueMinor > 0
                        ? (src.revenueMinor / 100).toStringAsFixed(2)
                        : '';
                    breakMinutesCtrl.text = src.breakMinutes > 0
                        ? '${src.breakMinutes}'
                        : '';
                    tipsCtrl.text = src.tipsMinor > 0
                        ? (src.tipsMinor / 100).toStringAsFixed(2)
                        : '';
                  });
                },
              ),
            ),
          ],
          if (absencesEnabled) ...[
            const SizedBox(height: 12),
            CraftInlineSelectorGrid<ShiftKind>(
              items: [
                for (final k in ShiftKind.values)
                  CraftOptionItem<ShiftKind>(
                    value: k,
                    title: strings.shiftKindName(k),
                    icon: k.isWorking
                        ? Icons.work_outline_rounded
                        : Icons.event_busy_outlined,
                  ),
              ],
              selectedValue: shiftKind,
              onChanged: (k) => setState(() => shiftKind = k),
            ),
          ],
          const SizedBox(height: 16),
          AdaptiveTimeFields(
            start: TimeTile(
              label: strings.isRu ? 'Начало' : 'Start',
              value: DateFormat.Hm().format(start),
              onTap: () => _time(true),
            ),
            end: TimeTile(
              label: strings.isRu ? 'Конец' : 'End',
              value: DateFormat.Hm().format(end),
              onTap: () => _time(false),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            strings.isRu ? 'С кем работали' : 'Who worked with you',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          ...widget.data.colleagues.map(
            (person) => CheckboxListTile(
              value: people.contains(person.id),
              onChanged: (selected) => setState(
                () => selected == true
                    ? people.add(person.id)
                    : people.remove(person.id),
              ),
              title: Text(person.name),
              secondary: WorkAvatar(person: person),
              controlAffinity: ListTileControlAffinity.trailing,
            ),
          ),
          if (widget.data.payment.trackRevenue) ...[
            TextField(
              controller: revenue,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: strings.revenue,
                prefixIcon: const Icon(Icons.point_of_sale_rounded),
                suffixText: widget.data.settings.currency.symbol,
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: comment,
            maxLines: 3,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.notes_rounded),
              labelText: strings.isRu
                  ? 'Комментарий (необязательно)'
                  : 'Comment (optional)',
            ),
          ),
          const SizedBox(height: 12),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              initiallyExpanded: false,
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(top: 8, bottom: 8),
              leading: const Icon(Icons.tune_rounded),
              title: Text(
                strings.additional,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              children: [
                if (widget.data.payment.trackRevenue) ...[
                  TextField(
                    controller: customPercent,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.customPercentLabel,
                      prefixIcon: const Icon(Icons.percent_rounded),
                      suffixText: '%',
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (widget.data.payment.salaryMode !=
                    SalaryCalculationMode.daily) ...[
                  TextField(
                    controller: customHourlyRate,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.customHourlyRateLabelFor(
                        widget.data.settings.currency,
                      ),
                      prefixIcon: const Icon(Icons.schedule_rounded),
                      suffixText:
                          '${widget.data.settings.currency.symbol}/${strings.isRu ? "ч" : "h"}',
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: customDailyRate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: strings.customDailyRateLabelFor(
                      widget.data.settings.currency,
                    ),
                    prefixIcon: const Icon(Icons.payments_outlined),
                    suffixText: widget.data.settings.currency.symbol,
                  ),
                ),
                if (absencesEnabled) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: breakMinutesCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: strings.breakMinutesLabel,
                      prefixIcon: const Icon(Icons.free_breakfast_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: rateMultiplierCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.rateMultiplierLabel,
                      prefixIcon: const Icon(Icons.close_rounded),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: tipsCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.tipsLabel,
                      prefixIcon: const Icon(Icons.volunteer_activism_outlined),
                      suffixText: widget.data.settings.currency.symbol,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: bonusCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.bonusLabel,
                      prefixIcon: const Icon(Icons.add_circle_outline_rounded),
                      suffixText: widget.data.settings.currency.symbol,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: penaltyCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.penaltyLabel,
                      prefixIcon: const Icon(
                        Icons.remove_circle_outline_rounded,
                      ),
                      suffixText: widget.data.settings.currency.symbol,
                    ),
                  ),
                  Material(
                    type: MaterialType.transparency,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(strings.nightShiftLabel),
                          value: isNightShift,
                          onChanged: (v) => setState(() => isNightShift = v),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(strings.holidayShiftLabel),
                          value: isHoliday,
                          onChanged: (v) => setState(() => isHoliday = v),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (showRevenueWarning) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.errorContainer.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    color: Theme.of(context).colorScheme.onErrorContainer,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      strings.revenueRequiredForPercentNotice,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(
                  context,
                ).colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.calculate_outlined,
                  color: Theme.of(context).colorScheme.primary,
                  size: 28,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.shiftTotalEarnings,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                      ),
                      Text(
                        money(widget.data, liveEarningsMinor),
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () async {
              final amount =
                  ((num.tryParse(revenue.text.replaceAll(',', '.')) ?? 0) * 100)
                      .round();
              final percent = num.tryParse(
                customPercent.text.replaceAll(',', '.'),
              )?.toDouble();
              final rate = customDailyRate.text.trim().isEmpty
                  ? null
                  : ((num.tryParse(customDailyRate.text.replaceAll(',', '.')) ??
                                0) *
                            100)
                        .round();

              if (widget.data.payment.trackRevenue &&
                  percent != null &&
                  percent > 0 &&
                  amount <= 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(strings.revenueRequiredForPercentNotice),
                  ),
                );
              }

              await ref
                  .read(appControllerProvider.notifier)
                  .saveShift(
                    id: widget.existing?.id,
                    reminderTarget: widget.reminderTarget,
                    date: widget.date,
                    kind: shiftKind,
                    start: start,
                    end: effectiveEnd,
                    colleagueIds: people.toList(),
                    revenueMinor: widget.data.payment.trackRevenue ? amount : 0,
                    comment: comment.text,
                    customRevenuePercent: widget.data.payment.trackRevenue
                        ? percent
                        : null,
                    customDailyRateMinor: rate,
                    customHourlyRateMinor: customHourlyRate.text.trim().isEmpty
                        ? null
                        : ((num.tryParse(
                                        customHourlyRate.text.replaceAll(
                                          ',',
                                          '.',
                                        ),
                                      ) ??
                                      0) *
                                  100)
                              .round(),
                    breakMinutes: parsedBreakMinutes,
                    tipsMinor: parsedTipsMinor,
                    bonusMinor: parsedBonusMinor,
                    penaltyMinor: parsedPenaltyMinor,
                    rateMultiplier: parsedRateMultiplier,
                    isNightShift: absencesEnabled && isNightShift,
                    isHoliday: absencesEnabled && isHoliday,
                  );
              widget.onSaved?.call();
              if (context.mounted) Navigator.pop(context);
            },
            child: Text(strings.save),
          ),
          if (widget.existing != null)
            TextButton.icon(
              onPressed: () async {
                await ref
                    .read(appControllerProvider.notifier)
                    .deleteShift(widget.existing!.id);
                if (context.mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.delete_outline),
              label: Text(strings.isRu ? 'Удалить смену' : 'Delete shift'),
            ),
        ],
      ),
    );
  }
}

class InlineShiftCompletionForm extends ConsumerStatefulWidget {
  const InlineShiftCompletionForm({
    super.key,
    required this.data,
    required this.date,
    required this.kind,
  });

  final AppState data;
  final DateTime date;
  final ShiftKind kind;

  @override
  ConsumerState<InlineShiftCompletionForm> createState() =>
      _InlineShiftCompletionFormState();
}

class _InlineShiftCompletionFormState
    extends ConsumerState<InlineShiftCompletionForm> {
  late final TextEditingController _revenue = TextEditingController();
  late final TextEditingController _comment = TextEditingController();
  late final TextEditingController _customPercent = TextEditingController();
  late final TextEditingController _customDailyRate = TextEditingController();
  late final TextEditingController _customHourlyRate = TextEditingController();
  late final TextEditingController _breakMinutes = TextEditingController();
  late final TextEditingController _tips = TextEditingController();
  late final TextEditingController _bonus = TextEditingController();
  late final TextEditingController _penalty = TextEditingController();
  late final TextEditingController _rateMultiplier = TextEditingController();
  late ShiftKind _shiftKind = widget.kind;
  bool _isNightShift = false;
  bool _isHoliday = false;
  late DateTime _start = const ScheduleService().startAt(
    widget.data.schedule,
    widget.date,
  );
  late DateTime _end = const ScheduleService().endAt(
    widget.data.schedule,
    widget.date,
  );
  final Set<String> _colleagueIds = <String>{};

  @override
  void initState() {
    super.initState();
    _revenue.addListener(_onFieldChanged);
    _customPercent.addListener(_onFieldChanged);
    _customDailyRate.addListener(_onFieldChanged);
    _customHourlyRate.addListener(_onFieldChanged);
    _breakMinutes.addListener(_onFieldChanged);
    _tips.addListener(_onFieldChanged);
    _bonus.addListener(_onFieldChanged);
    _penalty.addListener(_onFieldChanged);
    _rateMultiplier.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _revenue.removeListener(_onFieldChanged);
    _customPercent.removeListener(_onFieldChanged);
    _customDailyRate.removeListener(_onFieldChanged);
    _customHourlyRate.removeListener(_onFieldChanged);
    _breakMinutes.removeListener(_onFieldChanged);
    _tips.removeListener(_onFieldChanged);
    _bonus.removeListener(_onFieldChanged);
    _penalty.removeListener(_onFieldChanged);
    _rateMultiplier.removeListener(_onFieldChanged);
    _revenue.dispose();
    _comment.dispose();
    _customPercent.dispose();
    _customDailyRate.dispose();
    _customHourlyRate.dispose();
    _breakMinutes.dispose();
    _tips.dispose();
    _bonus.dispose();
    _penalty.dispose();
    _rateMultiplier.dispose();
    super.dispose();
  }

  Future<void> _pickTime(bool isStart) async {
    final current = isStart ? _start : _end;
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (selected == null) return;
    setState(() {
      final result = DateTime(
        widget.date.year,
        widget.date.month,
        widget.date.day,
        selected.hour,
        selected.minute,
      );
      if (isStart) {
        _start = result;
      } else {
        _end = result;
      }
    });
  }

  Future<void> _save() async {
    final revenueMinor =
        ((num.tryParse(_revenue.text.replaceAll(',', '.')) ?? 0) * 100).round();
    final percent = num.tryParse(
      _customPercent.text.replaceAll(',', '.'),
    )?.toDouble();
    final rate = _customDailyRate.text.trim().isEmpty
        ? null
        : ((num.tryParse(_customDailyRate.text.replaceAll(',', '.')) ?? 0) *
                  100)
              .round();
    final hourly = _customHourlyRate.text.trim().isEmpty
        ? null
        : ((num.tryParse(_customHourlyRate.text.replaceAll(',', '.')) ?? 0) *
                  100)
              .round();

    if (widget.data.payment.trackRevenue &&
        percent != null &&
        percent > 0 &&
        revenueMinor <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            Strings(
              widget.data.settings.language,
            ).revenueRequiredForPercentNotice,
          ),
        ),
      );
    }

    final absencesEnabled =
        widget.data.settings.featureModules.absencesAndOvertimeEnabled;
    final parsedBreakMinutes = absencesEnabled
        ? (int.tryParse(_breakMinutes.text.trim()) ?? 0).clamp(0, 720)
        : 0;
    final parsedTipsMinor = absencesEnabled
        ? ((num.tryParse(_tips.text.replaceAll(',', '.')) ?? 0) * 100).round()
        : 0;
    final parsedBonusMinor = absencesEnabled
        ? ((num.tryParse(_bonus.text.replaceAll(',', '.')) ?? 0) * 100).round()
        : 0;
    final parsedPenaltyMinor = absencesEnabled
        ? ((num.tryParse(_penalty.text.replaceAll(',', '.')) ?? 0) * 100)
              .round()
        : 0;
    final parsedRateMultiplier = absencesEnabled
        ? num.tryParse(_rateMultiplier.text.replaceAll(',', '.'))?.toDouble()
        : null;

    final effectiveEnd = _end.isBefore(_start)
        ? _end.add(const Duration(days: 1))
        : _end;
    await ref
        .read(appControllerProvider.notifier)
        .saveShift(
          date: widget.date,
          kind: _shiftKind,
          start: _start,
          end: effectiveEnd,
          colleagueIds: _colleagueIds.toList(),
          revenueMinor: widget.data.payment.trackRevenue ? revenueMinor : 0,
          comment: _comment.text,
          customRevenuePercent: widget.data.payment.trackRevenue
              ? percent
              : null,
          customDailyRateMinor: rate,
          customHourlyRateMinor: hourly,
          breakMinutes: parsedBreakMinutes,
          tipsMinor: parsedTipsMinor,
          bonusMinor: parsedBonusMinor,
          penaltyMinor: parsedPenaltyMinor,
          rateMultiplier: parsedRateMultiplier,
          isNightShift: absencesEnabled && _isNightShift,
          isHoliday: absencesEnabled && _isHoliday,
        );
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings(widget.data.settings.language);

    final parsedRevenue =
        ((num.tryParse(_revenue.text.replaceAll(',', '.')) ?? 0) * 100).round();
    final parsedCustomPercent = num.tryParse(
      _customPercent.text.replaceAll(',', '.'),
    )?.toDouble();
    final parsedCustomRate = _customDailyRate.text.trim().isEmpty
        ? null
        : ((num.tryParse(_customDailyRate.text.replaceAll(',', '.')) ?? 0) *
                  100)
              .round();
    final parsedCustomHourlyRate = _customHourlyRate.text.trim().isEmpty
        ? null
        : ((num.tryParse(_customHourlyRate.text.replaceAll(',', '.')) ?? 0) *
                  100)
              .round();

    final absencesEnabled =
        widget.data.settings.featureModules.absencesAndOvertimeEnabled;
    final parsedBreakMinutes = absencesEnabled
        ? (int.tryParse(_breakMinutes.text.trim()) ?? 0).clamp(0, 720)
        : 0;
    final parsedTipsMinor = absencesEnabled
        ? ((num.tryParse(_tips.text.replaceAll(',', '.')) ?? 0) * 100).round()
        : 0;
    final parsedBonusMinor = absencesEnabled
        ? ((num.tryParse(_bonus.text.replaceAll(',', '.')) ?? 0) * 100).round()
        : 0;
    final parsedPenaltyMinor = absencesEnabled
        ? ((num.tryParse(_penalty.text.replaceAll(',', '.')) ?? 0) * 100)
              .round()
        : 0;
    final parsedRateMultiplier = absencesEnabled
        ? num.tryParse(_rateMultiplier.text.replaceAll(',', '.'))?.toDouble()
        : null;
    final cardHours =
        (computeWorkedHours(_start, _end) - parsedBreakMinutes / 60.0).clamp(
          0.0,
          24.0,
        );
    final liveEarningsMinor = const FinanceService().earnings(
      revenueMinor: widget.data.payment.trackRevenue ? parsedRevenue : 0,
      payment: widget.data.payment,
      kind: _shiftKind,
      customRevenuePercent: parsedCustomPercent,
      customDailyRateMinor: parsedCustomRate,
      customHourlyRateMinor: parsedCustomHourlyRate,
      workedHours: cardHours,
      tipsMinor: parsedTipsMinor,
      bonusMinor: parsedBonusMinor,
      penaltyMinor: parsedPenaltyMinor,
      rateMultiplier: parsedRateMultiplier,
      isNightShift: absencesEnabled && _isNightShift,
      isHoliday: absencesEnabled && _isHoliday,
    );

    final showRevenueWarning =
        widget.data.payment.trackRevenue &&
        parsedCustomPercent != null &&
        parsedCustomPercent > 0 &&
        parsedRevenue <= 0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(
                    Icons.receipt_long_rounded,
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.isRu ? 'Заполните смену' : 'Fill in shift',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.data.payment.trackRevenue
                            ? strings.shiftTimeTeamRevenue
                            : strings.shiftTimeAndTeam,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (absencesEnabled) ...[
              CraftInlineSelectorGrid<ShiftKind>(
                items: [
                  for (final k in ShiftKind.values)
                    CraftOptionItem<ShiftKind>(
                      value: k,
                      title: strings.shiftKindName(k),
                      icon: k.isWorking
                          ? Icons.work_outline_rounded
                          : Icons.event_busy_outlined,
                    ),
                ],
                selectedValue: _shiftKind,
                onChanged: (k) => setState(() => _shiftKind = k),
              ),
              const SizedBox(height: 16),
            ],
            AdaptiveTimeFields(
              start: TimeTile(
                label: strings.isRu ? 'Начало' : 'Start',
                value: DateFormat.Hm().format(_start),
                onTap: () => _pickTime(true),
              ),
              end: TimeTile(
                label: strings.isRu ? 'Конец' : 'End',
                value: DateFormat.Hm().format(_end),
                onTap: () => _pickTime(false),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              strings.isRu ? 'С кем работали' : 'Who worked with you',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 10),
            if (widget.data.colleagues.isEmpty)
              Text(
                strings.isRu
                    ? 'Добавьте коллег в профиле.'
                    : 'Add colleagues from Profile.',
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: widget.data.colleagues.map((person) {
                  final selected = _colleagueIds.contains(person.id);
                  return FilterChip(
                    selected: selected,
                    onSelected: (value) => setState(
                      () => value
                          ? _colleagueIds.add(person.id)
                          : _colleagueIds.remove(person.id),
                    ),
                    avatar: WorkAvatar(person: person),
                    label: Text(person.name),
                  );
                }).toList(),
              ),
            const SizedBox(height: 20),
            if (widget.data.payment.trackRevenue) ...[
              TextField(
                controller: _revenue,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: strings.revenue,
                  prefixIcon: const Icon(Icons.point_of_sale_rounded),
                  suffixText: widget.data.settings.currency.symbol,
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _comment,
              maxLines: 2,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.notes_rounded),
                labelText: strings.isRu
                    ? 'Комментарий (необязательно)'
                    : 'Comment (optional)',
              ),
            ),
            const SizedBox(height: 12),
            Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded: false,
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(top: 8, bottom: 8),
                leading: const Icon(Icons.tune_rounded),
                title: Text(
                  strings.additional,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                children: [
                  if (widget.data.payment.trackRevenue) ...[
                    TextField(
                      controller: _customPercent,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.customPercentLabel,
                        prefixIcon: const Icon(Icons.percent_rounded),
                        suffixText: '%',
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (widget.data.payment.salaryMode !=
                      SalaryCalculationMode.daily) ...[
                    TextField(
                      controller: _customHourlyRate,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.customHourlyRateLabelFor(
                          widget.data.settings.currency,
                        ),
                        prefixIcon: const Icon(Icons.schedule_rounded),
                        suffixText:
                            '${widget.data.settings.currency.symbol}/${strings.isRu ? "ч" : "h"}',
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: _customDailyRate,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.customDailyRateLabelFor(
                        widget.data.settings.currency,
                      ),
                      prefixIcon: const Icon(Icons.payments_outlined),
                      suffixText: widget.data.settings.currency.symbol,
                    ),
                  ),
                  if (absencesEnabled) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _breakMinutes,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: strings.breakMinutesLabel,
                        prefixIcon: const Icon(Icons.free_breakfast_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _rateMultiplier,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.rateMultiplierLabel,
                        prefixIcon: const Icon(Icons.close_rounded),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _tips,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.tipsLabel,
                        prefixIcon: const Icon(
                          Icons.volunteer_activism_outlined,
                        ),
                        suffixText: widget.data.settings.currency.symbol,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _bonus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.bonusLabel,
                        prefixIcon: const Icon(
                          Icons.add_circle_outline_rounded,
                        ),
                        suffixText: widget.data.settings.currency.symbol,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _penalty,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.penaltyLabel,
                        prefixIcon: const Icon(
                          Icons.remove_circle_outline_rounded,
                        ),
                        suffixText: widget.data.settings.currency.symbol,
                      ),
                    ),
                    Material(
                      type: MaterialType.transparency,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(strings.nightShiftLabel),
                            value: _isNightShift,
                            onChanged: (v) => setState(() => _isNightShift = v),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(strings.holidayShiftLabel),
                            value: _isHoliday,
                            onChanged: (v) => setState(() => _isHoliday = v),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (showRevenueWarning) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.errorContainer.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      color: Theme.of(context).colorScheme.onErrorContainer,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.revenueRequiredForPercentNotice,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Theme.of(
                    context,
                  ).colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.calculate_outlined,
                    color: Theme.of(context).colorScheme.primary,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.shiftTotalEarnings,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                        Text(
                          money(widget.data, liveEarningsMinor),
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.check_circle_rounded),
              label: Text(strings.isRu ? 'Заполнить' : 'Complete'),
            ),
          ],
        ),
      ),
    );
  }
}
