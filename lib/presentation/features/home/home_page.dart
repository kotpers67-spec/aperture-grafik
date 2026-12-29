import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../application/app_controller.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/motion/tactile_physics.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/models.dart';
import '../../../domain/revenue_recommendation_service.dart';
import '../../../domain/schedule_service.dart';
import '../../../shared/widgets/craft_surface.dart';
import '../../shared/app_ui_helpers.dart';
import '../goals/goals_page.dart';
import '../payouts/payout_editor.dart';
import '../shifts/live_shift_timer_card.dart';
import '../shifts/shift_editor.dart';
import '../simulator/what_if_simulator_sheet.dart';
import '../sync/aqsi_sync_sheet.dart';
import '../workplaces/workplaces_sheet.dart';

class HomePage extends ConsumerWidget {
  const HomePage({required this.data, super.key});
  final AppState data;

  String _visibilityLabel(DataVisibilityMode mode, Strings strings) =>
      switch (mode) {
        DataVisibilityMode.combined => strings.dataVisibilityAll,
        DataVisibilityMode.offlineOnly => strings.dataVisibilityOffline,
        DataVisibilityMode.onlineOnly => strings.dataVisibilityOnline,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
    final activePayment = finance.paymentForWorkplace(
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
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final planned = schedule.isWorkDay(activeSchedule, today);
    final todayShifts = scopedShifts
        .where((shift) => sameDay(shift.date, today))
        .toList();
    final existing = todayShifts.firstOrNull;
    final starts = schedule.startAt(activeSchedule, today);
    final ends = schedule.endAt(activeSchedule, today);
    final recommendation = const RevenueRecommendationService().recommend(
      shifts: scopedShifts,
      targetDate: today,
    );
    final yesterday = today.subtract(const Duration(days: 1));
    final yesterdayShift = scopedShifts
        .where((shift) => sameDay(shift.date, yesterday))
        .firstOrNull;
    final yesterdayStart = schedule.startAt(activeSchedule, yesterday);
    final yesterdayEnd = schedule.endAt(activeSchedule, yesterday);
    final isYesterdayOvernightActive =
        schedule.isWorkDay(activeSchedule, yesterday) &&
        yesterdayEnd.day != yesterday.day &&
        now.isAfter(yesterdayStart) &&
        now.isBefore(yesterdayEnd) &&
        yesterdayShift == null;
    final active =
        (planned &&
            !now.isBefore(starts) &&
            !now.isAfter(ends) &&
            existing == null) ||
        isYesterdayOvernightActive;
    final pendingDay = planned && now.isAfter(ends) && existing == null
        ? today
        : (schedule.isWorkDay(activeSchedule, yesterday) &&
                  yesterdayEnd.day != yesterday.day &&
                  now.isAfter(yesterdayEnd) &&
                  yesterdayShift == null
              ? yesterday
              : null);
    final completionDate = isYesterdayOvernightActive
        ? yesterday
        : (planned && existing == null ? today : pendingDay);
    final timerActive =
        modules.timerEnabled && data.settings.activeShiftTimer != null;
    final primaryGoal = modules.goalsEnabled && data.goals.isNotEmpty
        ? (activeWorkplaceId == null
              ? (data.goals.where((g) => g.workplaceId == null).firstOrNull ??
                    data.goals.first)
              : data.goals
                    .where((g) => g.workplaceId == activeWorkplaceId)
                    .firstOrNull)
        : null;
    return PageScaffold(
      title: strings.home,
      actions: [
        if (modules.securityAndPrivacyEnabled)
          IconButton(
            tooltip: strings.privacyHiddenLabel,
            onPressed: () =>
                ref.read(appControllerProvider.notifier).togglePrivacyHidden(),
            icon: Icon(
              data.settings.privacyHidden
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
          ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          StaggeredEntrance(
            index: 0,
            child: HomeGreeting(
              date: DateFormat.yMMMMEEEEd(
                strings.isRu ? 'ru_RU' : 'en_US',
              ).format(now),
              hour: now.hour,
              isRussian: strings.isRu,
            ),
          ),
          if (modules.multiWorkplaceEnabled) ...[
            const SizedBox(height: 14),
            StaggeredEntrance(
              index: 1,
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
          if (hasOnlineContext) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                avatar: Icon(
                  Icons.cloud_done_outlined,
                  size: 16,
                  color: Theme.of(context).colorScheme.primary,
                ),
                label: Text(
                  _visibilityLabel(data.settings.dataVisibilityMode, strings),
                ),
                onPressed: () => showAqsiSyncSheet(context, ref),
              ),
            ),
          ],
          const SizedBox(height: 18),
          StaggeredEntrance(
            index: 2,
            child: HeroCard(
              title: timerActive || (planned && active)
                  ? (strings.isRu ? 'Смена идёт' : 'Shift in progress')
                  : planned
                  ? (strings.isRu ? 'Рабочий день' : 'Work day')
                  : (strings.isRu ? 'Сегодня выходной' : 'Day off'),
              badgeLabel: existing?.origin == DataOrigin.online
                  ? (existing!.externalPlanned
                        ? '${strings.dataOriginOnline} · ${strings.plannedShiftBadge}'
                        : strings.dataOriginOnline)
                  : (existing != null && hasOnlineContext
                        ? strings.dataOriginOffline
                        : null),
              badgeIcon: existing?.origin == DataOrigin.online
                  ? Icons.cloud_done_outlined
                  : (existing != null ? Icons.smartphone_outlined : null),
              onBadgeTap: hasOnlineContext
                  ? () => showAqsiSyncSheet(context, ref)
                  : null,
              subtitle: timerActive && !planned
                  ? (strings.isRu
                        ? 'Начата в ${DateFormat('HH:mm').format(data.settings.activeShiftTimer!.startedAt)}'
                        : 'Started at ${DateFormat('HH:mm').format(data.settings.activeShiftTimer!.startedAt)}')
                  : planned
                  ? '${activeSchedule.start.format()} – ${activeSchedule.end.format()}'
                  : (strings.isRu
                        ? 'Следующая смена появится в календаре'
                        : 'Your next shift is in the calendar'),
              icon: planned || timerActive
                  ? Icons.work_history_outlined
                  : Icons.weekend_outlined,
            ),
          ),
          const SizedBox(height: 18),
          StaggeredEntrance(
            index: 3,
            child: PayoutSummaryCard(
              data: data,
              workplaceId: activeWorkplaceId,
              onAddPayout: () => showPayoutEditor(context, data: data),
            ),
          ),
          if (modules.timerEnabled) ...[
            const SizedBox(height: 14),
            StaggeredEntrance(
              index: 4,
              child: LiveShiftTimerCard(
                data: data,
                payment: activePayment,
                onFinishTimer: (start, end, breakMins, timerWorkplaceId) async {
                  final resolvedWpId = timerWorkplaceId ?? activeWorkplaceId;
                  await showShiftEditor(
                    context,
                    data: data,
                    date: DateTime(start.year, start.month, start.day),
                    kind: planned ? ShiftKind.scheduled : ShiftKind.extra,
                    initialStart: start,
                    initialEnd: end,
                    initialBreakMinutes: breakMins,
                    initialWorkplaceId: resolvedWpId,
                    onSavedAsync: () => ref
                        .read(appControllerProvider.notifier)
                        .stopAndClearShiftTimer(),
                  );
                },
              ),
            ),
          ],
          if (modules.simulatorEnabled) ...[
            const SizedBox(height: 10),
            CraftButton(
              secondary: true,
              expand: true,
              icon: Icons.science_outlined,
              label: strings.simulatorTitle,
              onPressed: () => showWhatIfSimulatorSheet(context, ref),
            ),
          ],
          if (modules.goalsEnabled) ...[
            const SizedBox(height: 18),
            StaggeredEntrance(
              index: 4,
              child: primaryGoal != null
                  ? GoalSummaryCard(
                      goal: primaryGoal,
                      progress: finance.calculateGoalProgress(
                        primaryGoal,
                        data,
                        now,
                      ),
                      hidden: data.settings.privacyHidden,
                      isRussian: strings.isRu,
                      currency: data.settings.currency,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const GoalsPage(),
                        ),
                      ),
                    )
                  : CraftCard(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const GoalsPage(),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.flag_outlined,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              strings.goalsTitle,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          Text(
                            strings.addGoal,
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.chevron_right_rounded, size: 20),
                        ],
                      ),
                    ),
            ),
          ],
          const SizedBox(height: 20),
          SectionTitle(
            existing != null
                ? (strings.isRu ? 'Итоги дня' : 'Today’s result')
                : (strings.isRu ? 'Данные смены' : 'Shift details'),
          ),
          AnimatedSwitcher(
            duration: animateShifts
                ? const Duration(milliseconds: 320)
                : Duration.zero,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, .04),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: completionDate != null
                ? InlineShiftCompletionForm(
                    key: ValueKey(
                      'fill-${completionDate.toIso8601String()}-${activeWorkplaceId ?? 'main'}',
                    ),
                    data: data,
                    date: completionDate,
                    kind: ShiftKind.scheduled,
                    workplaceId: activeWorkplaceId,
                  )
                : todayShifts.isNotEmpty
                ? Column(
                    key: ValueKey(
                      'summary-${todayShifts.map((s) => '${s.id}-${s.updatedAt}').join("_")}',
                    ),
                    children: [
                      for (final shiftItem in todayShifts) ...[
                        SummaryCard(shift: shiftItem, data: data),
                        if (shiftItem != todayShifts.last)
                          const SizedBox(height: 8),
                      ],
                    ],
                  )
                : CraftButton(
                    key: const ValueKey('add-shift-action'),
                    expand: true,
                    onPressed: () => showShiftEditor(
                      context,
                      data: data,
                      date: today,
                      kind: planned ? ShiftKind.scheduled : ShiftKind.extra,
                    ),
                    icon: planned
                        ? Icons.check_circle_outline
                        : Icons.add_circle_outline,
                    label: planned
                        ? strings.completeDay
                        : (strings.isRu ? 'Добавить смену' : 'Add shift'),
                  ),
          ),
          if (activePayment.trackRevenue && recommendation != null) ...[
            const SizedBox(height: 20),
            SectionTitle(
              strings.isRu ? 'Ориентир на сегодня' : 'Today’s outlook',
            ),
            RevenueRecommendationCard(
              recommendation: recommendation,
              data: data,
              isRussian: strings.isRu,
            ),
          ],
          const SizedBox(height: 14),
          CraftButton(
            secondary: true,
            expand: true,
            onPressed: () => showShiftEditor(
              context,
              data: data,
              date: today,
              kind: ShiftKind.extra,
            ),
            icon: Icons.add_circle_outline_rounded,
            label: strings.isRu ? 'Внеплановая смена' : 'Extra shift',
          ),
        ],
      ),
    );
  }
}
