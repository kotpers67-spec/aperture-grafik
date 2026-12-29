import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../application/app_controller.dart';
import '../../../core/formatting/currency_formatter.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/motion/tactile_physics.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/formula_engine.dart';
import '../../../domain/models.dart';
import '../../../shared/widgets/craft_selectors.dart';
import '../../../shared/widgets/craft_surface.dart';

const _workplacePalette = <int>[
  0xFF2F80ED,
  0xFF27AE60,
  0xFFF2994A,
  0xFF9B51E0,
  0xFFEB5757,
  0xFF0097A7,
  0xFF455A64,
];

class WorkplaceSwitcherBar extends StatelessWidget {
  const WorkplaceSwitcherBar({
    super.key,
    required this.workplaces,
    required this.activeWorkplaceId,
    required this.onSelected,
    required this.onManage,
    required this.isRussian,
  });

  final List<Workplace> workplaces;
  final String? activeWorkplaceId;
  final ValueChanged<String?> onSelected;
  final VoidCallback onManage;
  final bool isRussian;

  @override
  Widget build(BuildContext context) {
    final style = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final visible = workplaces.where((w) => !w.archived).toList();

    return SizedBox(
      height: 40,
      child: Row(
        children: [
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              children: [
                _SwitcherPill(
                  label: isRussian ? 'Все' : 'All',
                  selected: activeWorkplaceId == null,
                  dotColor: scheme.primary,
                  showDot: false,
                  onTap: () => onSelected(null),
                ),
                for (final wp in visible) ...[
                  const SizedBox(width: 8),
                  _SwitcherPill(
                    label: wp.name,
                    selected: activeWorkplaceId == wp.id,
                    dotColor: Color(wp.colorValue),
                    showDot: true,
                    onTap: () => onSelected(wp.id),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          TactilePressable(
            onTap: onManage,
            enableHaptics: true,
            borderRadius: BorderRadius.circular(style.pillRadius),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: style.surfaceElevated,
                borderRadius: BorderRadius.circular(style.pillRadius),
                border: style.borderWidth > 0 && style.borderColor.a > 0
                    ? Border.all(
                        color: style.borderColor,
                        width: style.borderWidth,
                      )
                    : null,
              ),
              child: Icon(
                Icons.tune_rounded,
                size: 18,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SwitcherPill extends StatelessWidget {
  const _SwitcherPill({
    required this.label,
    required this.selected,
    required this.dotColor,
    required this.showDot,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color dotColor;
  final bool showDot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final bg = selected ? scheme.primary : style.surfaceCard;
    final fg = selected ? scheme.onPrimary : scheme.onSurface;
    final borderColor = selected ? scheme.primary : style.borderColor;

    return TactilePressable(
      onTap: onTap,
      enableHaptics: true,
      borderRadius: BorderRadius.circular(style.pillRadius),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 168),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(style.pillRadius),
          border: (selected || style.borderColor.a > 0) && style.borderWidth > 0
              ? Border.all(color: borderColor, width: style.borderWidth)
              : null,
          boxShadow: selected ? style.controlShadows : const [],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showDot) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: selected ? scheme.onPrimary : dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showWorkplacesSheet(BuildContext context, WidgetRef ref) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => const _WorkplacesSheetBody(),
  );
}

class _WorkplacesSheetBody extends ConsumerWidget {
  const _WorkplacesSheetBody();

  IconData _scheduleIcon(ScheduleType type) => switch (type) {
    ScheduleType.threeThree => Icons.view_week_outlined,
    ScheduleType.twoTwo => Icons.calendar_view_day_outlined,
    ScheduleType.fiveTwo => Icons.work_outline_rounded,
    ScheduleType.weekdays => Icons.date_range_rounded,
    ScheduleType.oneTwo => Icons.looks_one_outlined,
    ScheduleType.oneThree => Icons.nights_stay_outlined,
    ScheduleType.twoTwoThree => Icons.repeat_rounded,
    ScheduleType.fourTwo => Icons.calendar_today_outlined,
    ScheduleType.customCycle => Icons.tune_rounded,
    ScheduleType.manual => Icons.touch_app_outlined,
  };

  IconData _salaryModeIcon(SalaryCalculationMode mode) => switch (mode) {
    SalaryCalculationMode.daily => Icons.today_rounded,
    SalaryCalculationMode.hourly => Icons.schedule_rounded,
    SalaryCalculationMode.combined => Icons.add_chart_rounded,
    SalaryCalculationMode.customFormula => Icons.functions_rounded,
  };

  String _salaryModeShort(SalaryCalculationMode mode, bool isRu) =>
      switch (mode) {
        SalaryCalculationMode.daily => isRu ? 'За смену' : 'Daily',
        SalaryCalculationMode.hourly => isRu ? 'Почасовая' : 'Hourly',
        SalaryCalculationMode.combined => isRu ? 'Оклад + час' : 'Combined',
        SalaryCalculationMode.customFormula => isRu ? 'Формула' : 'Formula',
      };

  IconData _advanceModeIcon(AdvanceCalculationMode mode) => switch (mode) {
    AdvanceCalculationMode.percent => Icons.percent_rounded,
    AdvanceCalculationMode.shiftsWorked => Icons.event_available_rounded,
    AdvanceCalculationMode.fixedAmount => Icons.payments_outlined,
    AdvanceCalculationMode.hourly => Icons.schedule_rounded,
  };

  String _advanceModeLabel(AdvanceCalculationMode mode, Strings strings) =>
      switch (mode) {
        AdvanceCalculationMode.percent => strings.modePercent,
        AdvanceCalculationMode.shiftsWorked => strings.modeShiftsWorked,
        AdvanceCalculationMode.fixedAmount => strings.modeFixedAmount,
        AdvanceCalculationMode.hourly => strings.modeHourly,
      };

  IconData _payoutCycleIcon(PayoutCycle cycle) => switch (cycle) {
    PayoutCycle.twiceMonthly => Icons.calendar_month_rounded,
    PayoutCycle.daily => Icons.today_rounded,
    PayoutCycle.weekly => Icons.view_week_rounded,
    PayoutCycle.biweekly => Icons.date_range_rounded,
    PayoutCycle.monthly => Icons.event_repeat_rounded,
  };

  String _formatEditableMinor(int minor) {
    if (minor <= 0) return '0';
    if (minor % 100 == 0) return (minor ~/ 100).toString();
    return (minor / 100.0).toStringAsFixed(2);
  }

  int? _parseNonNegativeMinor(String raw) {
    final normalized = raw.replaceAll(RegExp(r'\s+'), '').replaceAll(',', '.');
    if (normalized.isEmpty) return 0;
    final value = double.tryParse(normalized);
    if (value == null || !value.isFinite || value < 0) return null;
    return (value * 100).round();
  }

  double? _parseNonNegativeDouble(String raw) {
    final normalized = raw.replaceAll(RegExp(r'\s+'), '').replaceAll(',', '.');
    if (normalized.isEmpty) return 0.0;
    final value = double.tryParse(normalized);
    if (value == null || !value.isFinite || value < 0) return null;
    return value;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncState = ref.watch(appControllerProvider);
    final style = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;

    return asyncState.when(
      loading: () => const SizedBox(
        height: 200,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (err, _) => SizedBox(
        height: 200,
        child: Center(child: Text(err.toString())),
      ),
      data: (state) {
        final isRu = state.settings.language == AppLanguage.russian;
        final strings = Strings(state.settings.language);
        final currency = state.settings.currency;
        final activeId = state.settings.activeWorkplaceId;
        final workplaces = state.workplaces;
        final maxHeight = MediaQuery.sizeOf(context).height * 0.86;

        return Container(
          constraints: BoxConstraints(maxHeight: maxHeight),
          decoration: BoxDecoration(
            color: style.surfaceOverlay,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(style.outerRadius),
            ),
            border: style.borderWidth > 0 && style.borderColor.a > 0
                ? Border.all(
                    color: style.borderColor,
                    width: style.borderWidth,
                  )
                : null,
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.all(style.cardPadding),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.storefront_rounded,
                        size: 22,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isRu ? 'Места работы' : 'Workplaces',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: style.headingWeight),
                        ),
                      ),
                      IconButton(
                        tooltip: isRu ? 'Закрыть' : 'Close',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  SizedBox(height: style.elementGap),
                  CraftCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    borderColorOverride: activeId == null
                        ? scheme.primary
                        : null,
                    onTap: () {
                      ref
                          .read(appControllerProvider.notifier)
                          .setActiveWorkplace(null);
                      Navigator.pop(context);
                    },
                    child: Row(
                      children: [
                        Icon(
                          activeId == null
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          size: 20,
                          color: activeId == null
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            isRu
                                ? 'Основной профиль (все места)'
                                : 'Default profile (all workplaces)',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (workplaces.isNotEmpty) ...[
                    SizedBox(height: style.elementGap),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: workplaces.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final wp = workplaces[index];
                          final isSelected = wp.id == activeId;
                          return CraftCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            borderColorOverride: isSelected
                                ? scheme.primary
                                : null,
                            onTap: wp.archived
                                ? null
                                : () {
                                    ref
                                        .read(appControllerProvider.notifier)
                                        .setActiveWorkplace(wp.id);
                                    Navigator.pop(context);
                                  },
                            child: Row(
                              children: [
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: Color(wp.colorValue),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        wp.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyLarge
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                              color: wp.archived
                                                  ? scheme.onSurfaceVariant
                                                  : scheme.onSurface,
                                            ),
                                      ),
                                      Text(
                                        _workplaceSubtitle(
                                          wp,
                                          currency,
                                          isRu,
                                          strings,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (wp.archived)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: CraftPill(
                                      label: isRu ? 'Архив' : 'Archived',
                                      color: scheme.surfaceContainerHighest,
                                      foregroundColor: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                IconButton(
                                  tooltip: wp.archived
                                      ? (isRu ? 'Восстановить' : 'Restore')
                                      : (isRu ? 'В архив' : 'Archive'),
                                  icon: Icon(
                                    wp.archived
                                        ? Icons.unarchive_outlined
                                        : Icons.archive_outlined,
                                    size: 20,
                                  ),
                                  onPressed: () async {
                                    final controller = ref.read(
                                      appControllerProvider.notifier,
                                    );
                                    final nextArchived = !wp.archived;
                                    final saved = await controller
                                        .saveWorkplace(
                                          id: wp.id,
                                          name: wp.name,
                                          colorValue: wp.colorValue,
                                          schedule: wp.schedule,
                                          payment: wp.payment,
                                          archived: nextArchived,
                                        );
                                    if (!saved) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              strings.saveFailedError,
                                            ),
                                          ),
                                        );
                                      }
                                      return;
                                    }
                                    if (nextArchived && wp.id == activeId) {
                                      await controller.setActiveWorkplace(null);
                                    }
                                  },
                                ),
                                IconButton(
                                  tooltip: isRu ? 'Редактировать' : 'Edit',
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 20,
                                  ),
                                  onPressed: () => _openWorkplaceEditor(
                                    context,
                                    ref,
                                    state: state,
                                    existing: wp,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                  SizedBox(height: style.sectionGap),
                  CraftButton(
                    label: isRu ? 'Добавить место работы' : 'Add workplace',
                    icon: Icons.add_rounded,
                    expand: true,
                    onPressed: () =>
                        _openWorkplaceEditor(context, ref, state: state),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _workplaceSubtitle(
    Workplace wp,
    Currency currency,
    bool isRu,
    Strings strings,
  ) {
    final schedLabel = switch (wp.schedule.type) {
      ScheduleType.customCycle => strings.customCyclePattern(
        wp.schedule.customWorkDays,
        wp.schedule.customRestDays,
      ),
      ScheduleType.threeThree ||
      ScheduleType.twoTwo ||
      ScheduleType.fiveTwo ||
      ScheduleType.weekdays ||
      ScheduleType.oneTwo ||
      ScheduleType.oneThree ||
      ScheduleType.twoTwoThree ||
      ScheduleType.fourTwo ||
      ScheduleType.manual => strings.scheduleTypeName(wp.schedule.type),
    };

    final dailyStr = formatMoneyMinor(
      wp.payment.dailyRateMinor,
      currency: currency,
      isRussian: isRu,
    );
    final hourlyStr =
        '${formatMoneyMinor(wp.payment.hourlyRateMinor, currency: currency, isRussian: isRu)}/${isRu ? 'ч' : 'h'}';

    final rateStr = switch (wp.payment.salaryMode) {
      SalaryCalculationMode.daily => dailyStr,
      SalaryCalculationMode.hourly => hourlyStr,
      SalaryCalculationMode.combined => '$dailyStr + $hourlyStr',
      SalaryCalculationMode.customFormula =>
        (wp.payment.customFormula?.trim().isNotEmpty ?? false)
            ? (isRu ? 'Своя формула' : 'Custom formula')
            : dailyStr,
    };

    final cycleShort = switch (wp.payment.payoutCycle) {
      PayoutCycle.twiceMonthly => null,
      PayoutCycle.daily ||
      PayoutCycle.weekly ||
      PayoutCycle.biweekly ||
      PayoutCycle.monthly => strings.payoutCycleName(wp.payment.payoutCycle),
    };

    return cycleShort == null
        ? '$schedLabel · $rateStr'
        : '$schedLabel · $rateStr · $cycleShort';
  }

  Future<void> _openWorkplaceEditor(
    BuildContext context,
    WidgetRef ref, {
    required AppState state,
    Workplace? existing,
  }) async {
    final isRu = state.settings.language == AppLanguage.russian;
    final strings = Strings(state.settings.language);
    final currency = state.settings.currency;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final basePayment = existing?.payment ?? state.payment;
    final baseSchedule = existing?.schedule ?? state.schedule;
    final dailyCtrl = TextEditingController(
      text: _formatEditableMinor(basePayment.dailyRateMinor),
    );
    final hourlyCtrl = TextEditingController(
      text: _formatEditableMinor(basePayment.hourlyRateMinor),
    );
    final percentCtrl = TextEditingController(
      text: basePayment.revenuePercent.toStringAsFixed(1),
    );
    final fixedAdvanceCtrl = TextEditingController(
      text: _formatEditableMinor(basePayment.fixedAdvanceMinor),
    );
    final advancePercentCtrl = TextEditingController(
      text: basePayment.advancePercent.toString(),
    );
    final formulaCtrl = TextEditingController(
      text: basePayment.customFormula ?? '',
    );

    int colorValue =
        existing?.colorValue ??
        _workplacePalette[state.workplaces.length % _workplacePalette.length];
    ScheduleType scheduleType = baseSchedule.type;
    Set<int> weekdays = Set<int>.from(baseSchedule.weekdays);
    int customWorkDays = baseSchedule.customWorkDays;
    int customRestDays = baseSchedule.customRestDays;
    SalaryCalculationMode salaryMode = basePayment.salaryMode;
    AdvanceCalculationMode advanceMode = basePayment.advanceMode;
    PayoutCycle payoutCycle = basePayment.payoutCycle;
    bool shiftWeekendPayout = basePayment.shiftWeekendPayout;
    bool archived = existing?.archived ?? false;
    const formulaEngine = FormulaEngine();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (editorCtx) {
        final style = StyleSpec.of(editorCtx);
        final scheme = Theme.of(editorCtx).colorScheme;
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
            final formulaValidation = formulaEngine.validate(formulaCtrl.text);

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.92,
              ),
              decoration: BoxDecoration(
                color: style.surfaceOverlay,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(style.outerRadius),
                ),
                border: style.borderWidth > 0 && style.borderColor.a > 0
                    ? Border.all(
                        color: style.borderColor,
                        width: style.borderWidth,
                      )
                    : null,
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    style.cardPadding,
                    style.cardPadding,
                    style.cardPadding,
                    style.cardPadding + bottomInset,
                  ),
                  child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            existing == null
                                ? (isRu ? 'Новое место' : 'New workplace')
                                : (isRu ? 'Редактировать' : 'Edit workplace'),
                            style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                              fontWeight: style.headingWeight,
                            ),
                          ),
                        ),
                        if (existing != null)
                          IconButton(
                            tooltip: isRu ? 'Удалить' : 'Delete',
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              color: scheme.error,
                            ),
                            onPressed: () async {
                              final confirmed = await showDialog<bool>(
                                context: ctx,
                                builder: (dCtx) => AlertDialog(
                                  title: Text(
                                    isRu
                                        ? 'Удалить место работы?'
                                        : 'Delete workplace?',
                                  ),
                                  content: Text(existing.name),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dCtx, false),
                                      child: Text(isRu ? 'Отмена' : 'Cancel'),
                                    ),
                                    FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(dCtx, true),
                                      child: Text(isRu ? 'Удалить' : 'Delete'),
                                    ),
                                  ],
                                ),
                              );
                              if (confirmed == true) {
                                if (!ctx.mounted) return;
                                final deleted = await ref
                                    .read(appControllerProvider.notifier)
                                    .deleteWorkplace(existing.id);
                                if (!ctx.mounted) return;
                                if (!deleted) {
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    SnackBar(
                                      content: Text(strings.saveFailedError),
                                    ),
                                  );
                                  return;
                                }
                                Navigator.pop(ctx);
                              }
                            },
                          ),
                        IconButton(
                          tooltip: isRu ? 'Закрыть' : 'Close',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    SizedBox(height: style.elementGap),
                    TextField(
                      controller: nameCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: isRu ? 'Название' : 'Name',
                        hintText: isRu
                            ? 'Кофейня, Бар, Офис...'
                            : 'Cafe, Office...',
                        prefixIcon: const Icon(Icons.storefront_rounded),
                      ),
                    ),
                    SizedBox(height: style.elementGap),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final c in _workplacePalette)
                          TactilePressable(
                            onTap: () => setModalState(() => colorValue = c),
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: Color(c),
                                shape: BoxShape.circle,
                                border: colorValue == c
                                    ? Border.all(
                                        color: scheme.onSurface,
                                        width: 2.5,
                                      )
                                    : null,
                              ),
                              child: colorValue == c
                                  ? Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                      color:
                                          ThemeData.estimateBrightnessForColor(
                                                    Color(c),
                                                  ) ==
                                                  Brightness.dark
                                              ? Colors.white
                                              : Colors.black,
                                    )
                                  : null,
                            ),
                          ),
                      ],
                    ),
                    SizedBox(height: style.elementGap),
                    CraftCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      onTap: () async {
                        final picked =
                            await showCraftSelectorSheet<ScheduleType>(
                              context: ctx,
                              title: isRu ? 'График работы' : 'Work schedule',
                              items: [
                                for (final t in ScheduleType.values)
                                  CraftOptionItem<ScheduleType>(
                                    value: t,
                                    title: strings.scheduleTypeName(t),
                                    subtitle: strings.scheduleTypeDescription(t),
                                    icon: _scheduleIcon(t),
                                  ),
                              ],
                              selectedValue: scheduleType,
                              isRussian: isRu,
                            );
                        if (!ctx.mounted || picked == null) return;
                        setModalState(() => scheduleType = picked);
                      },
                      child: Row(
                        children: [
                          Icon(
                            _scheduleIcon(scheduleType),
                            size: 20,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isRu ? 'График' : 'Schedule',
                                  style: Theme.of(ctx).textTheme.labelSmall
                                      ?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                ),
                                Text(
                                  scheduleType == ScheduleType.customCycle
                                      ? '${strings.scheduleTypeName(scheduleType)} (${strings.customCyclePattern(customWorkDays, customRestDays)})'
                                      : strings.scheduleTypeName(scheduleType),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(ctx).textTheme.titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.unfold_more_rounded,
                            size: 18,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                    if (scheduleType == ScheduleType.weekdays) ...[
                      SizedBox(height: style.elementGap),
                      CraftDayMatrixSelector(
                        selectedWeekdays: weekdays,
                        isRussian: isRu,
                        onChanged: (next) =>
                            setModalState(() => weekdays = next),
                      ),
                    ],
                    if (scheduleType == ScheduleType.customCycle) ...[
                      SizedBox(height: style.elementGap),
                      Row(
                        children: [
                          Expanded(
                            child: _DayCounterTile(
                              label: strings.customWorkDaysLabel,
                              value: customWorkDays,
                              onDecrement: customWorkDays > 1
                                  ? () => setModalState(() => customWorkDays--)
                                  : null,
                              onIncrement: customWorkDays < 365
                                  ? () => setModalState(() => customWorkDays++)
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _DayCounterTile(
                              label: strings.customRestDaysLabel,
                              value: customRestDays,
                              onDecrement: customRestDays > 1
                                  ? () => setModalState(() => customRestDays--)
                                  : null,
                              onIncrement: customRestDays < 365
                                  ? () => setModalState(() => customRestDays++)
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ],
                    SizedBox(height: style.elementGap),
                    Text(
                      strings.salaryModeLabel,
                      style: Theme.of(ctx).textTheme.labelLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    CraftInlineSelectorGrid<SalaryCalculationMode>(
                      columns: 2,
                      compact: true,
                      selectedValue: salaryMode,
                      items: [
                        for (final mode in SalaryCalculationMode.values)
                          CraftOptionItem<SalaryCalculationMode>(
                            value: mode,
                            title: _salaryModeShort(mode, isRu),
                            icon: _salaryModeIcon(mode),
                          ),
                      ],
                      onChanged: (mode) =>
                          setModalState(() => salaryMode = mode),
                    ),
                    SizedBox(height: style.elementGap),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: dailyCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: const TextStyle(
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                            decoration: InputDecoration(
                              labelText: isRu
                                  ? 'Выход (${currency.symbol})'
                                  : 'Daily (${currency.symbol})',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: hourlyCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: const TextStyle(
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                            decoration: InputDecoration(
                              labelText: isRu
                                  ? 'Час (${currency.symbol})'
                                  : 'Hourly (${currency.symbol})',
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: style.elementGap),
                    TextField(
                      controller: percentCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                      decoration: InputDecoration(
                        labelText: isRu ? '% с выручки' : 'Revenue %',
                        prefixIcon: const Icon(Icons.percent_rounded),
                      ),
                    ),
                    if (salaryMode == SalaryCalculationMode.customFormula) ...[
                      SizedBox(height: style.elementGap),
                      TextField(
                        controller: formulaCtrl,
                        minLines: 2,
                        maxLines: 3,
                        onChanged: (_) => setModalState(() {}),
                        style: const TextStyle(
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        decoration: InputDecoration(
                          labelText: strings.formulaExpressionLabel,
                          hintText: strings.formulaExpressionHint,
                          prefixIcon: const Icon(Icons.functions_rounded),
                          suffixIcon: IconButton(
                            tooltip: strings.formulaPresetsLabel,
                            icon: const Icon(Icons.auto_awesome_outlined),
                            onPressed: () async {
                              final preset =
                                  await showCraftSelectorSheet<FormulaPreset>(
                                    context: ctx,
                                    title: strings.formulaPresetsLabel,
                                    items: [
                                      for (final p in FormulaEngine.presets)
                                        CraftOptionItem<FormulaPreset>(
                                          value: p,
                                          title: isRu ? p.nameRu : p.nameEn,
                                          subtitle: isRu
                                              ? p.descriptionRu
                                              : p.descriptionEn,
                                          icon: Icons.functions_rounded,
                                        ),
                                    ],
                                    isRussian: isRu,
                                  );
                              if (!ctx.mounted || preset == null) return;
                              formulaCtrl.text = preset.formula;
                              setModalState(() {});
                            },
                          ),
                        ),
                      ),
                      if (formulaCtrl.text.trim().isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          formulaValidation.isValid
                              ? strings.formulaValidStatus
                              : '${strings.formulaErrorPrefix}: ${(isRu ? formulaValidation.errorRu : formulaValidation.errorEn) ?? ''}',
                          style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                            color: formulaValidation.isValid
                                ? scheme.primary
                                : scheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                    SizedBox(height: style.elementGap),
                    CraftCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      onTap: () async {
                        final picked = await showCraftSelectorSheet<PayoutCycle>(
                          context: ctx,
                          title: strings.payoutCycleLabel,
                          items: [
                            for (final c in PayoutCycle.values)
                              CraftOptionItem<PayoutCycle>(
                                value: c,
                                title: strings.payoutCycleName(c),
                                subtitle: strings.payoutCycleDescription(c),
                                icon: _payoutCycleIcon(c),
                              ),
                          ],
                          selectedValue: payoutCycle,
                          isRussian: isRu,
                        );
                        if (!ctx.mounted || picked == null) return;
                        setModalState(() => payoutCycle = picked);
                      },
                      child: Row(
                        children: [
                          Icon(
                            _payoutCycleIcon(payoutCycle),
                            size: 20,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  strings.payoutCycleLabel,
                                  style: Theme.of(ctx).textTheme.labelSmall
                                      ?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                ),
                                Text(
                                  strings.payoutCycleName(payoutCycle),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(ctx).textTheme.titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.unfold_more_rounded,
                            size: 18,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                    if (payoutCycle == PayoutCycle.twiceMonthly) ...[
                      SizedBox(height: style.elementGap),
                      Text(
                        strings.advanceModeLabel,
                        style: Theme.of(ctx).textTheme.labelLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      CraftInlineSelectorGrid<AdvanceCalculationMode>(
                        columns: 2,
                        compact: true,
                        selectedValue: advanceMode,
                        items: [
                          for (final m in AdvanceCalculationMode.values)
                            CraftOptionItem<AdvanceCalculationMode>(
                              value: m,
                              title: _advanceModeLabel(m, strings),
                              icon: _advanceModeIcon(m),
                            ),
                        ],
                        onChanged: (m) =>
                            setModalState(() => advanceMode = m),
                      ),
                      if (advanceMode == AdvanceCalculationMode.percent) ...[
                        SizedBox(height: style.elementGap),
                        TextField(
                          controller: advancePercentCtrl,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                          decoration: InputDecoration(
                            labelText: isRu
                                ? 'Процент аванса (%)'
                                : 'Advance percentage (%)',
                            prefixIcon: const Icon(Icons.percent_rounded),
                          ),
                        ),
                      ],
                      if (advanceMode ==
                          AdvanceCalculationMode.fixedAmount) ...[
                        SizedBox(height: style.elementGap),
                        TextField(
                          controller: fixedAdvanceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          style: const TextStyle(
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                          decoration: InputDecoration(
                            labelText: isRu
                                ? 'Фикс. аванс (${currency.symbol})'
                                : 'Fixed advance (${currency.symbol})',
                            prefixIcon: const Icon(Icons.payments_outlined),
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 8),
                    Material(
                      type: MaterialType.transparency,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(strings.shiftWeekendPayoutLabel),
                            subtitle: Text(strings.shiftWeekendPayoutSubtitle),
                            value: shiftWeekendPayout,
                            onChanged: (v) =>
                                setModalState(() => shiftWeekendPayout = v),
                          ),
                          if (existing != null)
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(isRu ? 'В архиве' : 'Archived'),
                              value: archived,
                              onChanged: (v) =>
                                  setModalState(() => archived = v),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(height: style.sectionGap),
                    CraftButton(
                      label: isRu ? 'Сохранить' : 'Save',
                      icon: Icons.check_rounded,
                      expand: true,
                      onPressed: () async {
                        final name = nameCtrl.text.trim();
                        if (name.isEmpty) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                              content: Text(
                                isRu
                                    ? 'Введите название места работы'
                                    : 'Enter workplace name',
                              ),
                            ),
                          );
                          return;
                        }
                        if (scheduleType == ScheduleType.weekdays &&
                            weekdays.isEmpty) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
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
                        if (salaryMode == SalaryCalculationMode.customFormula &&
                            formulaCtrl.text.trim().isNotEmpty &&
                            !formulaEngine
                                .validate(formulaCtrl.text)
                                .isValid) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                              content: Text(
                                isRu
                                    ? 'Исправьте ошибку в формуле перед сохранением'
                                    : 'Fix the formula error before saving',
                              ),
                            ),
                          );
                          return;
                        }
                        final dailyMinor = _parseNonNegativeMinor(
                          dailyCtrl.text,
                        );
                        final hourlyMinor = _parseNonNegativeMinor(
                          hourlyCtrl.text,
                        );
                        final fixedAdvanceMinor = _parseNonNegativeMinor(
                          fixedAdvanceCtrl.text,
                        );
                        final percent = _parseNonNegativeDouble(
                          percentCtrl.text,
                        );
                        final advPctRaw = advancePercentCtrl.text.replaceAll(
                          RegExp(r'\s+'),
                          '',
                        );
                        final parsedAdvPct = advPctRaw.isEmpty
                            ? 0
                            : int.tryParse(advPctRaw);

                        if (dailyMinor == null ||
                            hourlyMinor == null ||
                            fixedAdvanceMinor == null ||
                            percent == null ||
                            percent > 100 ||
                            parsedAdvPct == null ||
                            parsedAdvPct < 0 ||
                            parsedAdvPct > 100) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                              content: Text(
                                isRu
                                    ? 'Проверьте числовые значения: ставки и проценты не могут быть отрицательными'
                                    : 'Check numeric values: rates and percents cannot be negative',
                              ),
                            ),
                          );
                          return;
                        }
                        final rawFormula = formulaCtrl.text.trim();
                        final controller = ref.read(
                          appControllerProvider.notifier,
                        );

                        final saved = await controller.saveWorkplace(
                          id: existing?.id,
                          name: name,
                          colorValue: colorValue,
                          schedule: baseSchedule.copyWith(
                            type: scheduleType,
                            weekdays: weekdays,
                            customWorkDays: customWorkDays,
                            customRestDays: customRestDays,
                          ),
                          payment: basePayment.copyWith(
                            dailyRateMinor: dailyMinor,
                            hourlyRateMinor: hourlyMinor,
                            revenuePercent: percent.clamp(0, 100),
                            salaryMode: salaryMode,
                            customFormula: rawFormula.isEmpty
                                ? null
                                : rawFormula,
                            clearCustomFormula: rawFormula.isEmpty,
                            advanceMode: advanceMode,
                            advancePercent: parsedAdvPct,
                            fixedAdvanceMinor: fixedAdvanceMinor,
                            payoutCycle: payoutCycle,
                            shiftWeekendPayout: shiftWeekendPayout,
                          ),
                          archived: archived,
                        );
                        if (!ctx.mounted) return;
                        if (!saved) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text(strings.saveFailedError)),
                          );
                          return;
                        }
                        if (archived &&
                            existing != null &&
                            state.settings.activeWorkplaceId == existing.id) {
                          await controller.setActiveWorkplace(null);
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                    ),
                  ],
                ),
              ),
              ),
            );
          },
        );
      },
    );

    nameCtrl.dispose();
    dailyCtrl.dispose();
    hourlyCtrl.dispose();
    percentCtrl.dispose();
    fixedAdvanceCtrl.dispose();
    advancePercentCtrl.dispose();
    formulaCtrl.dispose();
  }
}

class _DayCounterTile extends StatelessWidget {
  const _DayCounterTile({
    required this.label,
    required this.value,
    required this.onDecrement,
    required this.onIncrement,
  });

  final String label;
  final int value;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CraftCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove_rounded, size: 18),
                onPressed: onDecrement,
              ),
              Text(
                '$value',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add_rounded, size: 18),
                onPressed: onIncrement,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
