import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../application/app_controller.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/models.dart';
import '../../../domain/schedule_service.dart';
import '../../../shared/widgets/craft_selectors.dart';
import '../../../shared/widgets/craft_surface.dart';
import '../../shared/app_ui_helpers.dart';
import '../shifts/shift_editor.dart';
import '../simulator/what_if_simulator_sheet.dart';
import '../sync/aqsi_sync_sheet.dart';
import '../workplaces/workplaces_sheet.dart';
import 'schedule_share_sheet.dart';

class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({required this.data, super.key});
  final AppState data;

  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  late DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  int _monthDirection = 1;
  String _searchQuery = '';
  Set<ShiftKind> _filterKinds = <ShiftKind>{};
  bool _bulkMode = false;
  final Set<DateTime> _selectedBulkDays = <DateTime>{};

  Future<void> _openDayActions(
    BuildContext context,
    AppState data,
    DateTime date,
    bool planned,
    List<Shift> dayShifts,
  ) async {
    if (dayShifts.isEmpty) {
      await showShiftEditor(
        context,
        data: data,
        date: date,
        kind: planned ? ShiftKind.scheduled : ShiftKind.extra,
      );
      return;
    }
    if (dayShifts.length == 1) {
      final strings = Strings(data.settings.language);
      final single = dayShifts.first;
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (ctx) => Container(
          decoration: BoxDecoration(
            color: StyleSpec.of(ctx).surfaceOverlay,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(StyleSpec.of(ctx).outerRadius),
            ),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.all(StyleSpec.of(ctx).cardPadding),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    DateFormat.yMMMMd(
                      strings.isRu ? 'ru_RU' : 'en_US',
                    ).format(date),
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  HistoryRow(
                    shift: single,
                    data: data,
                    onTap: () {
                      Navigator.pop(ctx);
                      showShiftEditor(
                        context,
                        data: data,
                        date: date,
                        kind: single.kind,
                        existing: single,
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  CraftButton(
                    secondary: true,
                    expand: true,
                    icon: Icons.add_rounded,
                    label: strings.addAnotherShift,
                    onPressed: () {
                      Navigator.pop(ctx);
                      showShiftEditor(
                        context,
                        data: data,
                        date: date,
                        kind: ShiftKind.extra,
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      return;
    }
    final strings = Strings(data.settings.language);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: StyleSpec.of(ctx).surfaceOverlay,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(StyleSpec.of(ctx).outerRadius),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.all(StyleSpec.of(ctx).cardPadding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${strings.splitShiftsDayTitle} · ${DateFormat.MMMd(strings.isRu ? 'ru_RU' : 'en_US').format(date)}',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                for (final s in dayShifts) ...[
                  HistoryRow(
                    shift: s,
                    data: data,
                    onTap: () {
                      Navigator.pop(ctx);
                      showShiftEditor(
                        context,
                        data: data,
                        date: date,
                        kind: s.kind,
                        existing: s,
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                ],
                CraftButton(
                  secondary: true,
                  expand: true,
                  icon: Icons.add_rounded,
                  label: strings.addAnotherShift,
                  onPressed: () {
                    Navigator.pop(ctx);
                    showShiftEditor(
                      context,
                      data: data,
                      date: date,
                      kind: ShiftKind.extra,
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _applyBulkKind(AppState data, Schedule activeSchedule) async {
    if (_selectedBulkDays.isEmpty) return;
    final strings = Strings(data.settings.language);
    final selectedKind = await showCraftSelectorSheet<ShiftKind>(
      context: context,
      title: strings.bulkApplyAction,
      subtitle: strings.bulkSelectedCount(_selectedBulkDays.length),
      items: [
        for (final k in ShiftKind.values)
          CraftOptionItem<ShiftKind>(
            value: k,
            title: strings.shiftKindName(k),
            icon: k.isWorking ? Icons.work_outline_rounded : Icons.event_busy_outlined,
          ),
      ],
    );
    if (selectedKind == null || !mounted) return;
    final now = DateTime.now();
    const scheduleService = ScheduleService();
    const finance = FinanceService();
    final activeWpId = data.settings.featureModules.multiWorkplaceEnabled
        ? data.settings.activeWorkplaceId
        : null;
    final payment = finance.paymentForWorkplace(data, activeWpId);
    final batch = <Shift>[];
    for (final day in _selectedBulkDays) {
      final existingDayShift = data.shifts.where((s) {
        if (!sameDay(s.date, day)) return false;
        if (activeWpId != null && s.workplaceId != activeWpId) return false;
        return s.origin == DataOrigin.offline;
      }).firstOrNull;
      final start = existingDayShift?.actualStart ??
          scheduleService.startAt(activeSchedule, day);
      final end = existingDayShift?.actualEnd ??
          scheduleService.endAt(activeSchedule, day);
      final breakMins = existingDayShift?.breakMinutes ?? 0;
      final shiftEnd = end.isBefore(start) ? end.add(const Duration(days: 1)) : end;
      final netMins = shiftEnd.difference(start).inMinutes - breakMins;
      final hrs = selectedKind.isWorking
          ? (netMins < 0 ? 0.0 : netMins / 60.0).clamp(0.0, 24.0)
          : 0.0;
      final revMinor = selectedKind.isWorking && payment.trackRevenue
          ? (existingDayShift?.revenueMinor ?? 0)
          : 0;
      final earn = finance.earnings(
        revenueMinor: revMinor,
        payment: payment,
        kind: selectedKind,
        customRevenuePercent: existingDayShift?.customRevenuePercent,
        customDailyRateMinor: existingDayShift?.customDailyRateMinor,
        customHourlyRateMinor: existingDayShift?.customHourlyRateMinor,
        workedHours: hrs,
        tipsMinor: existingDayShift?.tipsMinor ?? 0,
        bonusMinor: existingDayShift?.bonusMinor ?? 0,
        penaltyMinor: existingDayShift?.penaltyMinor ?? 0,
        rateMultiplier: existingDayShift?.rateMultiplier,
        isNightShift: existingDayShift?.isNightShift ?? false,
        isHoliday: existingDayShift?.isHoliday ?? false,
      );
      batch.add(
        Shift(
          id: existingDayShift?.id ??
              'bulk-${day.year}-${day.month}-${day.day}-${now.microsecondsSinceEpoch}',
          date: DateTime(day.year, day.month, day.day),
          kind: selectedKind,
          actualStart: start,
          actualEnd: shiftEnd,
          colleagueIds: existingDayShift?.colleagueIds ?? const [],
          revenueMinor: revMinor,
          earningsMinor: earn,
          comment: existingDayShift?.comment ?? '',
          customRevenuePercent: existingDayShift?.customRevenuePercent,
          customDailyRateMinor: existingDayShift?.customDailyRateMinor,
          customHourlyRateMinor: existingDayShift?.customHourlyRateMinor,
          workplaceId: existingDayShift?.workplaceId ?? activeWpId,
          breakMinutes: breakMins,
          tipsMinor: existingDayShift?.tipsMinor ?? 0,
          bonusMinor: existingDayShift?.bonusMinor ?? 0,
          penaltyMinor: existingDayShift?.penaltyMinor ?? 0,
          rateMultiplier: existingDayShift?.rateMultiplier,
          isNightShift: existingDayShift?.isNightShift ?? false,
          isHoliday: existingDayShift?.isHoliday ?? false,
          createdAt: existingDayShift?.createdAt ?? now,
          updatedAt: now,
          origin: existingDayShift?.origin ?? DataOrigin.offline,
        ),
      );
    }
    final saved = await ref.read(appControllerProvider.notifier).bulkSaveShifts(batch);
    if (!mounted) return;
    if (saved) {
      setState(() {
        _bulkMode = false;
        _selectedBulkDays.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final strings = Strings(data.settings.language);
    final modules = data.settings.featureModules;
    final activeWorkplaceId = modules.multiWorkplaceEnabled
        ? data.settings.activeWorkplaceId
        : null;
    const finance = FinanceService();
    final activeSchedule = finance.scheduleForWorkplace(
      data,
      activeWorkplaceId,
    );
    final scopedShifts = finance.visibleShifts(
      data,
      workplaceId: activeWorkplaceId,
    );
    final hasOnlineContext =
        data.settings.onlineSyncEnabled ||
        data.settings.aqsiOriginUrl != null ||
        data.shifts.any((s) => s.origin == DataOrigin.online);
    final animateShifts =
        data.settings.shiftAnimationsEnabled &&
        !MediaQuery.of(context).disableAnimations;
    final schedule = const ScheduleService();
    final first = DateTime(month.year, month.month, 1);
    final leading = first.weekday - 1;
    final lastDay = DateTime(month.year, month.month + 1, 0).day;
    final days = List<Widget>.generate(leading + lastDay, (index) {
      if (index < leading) return const SizedBox.shrink();
      final date = DateTime(month.year, month.month, index - leading + 1);
      final dayShifts = scopedShifts
          .where((item) => sameDay(item.date, date))
          .toList();
      final shift = dayShifts.firstOrNull;
      final planned = schedule.isWorkDay(activeSchedule, date);
      final today = sameDay(date, DateTime.now());
      final isBulkSelected = _selectedBulkDays.any((d) => sameDay(d, date));
      return InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          if (_bulkMode) {
            setState(() {
              final existingDay = _selectedBulkDays
                  .where((d) => sameDay(d, date))
                  .firstOrNull;
              if (existingDay != null) {
                _selectedBulkDays.remove(existingDay);
              } else {
                _selectedBulkDays.add(date);
              }
            });
            return;
          }
          _openDayActions(context, data, date, planned, dayShifts);
        },
        child: AnimatedScale(
          duration: animateShifts
              ? const Duration(milliseconds: 260)
              : Duration.zero,
          scale: shift == null && !isBulkSelected ? 0.94 : 1,
          curve: Curves.easeOutBack,
          child: Center(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: animateShifts
                      ? const Duration(milliseconds: 280)
                      : Duration.zero,
                  curve: Curves.easeOutCubic,
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isBulkSelected
                        ? Theme.of(context).colorScheme.primary
                        : shift != null
                        ? Theme.of(context).colorScheme.primaryContainer
                        : planned
                        ? Theme.of(context).colorScheme.secondaryContainer
                        : null,
                    borderRadius: BorderRadius.circular(14),
                    border: today
                        ? Border.all(
                            color: Theme.of(context).colorScheme.primary,
                            width: 2,
                          )
                        : null,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${date.day}',
                      style: TextStyle(
                        color: isBulkSelected
                            ? Theme.of(context).colorScheme.onPrimary
                            : null,
                        fontWeight: shift != null || today || isBulkSelected
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                ),
                if (dayShifts.length > 1)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.tertiary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '×${dayShifts.length}',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: Theme.of(context).colorScheme.onTertiary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    });
    final history =
        scopedShifts
            .where((item) {
              if (item.date.year != month.year ||
                  item.date.month != month.month) {
                return false;
              }
              if (_filterKinds.isNotEmpty &&
                  !_filterKinds.contains(item.kind)) {
                return false;
              }
              if (_searchQuery.trim().isNotEmpty) {
                final q = _searchQuery.trim().toLowerCase();
                final matchComment = item.comment.toLowerCase().contains(q);
                final dayStr = '${item.date.day}';
                final paddedDay = dayStr.padLeft(2, '0');
                final matchDay = dayStr == q ||
                    paddedDay == q ||
                    dayStr.contains(q) ||
                    paddedDay.contains(q);
                final matchKind =
                    strings.shiftKindName(item.kind).toLowerCase().contains(q);
                final matchColleague = item.colleagueIds.any((cid) {
                  final name = data.colleagues
                          .where((c) => c.id == cid)
                          .firstOrNull
                          ?.name ??
                      '';
                  return name.toLowerCase().contains(q);
                });
                final matchWorkplace = item.workplaceId != null &&
                    (data.workplaces
                                .where((w) => w.id == item.workplaceId)
                                .firstOrNull
                                ?.name ??
                            '')
                        .toLowerCase()
                        .contains(q);
                final matchOrigin =
                    (item.origin == DataOrigin.online
                            ? strings.dataOriginOnline
                            : strings.dataOriginOffline)
                        .toLowerCase()
                        .contains(q);
                if (!matchComment &&
                    !matchDay &&
                    !matchKind &&
                    !matchColleague &&
                    !matchWorkplace &&
                    !matchOrigin) {
                  return false;
                }
              }
              return true;
            })
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    return PageScaffold(
      title: strings.calendar,
      actions: [
        IconButton(
          tooltip: strings.bulkSelectMode,
          onPressed: () => setState(() {
            _bulkMode = !_bulkMode;
            if (!_bulkMode) _selectedBulkDays.clear();
          }),
          icon: Icon(
            _bulkMode ? Icons.checklist_rtl_rounded : Icons.checklist_rounded,
          ),
        ),
        if (modules.simulatorEnabled)
          IconButton(
            tooltip: strings.simulatorTitle,
            onPressed: () =>
                showWhatIfSimulatorSheet(context, ref, initialMonth: month),
            icon: const Icon(Icons.science_outlined),
          ),
        if (modules.scheduleShareEnabled)
          IconButton(
            tooltip: strings.isRu ? 'Поделиться графиком' : 'Share schedule',
            onPressed: () =>
                showScheduleShareSheet(context, ref, month: month),
            icon: const Icon(Icons.ios_share_rounded),
          ),
        IconButton(
          onPressed: () => showShiftEditor(
            context,
            data: data,
            date: DateTime.now(),
            kind: ShiftKind.extra,
          ),
          icon: const Icon(Icons.add),
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        children: [
          if (modules.multiWorkplaceEnabled) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: WorkplaceSwitcherBar(
                workplaces: data.workplaces,
                activeWorkplaceId: data.settings.activeWorkplaceId,
                onSelected: (id) => ref
                    .read(appControllerProvider.notifier)
                    .setActiveWorkplace(id),
                onManage: () => showWorkplacesSheet(context, ref),
                isRussian: strings.isRu,
              ),
            ),
          ],
          if (hasOnlineContext)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ActionChip(
                  avatar: Icon(
                    Icons.cloud_done_outlined,
                    size: 16,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  label: Text(
                    switch (data.settings.dataVisibilityMode) {
                      DataVisibilityMode.combined => strings.dataVisibilityAll,
                      DataVisibilityMode.offlineOnly =>
                        strings.dataVisibilityOffline,
                      DataVisibilityMode.onlineOnly =>
                        strings.dataVisibilityOnline,
                    },
                  ),
                  onPressed: () => showAqsiSyncSheet(context, ref),
                ),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                onPressed: () => setState(() {
                  _monthDirection = -1;
                  month = DateTime(month.year, month.month - 1);
                }),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  DateFormat.yMMMM(
                    strings.isRu ? 'ru_RU' : 'en_US',
                  ).format(month),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                onPressed: () => setState(() {
                  _monthDirection = 1;
                  month = DateTime(month.year, month.month + 1);
                }),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children:
                (strings.isRu
                        ? ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс']
                        : ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'])
                    .map(
                      (item) => Expanded(
                        child: Center(
                          child: Text(
                            item,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ),
                      ),
                    )
                    .toList(),
          ),
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: animateShifts
                ? const Duration(milliseconds: 300)
                : Duration.zero,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position:
                    Tween<Offset>(
                      begin: Offset(_monthDirection * .08, 0),
                      end: Offset.zero,
                    ).animate(
                      CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutCubic,
                      ),
                    ),
                child: child,
              ),
            ),
            child: GridView.count(
              key: ValueKey('${month.year}-${month.month}'),
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 4,
              crossAxisSpacing: 0,
              children: days,
            ),
          ),
          const SizedBox(height: 14),
          if (_bulkMode) ...[
            CraftCard(
              elevated: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    strings.bulkSelectedCount(_selectedBulkDays.length),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () =>
                            setState(() => _selectedBulkDays.clear()),
                        child: Text(strings.bulkClearSelection),
                      ),
                      FilledButton(
                        onPressed: _selectedBulkDays.isEmpty
                            ? null
                            : () => _applyBulkKind(data, activeSchedule),
                        child: Text(strings.bulkApplyAction),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          CalendarLegend(isRussian: strings.isRu),
          const SizedBox(height: 28),
          Text(
            strings.isRu ? 'Завершённые смены' : 'Completed shifts',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (modules.advancedAnalyticsEnabled) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      hintText: strings.isRu
                          ? 'Поиск по числу или комментарию'
                          : 'Search by day or note',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                CraftButton(
                  secondary: _filterKinds.isEmpty,
                  icon: Icons.filter_list_rounded,
                  label: _filterKinds.isEmpty
                      ? (strings.isRu ? 'Фильтр' : 'Filter')
                      : '${_filterKinds.length}',
                  onPressed: () async {
                    final selected =
                        await showCraftMultiSelectorSheet<ShiftKind>(
                          context: context,
                          title: strings.isRu ? 'Типы смен' : 'Shift kinds',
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
                          initialSelected: _filterKinds,
                          applyLabel: strings.isRu ? 'Применить' : 'Apply',
                          clearLabel: strings.bulkClearSelection,
                        );
                    if (!mounted) return;
                    if (selected != null) {
                      setState(() => _filterKinds = selected);
                    }
                  },
                ),
              ],
            ),
            if (_filterKinds.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final k in _filterKinds)
                    InputChip(
                      label: Text(strings.shiftKindName(k)),
                      onDeleted: () => setState(() => _filterKinds.remove(k)),
                    ),
                ],
              ),
            ],
          ],
          const SizedBox(height: 10),
          if (history.isEmpty)
            EmptyCard(
              text: strings.isRu
                  ? 'В этом месяце пока нет записей.'
                  : 'No completed shifts this month.',
            ),
          ...history.map(
            (shift) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: HistoryRow(
                shift: shift,
                data: data,
                showOriginBadge: hasOnlineContext,
                onTap: () => showShiftEditor(
                  context,
                  data: data,
                  date: shift.date,
                  kind: shift.kind,
                  existing: shift,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
