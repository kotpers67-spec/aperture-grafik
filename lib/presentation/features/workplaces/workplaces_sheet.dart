import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../application/app_controller.dart';
import '../../../core/motion/tactile_physics.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/models.dart';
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
                border: style.borderWidth > 0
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
          border: style.borderWidth > 0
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
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => const _WorkplacesSheetBody(),
  );
}

class _WorkplacesSheetBody extends ConsumerWidget {
  const _WorkplacesSheetBody();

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
        final activeId = state.settings.activeWorkplaceId;
        final workplaces = state.workplaces;
        final maxHeight = MediaQuery.sizeOf(context).height * 0.82;

        return Container(
          constraints: BoxConstraints(maxHeight: maxHeight),
          decoration: BoxDecoration(
            color: style.surfaceOverlay,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(style.outerRadius),
            ),
            border: style.borderWidth > 0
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
                            maxLines: 1,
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
                                        _workplaceSubtitle(wp, isRu),
                                        maxLines: 1,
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
                                  onPressed: () {
                                    ref
                                        .read(appControllerProvider.notifier)
                                        .saveWorkplace(
                                          id: wp.id,
                                          name: wp.name,
                                          colorValue: wp.colorValue,
                                          schedule: wp.schedule,
                                          payment: wp.payment,
                                          archived: !wp.archived,
                                        );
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

  String _workplaceSubtitle(Workplace wp, bool isRu) {
    final schedLabel = switch (wp.schedule.type) {
      ScheduleType.twoTwo => '2/2',
      ScheduleType.threeThree => '3/3',
      ScheduleType.fiveTwo => '5/2',
      ScheduleType.weekdays => isRu ? 'По дням' : 'Weekdays',
    };
    final rate = (wp.payment.dailyRateMinor / 100).round();
    final hourly = (wp.payment.hourlyRateMinor / 100).round();
    final rateStr = wp.payment.salaryMode == SalaryCalculationMode.hourly
        ? '$hourly ₽/${isRu ? 'ч' : 'h'}'
        : '$rate ₽';
    return '$schedLabel • $rateStr';
  }

  Future<void> _openWorkplaceEditor(
    BuildContext context,
    WidgetRef ref, {
    required AppState state,
    Workplace? existing,
  }) async {
    final isRu = state.settings.language == AppLanguage.russian;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final basePayment = existing?.payment ?? state.payment;
    final baseSchedule = existing?.schedule ?? state.schedule;
    final dailyCtrl = TextEditingController(
      text: (basePayment.dailyRateMinor / 100).round().toString(),
    );
    final hourlyCtrl = TextEditingController(
      text: (basePayment.hourlyRateMinor / 100).round().toString(),
    );
    final percentCtrl = TextEditingController(
      text: basePayment.revenuePercent.toStringAsFixed(1),
    );
    int colorValue =
        existing?.colorValue ??
        _workplacePalette[state.workplaces.length % _workplacePalette.length];
    ScheduleType scheduleType = baseSchedule.type;
    bool archived = existing?.archived ?? false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (editorCtx) {
        final style = StyleSpec.of(editorCtx);
        final scheme = Theme.of(editorCtx).colorScheme;
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
            return Container(
              decoration: BoxDecoration(
                color: style.surfaceOverlay,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(style.outerRadius),
                ),
                border: style.borderWidth > 0
                    ? Border.all(
                        color: style.borderColor,
                        width: style.borderWidth,
                      )
                    : null,
              ),
              padding: EdgeInsets.fromLTRB(
                style.cardPadding,
                style.cardPadding,
                style.cardPadding,
                style.cardPadding + bottomInset,
              ),
              child: SingleChildScrollView(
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
                                await ref
                                    .read(appControllerProvider.notifier)
                                    .deleteWorkplace(existing.id);
                                if (ctx.mounted) Navigator.pop(ctx);
                              }
                            },
                          ),
                      ],
                    ),
                    SizedBox(height: style.elementGap),
                    TextField(
                      controller: nameCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: isRu ? 'Название' : 'Name',
                        hintText: isRu ? 'Кофейня, Бар, Офис...' : 'Cafe, Office...',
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
                                  ? const Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                      ],
                    ),
                    SizedBox(height: style.elementGap),
                    DropdownButtonFormField<ScheduleType>(
                      initialValue: scheduleType,
                      decoration: InputDecoration(
                        labelText: isRu ? 'График' : 'Schedule',
                        prefixIcon: const Icon(Icons.calendar_view_week_rounded),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: ScheduleType.twoTwo,
                          child: Text('2/2'),
                        ),
                        const DropdownMenuItem(
                          value: ScheduleType.threeThree,
                          child: Text('3/3'),
                        ),
                        const DropdownMenuItem(
                          value: ScheduleType.fiveTwo,
                          child: Text('5/2'),
                        ),
                        DropdownMenuItem(
                          value: ScheduleType.weekdays,
                          child: Text(isRu ? 'По дням недели' : 'Weekdays'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setModalState(() => scheduleType = v);
                      },
                    ),
                    SizedBox(height: style.elementGap),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: dailyCtrl,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                            decoration: InputDecoration(
                              labelText: isRu ? 'Выход (₽)' : 'Daily (₽)',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: hourlyCtrl,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                            decoration: InputDecoration(
                              labelText: isRu ? 'Час (₽)' : 'Hourly (₽)',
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
                    if (existing != null) ...[
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(isRu ? 'В архиве' : 'Archived'),
                        value: archived,
                        onChanged: (v) => setModalState(() => archived = v),
                      ),
                    ],
                    SizedBox(height: style.sectionGap),
                    CraftButton(
                      label: isRu ? 'Сохранить' : 'Save',
                      icon: Icons.check_rounded,
                      expand: true,
                      onPressed: () async {
                        final name = nameCtrl.text.trim();
                        if (name.isEmpty) return;
                        final daily =
                            int.tryParse(
                              dailyCtrl.text.replaceAll(RegExp(r'\s+'), ''),
                            ) ??
                            0;
                        final hourly =
                            int.tryParse(
                              hourlyCtrl.text.replaceAll(RegExp(r'\s+'), ''),
                            ) ??
                            0;
                        final percent =
                            double.tryParse(
                              percentCtrl.text.replaceAll(',', '.'),
                            ) ??
                            basePayment.revenuePercent;
                        await ref
                            .read(appControllerProvider.notifier)
                            .saveWorkplace(
                              id: existing?.id,
                              name: name,
                              colorValue: colorValue,
                              schedule: baseSchedule.copyWith(type: scheduleType),
                              payment: basePayment.copyWith(
                                dailyRateMinor: daily * 100,
                                hourlyRateMinor: hourly * 100,
                                revenuePercent: percent.clamp(0, 100),
                              ),
                              archived: archived,
                            );
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                    ),
                  ],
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
  }
}
