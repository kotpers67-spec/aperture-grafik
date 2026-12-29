import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../application/app_controller.dart';
import '../../../core/l10n/strings.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/models.dart';
import '../../../shared/widgets/craft_selectors.dart';
import '../../../shared/widgets/craft_surface.dart';
import '../../shared/app_ui_helpers.dart';

const _mainWorkplaceSentinel = '__main_workplace__';

Future<void> showPayoutEditor(
  BuildContext context, {
  required AppState data,
  Payout? existing,
  PayoutKind? initialKind,
  DateTime? initialDate,
  int? initialAmountMinor,
  String? initialWorkplaceId,
  String? initialPeriodMonthIso,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _PayoutEditor(
      data: data,
      existing: existing,
      initialKind: initialKind,
      initialDate: initialDate,
      initialAmountMinor: initialAmountMinor,
      initialWorkplaceId: initialWorkplaceId,
      initialPeriodMonthIso: initialPeriodMonthIso,
    ),
  );
}

class _PayoutEditor extends ConsumerStatefulWidget {
  const _PayoutEditor({
    required this.data,
    this.existing,
    this.initialKind,
    this.initialDate,
    this.initialAmountMinor,
    this.initialWorkplaceId,
    this.initialPeriodMonthIso,
  });
  final AppState data;
  final Payout? existing;
  final PayoutKind? initialKind;
  final DateTime? initialDate;
  final int? initialAmountMinor;
  final String? initialWorkplaceId;
  final String? initialPeriodMonthIso;

  @override
  ConsumerState<_PayoutEditor> createState() => _PayoutEditorState();
}

class _PayoutEditorState extends ConsumerState<_PayoutEditor> {
  late DateTime date =
      widget.existing?.date ?? widget.initialDate ?? DateTime.now();
  late PayoutKind kind =
      widget.existing?.kind ?? widget.initialKind ?? PayoutKind.advance;
  late String? _workplaceId =
      widget.existing?.workplaceId ??
      widget.initialWorkplaceId ??
      (widget.data.settings.featureModules.multiWorkplaceEnabled
          ? widget.data.settings.activeWorkplaceId
          : null);
  late String? _pinnedPeriodMonthIso =
      widget.initialPeriodMonthIso ?? widget.existing?.periodMonthIso;
  late final TextEditingController amount = TextEditingController(
    text: widget.existing != null
        ? (widget.existing!.amountMinor / 100).toStringAsFixed(2)
        : (widget.initialAmountMinor != null && widget.initialAmountMinor! > 0
              ? (widget.initialAmountMinor! / 100).toStringAsFixed(2)
              : ''),
  );
  late final TextEditingController comment = TextEditingController(
    text: widget.existing?.comment ?? '',
  );

  @override
  void dispose() {
    amount.dispose();
    comment.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (!mounted || picked == null) return;
    setState(() {
      date = picked;
      if (widget.initialPeriodMonthIso == null) {
        _pinnedPeriodMonthIso = null;
      }
    });
  }

  String _formatPeriodIso(DateTime month) {
    final y = month.year.toString().padLeft(4, '0');
    final m = month.month.toString().padLeft(2, '0');
    return '$y-$m';
  }

  String _resolvePeriodMonthIso(int amountMinor) {
    if (widget.initialPeriodMonthIso != null) {
      return widget.initialPeriodMonthIso!;
    }
    if (_pinnedPeriodMonthIso != null &&
        widget.existing != null &&
        sameDay(date, widget.existing!.date) &&
        kind == widget.existing!.kind &&
        _workplaceId == widget.existing!.workplaceId) {
      return _pinnedPeriodMonthIso!;
    }
    const finance = FinanceService();
    final payment = finance.paymentForWorkplace(widget.data, _workplaceId);
    final synthetic = Payout(
      id: widget.existing?.id ?? '',
      date: DateTime(date.year, date.month, date.day),
      kind: kind,
      amountMinor: amountMinor,
      comment: '',
      workplaceId: _workplaceId,
      createdAt: date,
      updatedAt: date,
    );
    final accrual = finance.payoutAccrualMonthFor(synthetic, payment);
    return _formatPeriodIso(accrual);
  }

  Future<void> _submit() async {
    final normalized = amount.text
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll(',', '.');
    final parsedDouble = double.tryParse(normalized);
    final parsedAmount =
        parsedDouble != null && parsedDouble.isFinite && parsedDouble > 0
        ? (parsedDouble * 100).round()
        : 0;
    if (parsedAmount <= 0) {
      final isRu = widget.data.settings.language == AppLanguage.russian;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isRu
                ? 'Укажите сумму выплаты больше нуля'
                : 'Enter a payout amount greater than zero',
          ),
        ),
      );
      return;
    }

    final resolvedPeriodIso = _resolvePeriodMonthIso(parsedAmount);
    final saved = await ref
        .read(appControllerProvider.notifier)
        .savePayout(
          id: widget.existing?.id,
          date: date,
          kind: kind,
          amountMinor: parsedAmount,
          comment: comment.text,
          workplaceId: _workplaceId,
          periodMonthIso: resolvedPeriodIso,
        );

    if (!mounted) return;
    final strings = Strings(widget.data.settings.language);
    if (!saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.saveFailedError)),
      );
      return;
    }
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(strings.isRu ? 'Выплата сохранена' : 'Payout saved'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings(widget.data.settings.language);
    final locale = strings.isRu ? 'ru_RU' : 'en_US';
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
        widget.data.settings.activeWorkplaceId == null &&
        activeWorkplaces.isNotEmpty;
    final selectableWorkplaces = [
      ...activeWorkplaces,
      if (currentWp != null && currentWp.archived) currentWp,
    ];

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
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
                      widget.existing == null
                          ? strings.addPayout
                          : (strings.isRu
                                ? 'Редактировать выплату'
                                : 'Edit payout'),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SegmentedButton<PayoutKind>(
                segments: [
                  ButtonSegment(
                    value: PayoutKind.advance,
                    label: Text(strings.advance),
                    icon: const Icon(Icons.savings_outlined),
                  ),
                  ButtonSegment(
                    value: PayoutKind.salary,
                    label: Text(strings.salary),
                    icon: const Icon(Icons.account_balance_wallet_outlined),
                  ),
                ],
                selected: {kind},
                onSelectionChanged: (set) => setState(() {
                  kind = set.first;
                  if (widget.initialPeriodMonthIso == null) {
                    _pinnedPeriodMonthIso = null;
                  }
                }),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today_rounded),
                label: Text(
                  '${strings.payoutDate}: ${DateFormat.yMMMMd(locale).format(date)}',
                ),
              ),
              if (showWorkplacePicker) ...[
                const SizedBox(height: 12),
                CraftCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  onTap: () async {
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
                            title: wp.archived
                                ? '${wp.name} (${strings.isRu ? 'Архив' : 'Archived'})'
                                : wp.name,
                            accentColor: Color(wp.colorValue),
                          ),
                      ],
                    );
                    if (!mounted || picked == null) return;
                    setState(() {
                      _workplaceId = picked == _mainWorkplaceSentinel
                          ? null
                          : picked;
                      if (widget.initialPeriodMonthIso == null) {
                        _pinnedPeriodMonthIso = null;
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
                          color: Theme.of(context).colorScheme.primary,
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
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.unfold_more_rounded,
                        size: 18,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: amount,
                autofocus: widget.existing == null,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: strings.payoutAmount,
                  prefixIcon: const Icon(Icons.payments_outlined),
                  suffixText: widget.data.settings.currency.symbol,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: comment,
                decoration: InputDecoration(
                  labelText: strings.isRu
                      ? 'Комментарий (необязательно)'
                      : 'Comment (optional)',
                  prefixIcon: const Icon(Icons.notes_rounded),
                ),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _submit,
                icon: const Icon(Icons.check_circle_outline_rounded),
                label: Text(strings.save),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PayoutSummaryCard extends StatelessWidget {
  const PayoutSummaryCard({
    super.key,
    required this.data,
    required this.onAddPayout,
    this.workplaceId,
    this.now,
    this.statusOverride,
  });

  final AppState data;
  final VoidCallback onAddPayout;
  final String? workplaceId;
  final DateTime? now;
  final PayoutStatus? statusOverride;

  Future<void> _showUnrecordedPayoutDialog(
    BuildContext context, {
    required Strings strings,
    required String locale,
    required PayoutStatus status,
  }) async {
    final unrecordedKind = status.unrecordedPayoutKind;
    if (unrecordedKind == null) return;
    final monthDate = status.unrecordedPayoutMonth ?? status.unrecordedPayoutDate;
    final monthName = monthDate != null
        ? DateFormat.MMMM(locale).format(monthDate)
        : '';
    final dateLabel = status.unrecordedPayoutDate != null
        ? DateFormat.yMMMMd(locale).format(status.unrecordedPayoutDate!)
        : null;
    final scheme = Theme.of(context).colorScheme;
    final shouldRecord = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        icon: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.schedule_rounded, color: scheme.error),
        ),
        title: Text(
          strings.unrecordedPayoutTitle(unrecordedKind, monthName),
          textAlign: TextAlign.center,
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (dateLabel != null) ...[
                Text(
                  '${strings.plannedDate}: $dateLabel',
                  style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
              ],
              Text(
                '${strings.estimatedAmount}: ${money(data, status.unrecordedPayoutAmountMinor)}',
                style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.error,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                strings.unrecordedPayoutExplanation(unrecordedKind),
                style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(strings.cancel),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(strings.recordPayoutAction(unrecordedKind)),
          ),
        ],
      ),
    );
    if (shouldRecord == true && context.mounted) {
      final m = status.unrecordedPayoutMonth;
      final periodIso = m != null
          ? '${m.year.toString().padLeft(4, '0')}-${m.month.toString().padLeft(2, '0')}'
          : null;
      await showPayoutEditor(
        context,
        data: data,
        initialKind: unrecordedKind,
        initialDate: status.unrecordedPayoutDate,
        initialAmountMinor: status.unrecordedPayoutAmountMinor,
        initialWorkplaceId: workplaceId,
        initialPeriodMonthIso: periodIso,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings(data.settings.language);
    const finance = FinanceService();
    final status =
        statusOverride ??
        finance.calculatePayoutStatus(
          state: data,
          now: now ?? DateTime.now(),
          workplaceId: workplaceId,
        );
    final hidden = data.settings.privacyHidden;
    final scheme = Theme.of(context).colorScheme;
    final locale = strings.isRu ? 'ru_RU' : 'en_US';

    final kindTitle = status.nextKind == PayoutKind.advance
        ? strings.advance
        : strings.salary;
    final kindGenitive = status.nextKind == PayoutKind.advance
        ? (strings.isRu ? 'аванса' : strings.advance.toLowerCase())
        : (strings.isRu ? 'зарплаты' : strings.salary.toLowerCase());

    final String countdownText;
    if (status.isOverdue || status.daysLeft < 0) {
      final overdueDays = status.daysLeft.abs();
      countdownText = strings.isRu
          ? 'Просрочена выплата ($kindGenitive) на $overdueDays дн.'
          : '$kindTitle overdue by $overdueDays days';
    } else if (status.daysLeft == 0) {
      countdownText = status.nextKind == PayoutKind.advance
          ? strings.todayIsAdvanceDay
          : strings.todayIsSalaryDay;
    } else {
      countdownText = strings.isRu
          ? 'До $kindGenitive осталось ${status.daysLeft} дн.'
          : '${status.daysLeft} days until ${kindTitle.toLowerCase()}';
    }

    final dateFormatted = DateFormat.MMMMd(locale).format(status.nextDate);
    final periodMonthLabel = status.periodMonth != null
        ? DateFormat.MMMM(locale).format(status.periodMonth!)
        : null;
    final subtitleText = periodMonthLabel != null
        ? (strings.isRu
              ? '$kindTitle за $periodMonthLabel · ${strings.plannedDate}: $dateFormatted'
              : '$kindTitle for $periodMonthLabel · ${strings.plannedDate}: $dateFormatted')
        : '${strings.plannedDate}: $dateFormatted';

    final hasUnrecorded =
        status.unrecordedPayoutKind != null &&
        status.unrecordedPayoutAmountMinor > 0;
    final unrecordedKindLabel = status.unrecordedPayoutKind == PayoutKind.advance
        ? strings.advance.toLowerCase()
        : strings.salary.toLowerCase();

    return CraftCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.payments_rounded,
                    color: scheme.primary,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        countdownText,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: status.isOverdue || status.daysLeft < 0
                                  ? scheme.error
                                  : (status.daysLeft == 0
                                        ? scheme.primary
                                        : scheme.onSurface),
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitleText,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  onPressed: onAddPayout,
                  icon: const Icon(Icons.add_rounded),
                  tooltip: strings.addPayout,
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.earnedSinceLastPayout,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 320),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.12),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        child: FittedBox(
                          key: ValueKey(status.earnedSinceLastPayoutMinor),
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: CraftMoneyText(
                            money(data, status.earnedSinceLastPayoutMinor),
                            hidden: hidden,
                            maxLines: 1,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 1,
                  height: 36,
                  color: scheme.outlineVariant.withValues(alpha: 0.5),
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.expectedNextPayout,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 420),
                        switchInCurve: Curves.easeOutBack,
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(
                              scale: Tween<double>(
                                begin: 0.96,
                                end: 1,
                              ).animate(animation),
                              child: FadeTransition(
                                opacity: animation,
                                child: child,
                              ),
                            ),
                        child: FittedBox(
                          key: ValueKey(status.estimatedNextPayoutMinor),
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: CraftMoneyText(
                            money(data, status.estimatedNextPayoutMinor),
                            hidden: hidden,
                            maxLines: 1,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.primary,
                                ),
                          ),
                        ),
                      ),
                      if (hasUnrecorded) ...[
                        const SizedBox(height: 4),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          runSpacing: 2,
                          children: [
                            Text(
                              hidden
                                  ? '+ •••• ${data.settings.currency.symbol} $unrecordedKindLabel'
                                  : '+ ${money(data, status.unrecordedPayoutAmountMinor)} $unrecordedKindLabel',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: scheme.error,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            Tooltip(
                              message: strings.unrecordedPayoutTooltip(
                                status.unrecordedPayoutKind!,
                              ),
                              child: Semantics(
                                button: true,
                                label: strings.unrecordedPayoutTooltip(
                                  status.unrecordedPayoutKind!,
                                ),
                                child: InkWell(
                                  key: const ValueKey(
                                    'unrecorded-payout-clock-badge',
                                  ),
                                  customBorder: const CircleBorder(),
                                  onTap: () => _showUnrecordedPayoutDialog(
                                    context,
                                    strings: strings,
                                    locale: locale,
                                    status: status,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: Container(
                                      width: 20,
                                      height: 20,
                                      decoration: BoxDecoration(
                                        color: scheme.error,
                                        shape: BoxShape.circle,
                                      ),
                                      alignment: Alignment.center,
                                      child: Icon(
                                        Icons.schedule_rounded,
                                        size: 13,
                                        color: scheme.onError,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (status.estimatedNextPayoutHours > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            strings.hoursLabel(status.estimatedNextPayoutHours),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (status.lastPayout != null) ...[
              const SizedBox(height: 12),
              Text(
                '${strings.isRu ? "Последняя выплата:" : "Last payout:"} ${status.lastPayout!.kind == PayoutKind.advance ? strings.advance : strings.salary} ${hidden ? "•••• ${data.settings.currency.symbol}" : money(data, status.lastPayout!.amountMinor)} (${DateFormat.MMMd(locale).format(status.lastPayout!.date)})',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.outline,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ],
        ),
    );
  }
}

class PayoutsSection extends StatelessWidget {
  const PayoutsSection({
    super.key,
    required this.data,
    required this.controller,
  });

  final AppState data;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final strings = Strings(data.settings.language);
    final locale = strings.isRu ? 'ru_RU' : 'en_US';
    final scheme = Theme.of(context).colorScheme;
    final multiWp = data.settings.featureModules.multiWorkplaceEnabled;
    final activeWorkplaceId = multiWp ? data.settings.activeWorkplaceId : null;
    final payouts = data.payouts.where((p) {
      if (activeWorkplaceId != null && p.workplaceId != activeWorkplaceId) {
        return false;
      }
      return true;
    }).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final workplacesById = {for (final w in data.workplaces) w.id: w};

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(Icons.history_rounded, color: scheme.primary),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          strings.payoutHistory,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: () => showPayoutEditor(context, data: data),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(strings.add),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (payouts.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    strings.noPayoutsYet,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: payouts.length,
                separatorBuilder: (context, index) => Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.3),
                ),
                itemBuilder: (context, i) {
                  final item = payouts[i];
                  final kindName = item.kind == PayoutKind.advance
                      ? strings.advance
                      : strings.salary;
                  final itemWp =
                      activeWorkplaceId == null &&
                          multiWp &&
                          item.workplaceId != null
                      ? workplacesById[item.workplaceId]
                      : null;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: item.kind == PayoutKind.advance
                          ? scheme.tertiaryContainer
                          : scheme.primaryContainer,
                      child: Icon(
                        item.kind == PayoutKind.advance
                            ? Icons.savings_outlined
                            : Icons.account_balance_wallet_outlined,
                        color: item.kind == PayoutKind.advance
                            ? scheme.onTertiaryContainer
                            : scheme.onPrimaryContainer,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      '$kindName: ${money(data, item.amountMinor)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${DateFormat.yMMMMd(locale).format(item.date)}${item.comment.isNotEmpty ? " · ${item.comment}" : ""}',
                        ),
                        if (itemWp != null) ...[
                          const SizedBox(height: 4),
                          CraftPill(
                            label: itemWp.name,
                            color: Color(itemWp.colorValue).withValues(
                              alpha: 0.14,
                            ),
                            foregroundColor: scheme.onSurface,
                          ),
                        ],
                      ],
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (data.settings.adaptiveSalaryEnabled &&
                            item.kind == PayoutKind.advance)
                          IconButton(
                            icon: const Icon(Icons.tune_rounded, size: 20),
                            tooltip: strings.isRu
                                ? 'Адаптивная зарплата'
                                : 'Adaptive salary',
                            onPressed: () =>
                                _showAdaptiveSalarySheet(context, item),
                          ),
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 20),
                          onPressed: () => showPayoutEditor(
                            context,
                            data: data,
                            existing: item,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 20),
                          onPressed: () async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: Text(
                                  strings.isRu
                                      ? 'Удалить выплату?'
                                      : 'Delete payout?',
                                ),
                                content: Text(
                                  strings.isRu
                                      ? 'Вы уверены, что хотите удалить запись о выплате $kindName на ${money(data, item.amountMinor)}?'
                                      : 'Are you sure you want to delete this $kindName payout?',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, false),
                                    child: Text(strings.cancel),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(context, true),
                                    child: Text(
                                      strings.isRu ? 'Удалить' : 'Delete',
                                    ),
                                  ),
                                ],
                              ),
                            );
                            if (confirm == true) {
                              final deleted = await controller.deletePayout(
                                item.id,
                              );
                              if (!deleted && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(strings.saveFailedError),
                                  ),
                                );
                              }
                            }
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  void _showAdaptiveSalarySheet(BuildContext context, Payout payout) {
    final strings = Strings(data.settings.language);
    final scheme = Theme.of(context).colorScheme;
    const finance = FinanceService();
    final wpPayment = finance.paymentForWorkplace(data, payout.workplaceId);
    final periodMonth = finance.payoutAccrualMonthFor(payout, wpPayment);
    final periodStart = DateTime(periodMonth.year, periodMonth.month, 1);
    final periodEnd = DateTime(periodMonth.year, periodMonth.month + 1, 0);
    final periodShifts = data.shifts.where((s) {
      if (s.workplaceId != payout.workplaceId) return false;
      final shiftDate = DateTime(s.date.year, s.date.month, s.date.day);
      return !shiftDate.isBefore(periodStart) && !shiftDate.isAfter(periodEnd);
    }).toList();
    final includedShifts = periodShifts
        .where(
          (s) =>
              s.kind.isWorking &&
              s.manualEarningsMinor == null &&
              s.customDailyRateMinor == null &&
              s.customHourlyRateMinor == null,
        )
        .toList();
    final includedCount = includedShifts.length;
    final excludedCount = periodShifts.length - includedCount;
    final initialAmountText = payout.amountMinor % 100 == 0
        ? (payout.amountMinor ~/ 100).toString()
        : (payout.amountMinor / 100.0).toStringAsFixed(2);
    final amountCtrl = TextEditingController(text: initialAmountText);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24,
            20,
            24,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.isRu ? 'Адаптивная зарплата' : 'Adaptive Salary',
                style: Theme.of(
                  ctx,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                strings.isRu
                    ? 'Аванс — ${wpPayment.advancePercent}% от заработка за месяц. Укажи фактически полученную сумму: пересчёт распределит её долю между $includedCount рабочими сменами месяца.'
                    : 'Advance is ${wpPayment.advancePercent}% of monthly earnings. Enter the actual amount received to adjust $includedCount working shifts in the accrual month.',
                style: Theme.of(
                  ctx,
                ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (excludedCount > 0) ...[
                const SizedBox(height: 4),
                Text(
                  strings.isRu
                      ? '⚠ $excludedCount смен с индивидуальной ставкой или отсутствием — не изменятся.'
                      : '⚠ $excludedCount shift${excludedCount == 1 ? "" : "s"} with custom rate or absence — unchanged.',
                  style: Theme.of(
                    ctx,
                  ).textTheme.bodySmall?.copyWith(color: scheme.error),
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                autofocus: true,
                decoration: InputDecoration(
                  labelText: strings.isRu
                      ? 'Сумма аванса (${data.settings.currency.symbol})'
                      : 'Advance amount (${data.settings.currency.symbol})',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.payments_outlined),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(strings.cancel),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: Text(strings.isRu ? 'Применить' : 'Apply'),
                      onPressed: includedCount == 0
                          ? null
                          : () async {
                              final raw = amountCtrl.text
                                  .replaceAll(RegExp(r'\s+'), '')
                                  .replaceAll(',', '.');
                              final amount = double.tryParse(raw);
                              if (amount == null ||
                                  !amount.isFinite ||
                                  amount <= 0) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      strings.isRu
                                          ? 'Введите корректную сумму больше нуля'
                                          : 'Enter a valid amount greater than zero',
                                    ),
                                  ),
                                );
                                return;
                              }
                              Navigator.pop(ctx);
                              final newRate = await controller
                                  .recalculateShiftsForPayout(
                                    payout: payout,
                                    actualAmountMinor: (amount * 100).round(),
                                  );
                              if (!context.mounted) return;
                              if (newRate > 0) {
                                final rateStr = money(data, newRate);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      strings.isRu
                                          ? '✓ Пересчитано. Ставка за период: $rateStr'
                                          : '✓ Recalculated. Period rate: $rateStr',
                                    ),
                                    duration: const Duration(seconds: 4),
                                  ),
                                );
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      strings.isRu
                                          ? 'Не удалось пересчитать смены: проверьте сумму и смены за месяц'
                                          : 'Could not recalculate shifts: check the amount and shifts in period',
                                    ),
                                  ),
                                );
                              }
                            },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(amountCtrl.dispose);
  }
}
