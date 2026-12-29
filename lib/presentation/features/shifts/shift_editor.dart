import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../application/app_controller.dart';
import '../../../core/l10n/strings.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/models.dart';
import '../../../domain/shift_reminder_target.dart';
import '../../../domain/schedule_service.dart';
import '../../../shared/widgets/craft_selectors.dart';
import '../../../shared/widgets/craft_surface.dart';
import '../../shared/app_ui_helpers.dart';

const _mainWorkplaceSentinel = '__main_workplace__';

Future<void> showShiftEditor(
  BuildContext context, {
  required AppState data,
  required DateTime date,
  required ShiftKind kind,
  Shift? existing,
  DateTime? initialStart,
  DateTime? initialEnd,
  int? initialBreakMinutes,
  String? initialWorkplaceId,
  VoidCallback? onSaved,
  Future<bool> Function()? onSavedAsync,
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
      initialWorkplaceId: initialWorkplaceId,
      onSaved: onSaved,
      onSavedAsync: onSavedAsync,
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
    this.initialWorkplaceId,
    this.onSaved,
    this.onSavedAsync,
    this.reminderTarget,
  });
  final AppState data;
  final DateTime date;
  final ShiftKind kind;
  final Shift? existing;
  final DateTime? initialStart;
  final DateTime? initialEnd;
  final int? initialBreakMinutes;
  final String? initialWorkplaceId;
  final VoidCallback? onSaved;
  final Future<bool> Function()? onSavedAsync;
  final ShiftReminderTarget? reminderTarget;

  @override
  ConsumerState<_ShiftEditor> createState() => _ShiftEditorState();
}

double? _parseShiftNonNegativeDouble(String raw) {
  final clean = raw.replaceAll(RegExp(r'\s+'), '').replaceAll(',', '.');
  if (clean.isEmpty) return 0.0;
  final parsed = double.tryParse(clean);
  if (parsed == null || !parsed.isFinite || parsed < 0) return null;
  return parsed;
}

int? _parseShiftNonNegativeMinor(String raw) {
  final parsed = _parseShiftNonNegativeDouble(raw);
  if (parsed == null) return null;
  return (parsed * 100).round();
}

int? _parseShiftNonNegativeInt(String raw) {
  final clean = raw.replaceAll(RegExp(r'\s+'), '');
  if (clean.isEmpty) return 0;
  final parsed = int.tryParse(clean);
  if (parsed == null || parsed < 0) return null;
  return parsed;
}

class _ShiftEditorState extends ConsumerState<_ShiftEditor> {
  static const FinanceService _finance = FinanceService();
  static const ScheduleService _scheduleService = ScheduleService();

  late String? _workplaceId = _resolveInitialWorkplaceId();

  String? _resolveInitialWorkplaceId() {
    if (widget.reminderTarget != null) return widget.reminderTarget!.workplaceId;
    if (!widget.data.settings.featureModules.multiWorkplaceEnabled) {
      return widget.existing?.workplaceId;
    }
    return widget.existing?.workplaceId ??
        widget.initialWorkplaceId ??
        widget.data.settings.activeWorkplaceId;
  }

  Schedule get _activeSchedule =>
      _finance.scheduleForWorkplace(widget.data, _workplaceId);

  PaymentSettings get _activePayment =>
      _finance.paymentForWorkplace(widget.data, _workplaceId);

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
      _scheduleService.startAt(_activeSchedule, widget.date);
  late DateTime end =
      widget.existing?.actualEnd ??
      widget.initialEnd ??
      _scheduleService.endAt(_activeSchedule, widget.date);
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
    if (!mounted || picked == null) return;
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

  @override
  Widget build(BuildContext context) {
    final strings = Strings(widget.data.settings.language);
    final scheme = Theme.of(context).colorScheme;
    final payment = _activePayment;
    final multiWp = widget.data.settings.featureModules.multiWorkplaceEnabled;
    final activeWorkplaces = widget.data.workplaces
        .where((w) => !w.archived)
        .toList();
    final currentWp = _workplaceId == null
        ? null
        : widget.data.workplaces
              .where((w) => w.id == _workplaceId)
              .firstOrNull;
    final showWorkplacePicker =
        multiWp &&
        widget.existing == null &&
        widget.data.settings.activeWorkplaceId == null &&
        activeWorkplaces.isNotEmpty;
    final selectableWorkplaces = [
      ...activeWorkplaces,
      if (currentWp != null && currentWp.archived) currentWp,
    ];

    final parsedRevenue = _parseShiftNonNegativeMinor(revenue.text) ?? 0;
    final parsedCustomPercent = customPercent.text.trim().isEmpty
        ? null
        : _parseShiftNonNegativeDouble(customPercent.text);
    final parsedCustomRate = customDailyRate.text.trim().isEmpty
        ? null
        : _parseShiftNonNegativeMinor(customDailyRate.text);
    final parsedCustomHourlyRate = customHourlyRate.text.trim().isEmpty
        ? null
        : _parseShiftNonNegativeMinor(customHourlyRate.text);

    final absencesEnabled =
        widget.data.settings.featureModules.absencesAndOvertimeEnabled;
    final parsedBreakMinutes = absencesEnabled
        ? (_parseShiftNonNegativeInt(breakMinutesCtrl.text) ?? 0).clamp(0, 720)
        : (widget.existing?.breakMinutes ?? 0);
    final parsedTipsMinor = absencesEnabled
        ? (_parseShiftNonNegativeMinor(tipsCtrl.text) ?? 0)
        : (widget.existing?.tipsMinor ?? 0);
    final parsedBonusMinor = absencesEnabled
        ? (_parseShiftNonNegativeMinor(bonusCtrl.text) ?? 0)
        : (widget.existing?.bonusMinor ?? 0);
    final parsedPenaltyMinor = absencesEnabled
        ? (_parseShiftNonNegativeMinor(penaltyCtrl.text) ?? 0)
        : (widget.existing?.penaltyMinor ?? 0);
    final parsedRateMultiplier = absencesEnabled
        ? (rateMultiplierCtrl.text.trim().isEmpty
              ? null
              : _parseShiftNonNegativeDouble(rateMultiplierCtrl.text))
        : widget.existing?.rateMultiplier;
    final effectiveNight = absencesEnabled
        ? isNightShift
        : (widget.existing?.isNightShift ?? false);
    final effectiveHoliday = absencesEnabled
        ? isHoliday
        : (widget.existing?.isHoliday ?? false);

    final rawWorkedMinutes = end.difference(start).inMinutes;
    final workedHours =
        (computeWorkedHours(start, end) - parsedBreakMinutes / 60.0).clamp(
          0.0,
          24.0,
        );
    final effectiveEnd = rawWorkedMinutes < 0
        ? end.add(const Duration(days: 1))
        : end;
    final liveEarningsMinor = _finance.earnings(
      revenueMinor: shiftKind.isWorking && payment.trackRevenue
          ? parsedRevenue
          : 0,
      payment: payment,
      kind: shiftKind,
      customRevenuePercent: shiftKind.isWorking ? parsedCustomPercent : null,
      customDailyRateMinor: shiftKind.isWorking ? parsedCustomRate : null,
      customHourlyRateMinor:
          shiftKind.isWorking ? parsedCustomHourlyRate : null,
      manualEarningsMinor: widget.existing?.manualEarningsMinor,
      workedHours: workedHours,
      tipsMinor: parsedTipsMinor,
      bonusMinor: parsedBonusMinor,
      penaltyMinor: parsedPenaltyMinor,
      rateMultiplier: parsedRateMultiplier,
      isNightShift: effectiveNight,
      isHoliday: effectiveHoliday,
    );

    final showRevenueWarning =
        shiftKind.isWorking &&
        payment.trackRevenue &&
        parsedCustomPercent != null &&
        parsedCustomPercent > 0 &&
        parsedRevenue <= 0;

    final copyCandidates = widget.data.shifts
        .where((s) => s.kind.isWorking && s.workplaceId == _workplaceId)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    return SafeArea(
      top: false,
      child: Padding(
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
            if (widget.existing != null &&
                widget.existing!.origin == DataOrigin.online) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      (widget.existing!.externalId?.startsWith('learned:') ??
                              false)
                          ? Icons.schema_outlined
                          : Icons.cloud_done_outlined,
                      size: 18,
                      color: scheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              CraftPill(
                                label:
                                    (widget.existing!.externalId?.startsWith(
                                          'learned:',
                                        ) ??
                                        false)
                                    ? strings.dataOriginLearned
                                    : strings.dataOriginOnline,
                                color: scheme.primary,
                                foregroundColor: scheme.onPrimary,
                              ),
                              if (widget.existing!.externalPlanned)
                                CraftPill(
                                  label: strings.plannedShiftBadge,
                                  color: scheme.tertiaryContainer,
                                  foregroundColor: scheme.onTertiaryContainer,
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            (widget.existing!.externalId?.startsWith(
                                      'learned:',
                                    ) ??
                                    false)
                                ? (strings.isRu
                                      ? 'Импортировано через «Режим обучения». Локальное изменение сохранится до следующего импорта.'
                                      : 'Imported via Learned JSON template. Local edits stay until the next sync.')
                                : (strings.isRu
                                      ? 'Синхронизировано из AQSI. Локальное изменение сохранится до следующего обновления из кабинета.'
                                      : 'Synced from AQSI. Local edits stay until the next online sync overwrites this shift.'),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: scheme.onSecondaryContainer),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (showWorkplacePicker) ...[
              const SizedBox(height: 12),
              CraftCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                onTap: widget.reminderTarget != null ? null : () async {
                  final picked = await showCraftSelectorSheet<String>(
                    context: context,
                    title: strings.isRu ? 'Место работы' : 'Workplace',
                    selectedValue: _workplaceId ?? _mainWorkplaceSentinel,
                    isRussian: strings.isRu,
                    items: [
                      CraftOptionItem<String>(
                        value: _mainWorkplaceSentinel,
                        title: strings.isRu
                            ? 'Основной профиль'
                            : 'Default profile',
                        icon: Icons.work_outline_rounded,
                      ),
                      for (final wp in selectableWorkplaces)
                        CraftOptionItem<String>(
                          value: wp.id,
                          title: wp.name,
                          accentColor: Color(wp.colorValue),
                        ),
                    ],
                  );
                  if (!mounted || picked == null) return;
                  final nextWpId =
                      picked == _mainWorkplaceSentinel ? null : picked;
                  final nextSchedule = _finance.scheduleForWorkplace(
                    widget.data,
                    nextWpId,
                  );
                  setState(() {
                    _workplaceId = nextWpId;
                    if (widget.initialStart == null) {
                      start = _scheduleService.startAt(
                        nextSchedule,
                        widget.date,
                      );
                    }
                    if (widget.initialEnd == null) {
                      end = _scheduleService.endAt(nextSchedule, widget.date);
                    }
                  });
                },
                child: Row(
                  children: [
                    if (currentWp != null)
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: Color(currentWp.colorValue),
                          shape: BoxShape.circle,
                        ),
                      )
                    else
                      Icon(
                        Icons.storefront_rounded,
                        size: 20,
                        color: scheme.primary,
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        strings.isRu ? 'Место работы' : 'Workplace',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                    Flexible(
                      child: Text(
                        currentWp?.name ??
                            (strings.isRu
                                ? 'Основной профиль'
                                : 'Default profile'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.unfold_more_rounded,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ],
            if (widget.existing == null && copyCandidates.isNotEmpty) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: ActionChip(
                  avatar: const Icon(Icons.history_rounded, size: 16),
                  label: Text(
                    strings.isRu ? 'Как в прошлую смену' : 'Copy last shift',
                  ),
                  onPressed: () {
                    final src = copyCandidates.first;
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
            if (payment.trackRevenue && shiftKind.isWorking) ...[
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
                  if (payment.trackRevenue && shiftKind.isWorking) ...[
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
                  if (payment.salaryMode != SalaryCalculationMode.daily &&
                      shiftKind.isWorking) ...[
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
                  if (shiftKind.isWorking) ...[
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
                  ],
                  if (absencesEnabled) ...[
                    if (shiftKind.isWorking) const SizedBox(height: 12),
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
                        prefixIcon: const Icon(
                          Icons.volunteer_activism_outlined,
                        ),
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
                        prefixIcon: const Icon(
                          Icons.add_circle_outline_rounded,
                        ),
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
            FilledButton(
              onPressed: () async {
                void showErr(String msg) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(msg)),
                  );
                }

                final amount = shiftKind.isWorking
                    ? _parseShiftNonNegativeMinor(revenue.text)
                    : 0;
                final percent =
                    !shiftKind.isWorking || customPercent.text.trim().isEmpty
                    ? null
                    : _parseShiftNonNegativeDouble(customPercent.text);
                final rate =
                    !shiftKind.isWorking || customDailyRate.text.trim().isEmpty
                    ? null
                    : _parseShiftNonNegativeMinor(customDailyRate.text);
                final hourlyRate =
                    !shiftKind.isWorking ||
                        customHourlyRate.text.trim().isEmpty
                    ? null
                    : _parseShiftNonNegativeMinor(customHourlyRate.text);
                final breakMinsCheck = absencesEnabled
                    ? _parseShiftNonNegativeInt(breakMinutesCtrl.text)
                    : (widget.existing?.breakMinutes ?? 0);
                final tipsCheck = absencesEnabled
                    ? _parseShiftNonNegativeMinor(tipsCtrl.text)
                    : (widget.existing?.tipsMinor ?? 0);
                final bonusCheck = absencesEnabled
                    ? _parseShiftNonNegativeMinor(bonusCtrl.text)
                    : (widget.existing?.bonusMinor ?? 0);
                final penaltyCheck = absencesEnabled
                    ? _parseShiftNonNegativeMinor(penaltyCtrl.text)
                    : (widget.existing?.penaltyMinor ?? 0);
                final multCheck =
                    !absencesEnabled || rateMultiplierCtrl.text.trim().isEmpty
                    ? null
                    : _parseShiftNonNegativeDouble(rateMultiplierCtrl.text);

                if (amount == null ||
                    (shiftKind.isWorking &&
                        customPercent.text.trim().isNotEmpty &&
                        (percent == null || percent > 100)) ||
                    (shiftKind.isWorking &&
                        customDailyRate.text.trim().isNotEmpty &&
                        rate == null) ||
                    (shiftKind.isWorking &&
                        customHourlyRate.text.trim().isNotEmpty &&
                        hourlyRate == null) ||
                    breakMinsCheck == null ||
                    tipsCheck == null ||
                    bonusCheck == null ||
                    penaltyCheck == null ||
                    (absencesEnabled &&
                        rateMultiplierCtrl.text.trim().isNotEmpty &&
                        (multCheck == null || multCheck <= 0))) {
                  showErr(
                    strings.isRu
                        ? 'Проверьте числовые значения: отрицательные числа недопустимы'
                        : 'Check numeric values: negative numbers are not allowed',
                  );
                  return;
                }

                if (shiftKind.isWorking &&
                    payment.trackRevenue &&
                    percent != null &&
                    percent > 0 &&
                    amount <= 0) {
                  showErr(strings.revenueRequiredForPercentNotice);
                  return;
                }

                final effectiveRev =
                    shiftKind.isWorking && payment.trackRevenue ? amount : 0;

                final saved = await ref
                    .read(appControllerProvider.notifier)
                    .saveShift(
                      id: widget.existing?.id,
                      reminderTarget: widget.reminderTarget,
                      date: widget.date,
                      kind: shiftKind,
                      start: start,
                      end: effectiveEnd,
                      colleagueIds: people.toList(),
                      revenueMinor: effectiveRev,
                      comment: comment.text,
                      customRevenuePercent:
                          shiftKind.isWorking && payment.trackRevenue
                          ? percent
                          : null,
                      customDailyRateMinor: rate,
                      customHourlyRateMinor: hourlyRate,
                      workplaceId: _workplaceId,
                      breakMinutes: breakMinsCheck.clamp(0, 720),
                      tipsMinor: tipsCheck,
                      bonusMinor: bonusCheck,
                      penaltyMinor: penaltyCheck,
                      rateMultiplier: absencesEnabled
                          ? multCheck
                          : widget.existing?.rateMultiplier,
                      isNightShift: effectiveNight,
                      isHoliday: effectiveHoliday,
                    );
                if (!mounted) return;
                if (!saved) {
                  showErr(strings.saveFailedError);
                  return;
                }
                if (widget.onSavedAsync != null) {
                  await widget.onSavedAsync!();
                } else {
                  widget.onSaved?.call();
                }
                if (mounted) Navigator.of(this.context).pop();
              },
              child: Text(strings.save),
            ),
            if (widget.existing != null)
              TextButton.icon(
                onPressed: () async {
                  final deleted = await ref
                      .read(appControllerProvider.notifier)
                      .deleteShift(widget.existing!.id);
                  if (!mounted) return;
                  if (deleted) {
                    Navigator.of(this.context).pop();
                  } else {
                    ScaffoldMessenger.of(this.context).showSnackBar(
                      SnackBar(content: Text(strings.saveFailedError)),
                    );
                  }
                },
                icon: const Icon(Icons.delete_outline),
                label: Text(strings.isRu ? 'Удалить смену' : 'Delete shift'),
              ),
          ],
        ),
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
    this.workplaceId,
  });

  final AppState data;
  final DateTime date;
  final ShiftKind kind;
  final String? workplaceId;

  @override
  ConsumerState<InlineShiftCompletionForm> createState() =>
      _InlineShiftCompletionFormState();
}

class _InlineShiftCompletionFormState
    extends ConsumerState<InlineShiftCompletionForm> {
  static const FinanceService _finance = FinanceService();
  static const ScheduleService _scheduleService = ScheduleService();

  String? get _effectiveWorkplaceId =>
      widget.workplaceId ??
      (widget.data.settings.featureModules.multiWorkplaceEnabled
          ? widget.data.settings.activeWorkplaceId
          : null);

  Schedule get _activeSchedule =>
      _finance.scheduleForWorkplace(widget.data, _effectiveWorkplaceId);

  PaymentSettings get _activePayment =>
      _finance.paymentForWorkplace(widget.data, _effectiveWorkplaceId);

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
  late DateTime _start = _scheduleService.startAt(_activeSchedule, widget.date);
  late DateTime _end = _scheduleService.endAt(_activeSchedule, widget.date);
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
    if (!mounted || selected == null) return;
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
    final strings = Strings(widget.data.settings.language);
    final payment = _activePayment;
    final absencesEnabled =
        widget.data.settings.featureModules.absencesAndOvertimeEnabled;

    void showErr(String msg) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }

    final revenueMinor = _shiftKind.isWorking
        ? _parseShiftNonNegativeMinor(_revenue.text)
        : 0;
    final percent =
        !_shiftKind.isWorking || _customPercent.text.trim().isEmpty
        ? null
        : _parseShiftNonNegativeDouble(_customPercent.text);
    final rate =
        !_shiftKind.isWorking || _customDailyRate.text.trim().isEmpty
        ? null
        : _parseShiftNonNegativeMinor(_customDailyRate.text);
    final hourly =
        !_shiftKind.isWorking || _customHourlyRate.text.trim().isEmpty
        ? null
        : _parseShiftNonNegativeMinor(_customHourlyRate.text);
    final breakMinsCheck = absencesEnabled
        ? _parseShiftNonNegativeInt(_breakMinutes.text)
        : 0;
    final tipsCheck = absencesEnabled
        ? _parseShiftNonNegativeMinor(_tips.text)
        : 0;
    final bonusCheck = absencesEnabled
        ? _parseShiftNonNegativeMinor(_bonus.text)
        : 0;
    final penaltyCheck = absencesEnabled
        ? _parseShiftNonNegativeMinor(_penalty.text)
        : 0;
    final multCheck =
        !absencesEnabled || _rateMultiplier.text.trim().isEmpty
        ? null
        : _parseShiftNonNegativeDouble(_rateMultiplier.text);

    if (revenueMinor == null ||
        (_shiftKind.isWorking &&
            _customPercent.text.trim().isNotEmpty &&
            (percent == null || percent > 100)) ||
        (_shiftKind.isWorking &&
            _customDailyRate.text.trim().isNotEmpty &&
            rate == null) ||
        (_shiftKind.isWorking &&
            _customHourlyRate.text.trim().isNotEmpty &&
            hourly == null) ||
        breakMinsCheck == null ||
        tipsCheck == null ||
        bonusCheck == null ||
        penaltyCheck == null ||
        (absencesEnabled &&
            _rateMultiplier.text.trim().isNotEmpty &&
            (multCheck == null || multCheck <= 0))) {
      showErr(
        strings.isRu
            ? 'Проверьте числовые значения: отрицательные числа недопустимы'
            : 'Check numeric values: negative numbers are not allowed',
      );
      return;
    }

    if (_shiftKind.isWorking &&
        payment.trackRevenue &&
        percent != null &&
        percent > 0 &&
        revenueMinor <= 0) {
      showErr(strings.revenueRequiredForPercentNotice);
      return;
    }

    final effectiveEnd = _end.isBefore(_start)
        ? _end.add(const Duration(days: 1))
        : _end;
    final saved = await ref
        .read(appControllerProvider.notifier)
        .saveShift(
          date: widget.date,
          kind: _shiftKind,
          start: _start,
          end: effectiveEnd,
          colleagueIds: _colleagueIds.toList(),
          revenueMinor:
              _shiftKind.isWorking && payment.trackRevenue ? revenueMinor : 0,
          comment: _comment.text,
          customRevenuePercent:
              _shiftKind.isWorking && payment.trackRevenue ? percent : null,
          customDailyRateMinor: rate,
          customHourlyRateMinor: hourly,
          workplaceId: _effectiveWorkplaceId,
          breakMinutes: breakMinsCheck.clamp(0, 720),
          tipsMinor: tipsCheck,
          bonusMinor: bonusCheck,
          penaltyMinor: penaltyCheck,
          rateMultiplier: multCheck,
          isNightShift: absencesEnabled && _isNightShift,
          isHoliday: absencesEnabled && _isHoliday,
        );
    if (!mounted) return;
    if (!saved) {
      showErr(strings.saveFailedError);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings(widget.data.settings.language);
    final payment = _activePayment;

    final parsedRevenue = _parseShiftNonNegativeMinor(_revenue.text) ?? 0;
    final parsedCustomPercent = _customPercent.text.trim().isEmpty
        ? null
        : _parseShiftNonNegativeDouble(_customPercent.text);
    final parsedCustomRate = _customDailyRate.text.trim().isEmpty
        ? null
        : _parseShiftNonNegativeMinor(_customDailyRate.text);
    final parsedCustomHourlyRate = _customHourlyRate.text.trim().isEmpty
        ? null
        : _parseShiftNonNegativeMinor(_customHourlyRate.text);

    final absencesEnabled =
        widget.data.settings.featureModules.absencesAndOvertimeEnabled;
    final parsedBreakMinutes = absencesEnabled
        ? (_parseShiftNonNegativeInt(_breakMinutes.text) ?? 0).clamp(0, 720)
        : 0;
    final parsedTipsMinor = absencesEnabled
        ? (_parseShiftNonNegativeMinor(_tips.text) ?? 0)
        : 0;
    final parsedBonusMinor = absencesEnabled
        ? (_parseShiftNonNegativeMinor(_bonus.text) ?? 0)
        : 0;
    final parsedPenaltyMinor = absencesEnabled
        ? (_parseShiftNonNegativeMinor(_penalty.text) ?? 0)
        : 0;
    final parsedRateMultiplier = absencesEnabled
        ? (_rateMultiplier.text.trim().isEmpty
              ? null
              : _parseShiftNonNegativeDouble(_rateMultiplier.text))
        : null;
    final cardHours =
        (computeWorkedHours(_start, _end) - parsedBreakMinutes / 60.0).clamp(
          0.0,
          24.0,
        );
    final liveEarningsMinor = _finance.earnings(
      revenueMinor: _shiftKind.isWorking && payment.trackRevenue
          ? parsedRevenue
          : 0,
      payment: payment,
      kind: _shiftKind,
      customRevenuePercent: _shiftKind.isWorking ? parsedCustomPercent : null,
      customDailyRateMinor: _shiftKind.isWorking ? parsedCustomRate : null,
      customHourlyRateMinor:
          _shiftKind.isWorking ? parsedCustomHourlyRate : null,
      workedHours: cardHours,
      tipsMinor: parsedTipsMinor,
      bonusMinor: parsedBonusMinor,
      penaltyMinor: parsedPenaltyMinor,
      rateMultiplier: parsedRateMultiplier,
      isNightShift: absencesEnabled && _isNightShift,
      isHoliday: absencesEnabled && _isHoliday,
    );

    final showRevenueWarning =
        _shiftKind.isWorking &&
        payment.trackRevenue &&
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
                        payment.trackRevenue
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
            if (payment.trackRevenue && _shiftKind.isWorking) ...[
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
                  if (payment.trackRevenue && _shiftKind.isWorking) ...[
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
                  if (payment.salaryMode != SalaryCalculationMode.daily &&
                      _shiftKind.isWorking) ...[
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
                  if (_shiftKind.isWorking) ...[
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
                  ],
                  if (absencesEnabled) ...[
                    if (_shiftKind.isWorking) const SizedBox(height: 12),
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
                            onChanged: (v) =>
                                setState(() => _isNightShift = v),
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
