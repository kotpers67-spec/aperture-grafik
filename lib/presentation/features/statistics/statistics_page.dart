import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../application/app_controller.dart';
import '../../../core/l10n/strings.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/models.dart';
import '../../../domain/schedule_service.dart';
import '../../../shared/widgets/craft_surface.dart';
import '../../shared/app_ui_helpers.dart';
import '../expenses/expenses_sheet.dart';
import '../payouts/payout_editor.dart';
import '../reports/reports_sheet.dart';

class StatisticsPage extends ConsumerStatefulWidget {
  const StatisticsPage({required this.data, super.key});
  final AppState data;

  @override
  ConsumerState<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends ConsumerState<StatisticsPage> {
  int range = 1;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final strings = Strings(data.settings.language);
    final modules = data.settings.featureModules;
    final activeWorkplaceId = modules.multiWorkplaceEnabled
        ? data.settings.activeWorkplaceId
        : null;
    const finance = FinanceService();
    final activePayment = finance.paymentForWorkplace(
      data,
      activeWorkplaceId,
    );
    final now = DateTime.now();
    final from = switch (range) {
      0 => now.subtract(const Duration(days: 7)),
      1 => DateTime(now.year, now.month, 1),
      _ => DateTime(now.year, 1, 1),
    };
    final shifts = data.shifts
        .where(
          (item) =>
              (activeWorkplaceId == null ||
                  item.workplaceId == activeWorkplaceId) &&
              !item.date.isBefore(DateTime(from.year, from.month, from.day)),
        )
        .toList();
    final workingShifts = shifts.where((s) => s.kind.isWorking).toList();
    final revenue = workingShifts.fold<int>(
      0,
      (sum, item) => sum + item.revenueMinor,
    );
    final earnings = shifts.fold<int>(
      0,
      (sum, item) => sum + item.earningsMinor,
    );
    final activeSchedule = finance.scheduleForWorkplace(
      data,
      activeWorkplaceId,
    );
    final monthStart = DateTime(now.year, now.month, 1);
    final nextMonthStart = DateTime(now.year, now.month + 1, 1);
    final prevMonthStart = DateTime(now.year, now.month - 1, 1);
    final thisMonthShifts = data.shifts.where((s) {
      if (activeWorkplaceId != null && s.workplaceId != activeWorkplaceId) {
        return false;
      }
      return !s.date.isBefore(monthStart) && s.date.isBefore(nextMonthStart);
    }).toList();
    final prevMonthEarnings = data.shifts
        .where((s) {
          if (activeWorkplaceId != null && s.workplaceId != activeWorkplaceId) {
            return false;
          }
          return !s.date.isBefore(prevMonthStart) &&
              s.date.isBefore(monthStart);
        })
        .fold<int>(0, (sum, s) => sum + s.earningsMinor);
    final thisMonthEarnings = thisMonthShifts.fold<int>(
      0,
      (sum, s) => sum + s.earningsMinor,
    );
    final workingThisMonth = thisMonthShifts
        .where((s) => s.kind.isWorking && s.earningsMinor > 0)
        .toList();
    final avgPerShiftMinor = workingThisMonth.isEmpty
        ? activePayment.dailyRateMinor
        : (workingThisMonth.fold<int>(0, (s, e) => s + e.earningsMinor) /
                  workingThisMonth.length)
              .round();
    const scheduleService = ScheduleService();
    var remainingScheduledShifts = 0;
    for (
      var d = DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
      d.isBefore(nextMonthStart);
      d = d.add(const Duration(days: 1))
    ) {
      final hasShift = thisMonthShifts.any(
        (s) =>
            s.date.year == d.year &&
            s.date.month == d.month &&
            s.date.day == d.day,
      );
      if (!hasShift && scheduleService.isWorkDay(activeSchedule, d)) {
        remainingScheduledShifts++;
      }
    }
    final monthForecastMinor =
        thisMonthEarnings + remainingScheduledShifts * avgPerShiftMinor;
    final prevDeltaPercent = prevMonthEarnings > 0
        ? ((thisMonthEarnings - prevMonthEarnings) / prevMonthEarnings * 100)
        : null;
    final taxBreakdown = finance.calculateTax(earnings, activePayment);
    // Суммарные отработанные часы за период (с учётом перерыва)
    final totalHours = workingShifts.fold<double>(
      0.0,
      (sum, s) => sum + s.durationHours,
    );
    final points = <int, int>{};
    for (final shift in shifts) {
      final int key = switch (range) {
        0 =>
          shift.date
              .difference(DateTime(from.year, from.month, from.day))
              .inDays,
        1 => shift.date.day,
        _ => shift.date.month,
      };
      points.update(
        key,
        (value) => value + shift.earningsMinor,
        ifAbsent: () => shift.earningsMinor,
      );
    }
    final entries = points.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return PageScaffold(
      title: strings.statistics,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          SegmentedButton<int>(
            segments: [
              ButtonSegment(
                value: 0,
                label: Text(strings.isRu ? 'Неделя' : 'Week'),
              ),
              ButtonSegment(
                value: 1,
                label: Text(strings.isRu ? 'Месяц' : 'Month'),
              ),
              ButtonSegment(
                value: 2,
                label: Text(strings.isRu ? 'Год' : 'Year'),
              ),
            ],
            selected: {range},
            onSelectionChanged: (set) => setState(() => range = set.first),
          ),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, constraints) {
              final scaledText = MediaQuery.textScalerOf(context).scale(16);
              final stackCards = constraints.maxWidth < 350 || scaledText > 21;
              final cardWidth = stackCards
                  ? constraints.maxWidth
                  : (constraints.maxWidth - 12) / 2;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  if (activePayment.trackRevenue)
                    SizedBox(
                      width: cardWidth,
                      child: MetricCard(
                        label: strings.revenue,
                        value: money(data, revenue),
                        icon: Icons.point_of_sale_rounded,
                        hidden: data.settings.privacyHidden,
                      ),
                    ),
                  SizedBox(
                    width: activePayment.trackRevenue
                        ? cardWidth
                        : constraints.maxWidth,
                    child: MetricCard(
                      label: strings.earnings,
                      value: money(data, earnings),
                      icon: Icons.savings_outlined,
                      hidden: data.settings.privacyHidden,
                    ),
                  ),
                  SizedBox(
                    width: constraints.maxWidth,
                    child: MetricCard(
                      label: strings.workedHours,
                      value: strings.hoursLabel(totalHours),
                      icon: Icons.schedule_rounded,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          CraftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.trending_up_rounded,
                      size: 18,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.isRu
                            ? 'Прогноз месяца и сравнение'
                            : 'Month Forecast & Comparison',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SummaryLine(
                  label: strings.isRu
                      ? 'Осталось смен по графику'
                      : 'Scheduled shifts left',
                  value: '$remainingScheduledShifts',
                ),
                const SizedBox(height: 6),
                SummaryLine(
                  label: strings.isRu ? 'Прогноз на конец месяца' : 'Month-end forecast',
                  value: money(data, monthForecastMinor),
                  emphasized: true,
                  hidden: data.settings.privacyHidden,
                ),
                const SizedBox(height: 6),
                SummaryLine(
                  label: strings.isRu ? 'Прошлый месяц (итого)' : 'Previous month (total)',
                  value: prevDeltaPercent == null
                      ? money(data, prevMonthEarnings)
                      : '${money(data, prevMonthEarnings)} (${prevDeltaPercent >= 0 ? '+' : ''}${prevDeltaPercent.toStringAsFixed(0)}%)',
                  hidden: data.settings.privacyHidden,
                ),
              ],
            ),
          ),
          if (modules.reportsAndTaxEnabled) ...[
            const SizedBox(height: 16),
            if (activePayment.taxMode != TaxMode.none) ...[
              CraftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.account_balance_outlined,
                          size: 18,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${strings.taxSettingsTitle} · ${strings.taxModeName(activePayment.taxMode)}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SummaryLine(
                      label: strings.grossAmount,
                      value: money(data, taxBreakdown.grossMinor),
                      hidden: data.settings.privacyHidden,
                    ),
                    const SizedBox(height: 6),
                    SummaryLine(
                      label: strings.taxAmount,
                      value: money(data, taxBreakdown.taxMinor),
                      hidden: data.settings.privacyHidden,
                    ),
                    const Divider(height: 18),
                    SummaryLine(
                      label: strings.netAmount,
                      value: money(data, taxBreakdown.netMinor),
                      emphasized: true,
                      hidden: data.settings.privacyHidden,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            CraftButton(
              secondary: true,
              expand: true,
              icon: Icons.picture_as_pdf_outlined,
              label: strings.exportReport,
              onPressed: () => showReportsSheet(context, ref),
            ),
          ],
          if (modules.expensesEnabled) ...[
            const SizedBox(height: 16),
            Builder(
              builder: (context) {
                final fromDay = DateTime(from.year, from.month, from.day);
                final periodExpenses = data.expenses
                    .where((e) {
                      if (activeWorkplaceId != null &&
                          e.workplaceId != activeWorkplaceId) {
                        return false;
                      }
                      return !e.date.isBefore(fromDay);
                    })
                    .fold<int>(0, (sum, e) => sum + e.amountMinor);
                final netAfterExpenses =
                    (taxBreakdown.netMinor - periodExpenses) < 0
                    ? 0
                    : (taxBreakdown.netMinor - periodExpenses);
                return CraftCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.receipt_long_outlined,
                            size: 18,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              strings.isRu ? 'Рабочие расходы' : 'Work expenses',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => showExpensesSheet(
                              context,
                              ref,
                              initialMonth: monthStart,
                            ),
                            icon: const Icon(Icons.edit_outlined, size: 16),
                            label: Text(strings.isRu ? 'Открыть' : 'Open'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SummaryLine(
                        label: strings.isRu
                            ? 'Расходы за период'
                            : 'Period expenses',
                        value: money(data, periodExpenses),
                        hidden: data.settings.privacyHidden,
                      ),
                      const SizedBox(height: 6),
                      SummaryLine(
                        label: strings.isRu
                            ? 'Чистыми после расходов'
                            : 'Net after expenses',
                        value: money(data, netAfterExpenses),
                        emphasized: true,
                        hidden: data.settings.privacyHidden,
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
          if (modules.advancedAnalyticsEnabled) ...[
            const SizedBox(height: 16),
            Builder(
              builder: (context) {
                final weekdays = finance.weekdayBreakdown(
                  data,
                  from: from,
                  workplaceId: activeWorkplaceId,
                );
                final colleagues = finance.colleagueBreakdown(
                  data,
                  from: from,
                  workplaceId: activeWorkplaceId,
                );
                final dayLabels = strings.isRu
                    ? const {
                        1: 'Пн',
                        2: 'Вт',
                        3: 'Ср',
                        4: 'Чт',
                        5: 'Пт',
                        6: 'Сб',
                        7: 'Вс',
                      }
                    : const {
                        1: 'Mo',
                        2: 'Tu',
                        3: 'We',
                        4: 'Th',
                        5: 'Fr',
                        6: 'Sa',
                        7: 'Su',
                      };
                return Column(
                  children: [
                    if (weekdays.isNotEmpty)
                      CraftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.isRu
                                  ? 'Эффективность по дням недели'
                                  : 'Weekday breakdown',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 10),
                            for (final e in weekdays.entries) ...[
                              SummaryLine(
                                label:
                                    '${dayLabels[e.key] ?? ''} · ${e.value.shiftsCount} ${strings.isRu ? 'см.' : 'sh.'}',
                                value: activePayment.trackRevenue
                                    ? '${money(data, e.value.averageRevenueMinor)} / ${money(data, e.value.averageEarningsMinor)}'
                                    : money(data, e.value.averageEarningsMinor),
                                hidden: data.settings.privacyHidden,
                              ),
                              const SizedBox(height: 6),
                            ],
                          ],
                        ),
                      ),
                    if (colleagues.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      CraftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.isRu
                                  ? 'Средняя выручка с коллегами'
                                  : 'Average revenue with colleagues',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 10),
                            for (final c in colleagues.take(5)) ...[
                              SummaryLine(
                                label:
                                    '${c.colleague.name} (${c.shiftsCount})',
                                value: activePayment.trackRevenue
                                    ? money(data, c.averageRevenueMinor)
                                    : money(data, c.averageEarningsMinor),
                                hidden: data.settings.privacyHidden,
                              ),
                              const SizedBox(height: 6),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
              child: SizedBox(
                height: 210,
                child: entries.isEmpty
                    ? Center(
                        child: Text(
                          strings.isRu
                              ? 'Нет данных за выбранный период'
                              : 'No data for this period',
                        ),
                      )
                    : BarChart(
                        BarChartData(
                          borderData: FlBorderData(show: false),
                          gridData: const FlGridData(show: false),
                          titlesData: const FlTitlesData(show: false),
                          barGroups: entries.asMap().entries.map((entry) {
                            return BarChartGroupData(
                              x: entry.key,
                              barRods: [
                                BarChartRodData(
                                  toY: entry.value.value / 100,
                                  color: Theme.of(context).colorScheme.primary,
                                  width: 14,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(6),
                                  ),
                                ),
                              ],
                            );
                          }).toList(),
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          InfoCard(
            icon: Icons.event_available_outlined,
            title: strings.isRu
                ? '${shifts.length} смен'
                : '${shifts.length} shifts',
            text: shifts.isEmpty
                ? (strings.isRu
                      ? 'Добавьте первую завершённую смену.'
                      : 'Add your first completed shift.')
                : (strings.isRu
                      ? 'Средний заработок: ${money(data, earnings ~/ shifts.length)}'
                      : 'Average earnings: ${money(data, earnings ~/ shifts.length)}'),
          ),
          const SizedBox(height: 20),
          PayoutsSection(
            data: data,
            controller: ref.read(appControllerProvider.notifier),
          ),
        ],
      ),
    );
  }
}
