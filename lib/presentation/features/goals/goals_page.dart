import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../application/app_controller.dart';
import '../../../core/formatting/currency_formatter.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/motion/tactile_physics.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/models.dart';
import '../../../shared/widgets/craft_selectors.dart';
import '../../../shared/widgets/craft_surface.dart';

const _allWorkplacesSentinel = '__all_workplaces__';

class GoalSummaryCard extends StatelessWidget {
  const GoalSummaryCard({
    super.key,
    required this.goal,
    required this.progress,
    required this.hidden,
    required this.isRussian,
    required this.onTap,
    this.currency = Currency.rub,
    this.deductionNote,
  });

  final FinancialGoal goal;
  final GoalProgress progress;
  final bool hidden;
  final bool isRussian;
  final VoidCallback onTap;
  final Currency currency;
  final String? deductionNote;

  @override
  Widget build(BuildContext context) {
    final style = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final pct = (progress.percent * 100).clamp(0, 100).round();
    final dateFmt = DateFormat('dd.MM.yyyy');
    final mask = '•••• ${currency.symbol}';

    final barColor = progress.isCompleted ? scheme.tertiary : scheme.primary;
    final barBg = scheme.onSurface.withValues(alpha: 0.08);
    final barRadius = BorderRadius.circular(
      style.innerRadius(style.cardPadding),
    );

    return CraftCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                progress.isCompleted
                    ? Icons.check_circle_rounded
                    : Icons.flag_rounded,
                size: 18,
                color: barColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  goal.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: style.headingWeight,
                    letterSpacing: style.displayTracking * 0.25,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              CraftPill(
                label: '$pct%',
                color: barColor.withValues(alpha: 0.14),
                foregroundColor: barColor,
              ),
            ],
          ),
          SizedBox(height: style.elementGap),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 2,
            children: [
              CraftMoneyText(
                formatMoneyMinor(
                  progress.savedMinor,
                  currency: currency,
                  isRussian: isRussian,
                ),
                hidden: hidden,
                mask: mask,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: style.headingWeight,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                '/',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              CraftMoneyText(
                formatMoneyMinor(
                  goal.targetMinor,
                  currency: currency,
                  isRussian: isRussian,
                ),
                hidden: hidden,
                mask: mask,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: barRadius,
            child: SizedBox(
              height: 8,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: barBg),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: progress.percent.clamp(0.0, 1.0),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      decoration: BoxDecoration(
                        color: barColor,
                        borderRadius: barRadius,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: progress.isCompleted
                    ? Text(
                        isRussian ? 'Цель достигнута' : 'Goal reached',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.tertiary,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    : Wrap(
                        spacing: 4,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            isRussian
                                ? 'Смен: ${progress.remainingShifts} · по'
                                : 'Shifts: ${progress.remainingShifts} ·',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          CraftMoneyText(
                            formatMoneyMinor(
                              progress.neededPerShiftMinor,
                              currency: currency,
                              isRussian: isRussian,
                            ),
                            hidden: hidden,
                            mask: mask,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.event_rounded,
                    size: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    dateFmt.format(goal.deadline),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 13,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  deductionNote ??
                      (isRussian
                          ? 'Расчёт чистыми: с учётом налогов и расходов'
                          : 'Net progress: taxes & expenses deducted'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class GoalsPage extends ConsumerWidget {
  const GoalsPage({super.key});

  String _deductionNoteFor(AppState state, FinancialGoal goal, bool isRu) {
    const finance = FinanceService();
    final hasExpenses = state.settings.featureModules.expensesEnabled;
    final hasTax = goal.workplaceId != null
        ? finance.paymentForWorkplace(state, goal.workplaceId).effectiveTaxPercent >
              0
        : state.payment.effectiveTaxPercent > 0 ||
              state.workplaces.any(
                (w) => !w.archived && w.payment.effectiveTaxPercent > 0,
              );
    if (hasTax && hasExpenses) {
      return isRu
          ? 'Чистый остаток: учтены налоги и рабочие расходы'
          : 'Net savings: taxes & work expenses deducted';
    }
    if (hasTax) {
      return isRu
          ? 'Чистый остаток: после вычета налогов'
          : 'Net savings: after tax deduction';
    }
    if (hasExpenses) {
      return isRu
          ? 'Чистый остаток: после вычета рабочих расходов'
          : 'Net savings: after work expenses';
    }
    return isRu
        ? 'Расчёт от чистого заработка за период'
        : 'Calculated from net earnings in period';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncState = ref.watch(appControllerProvider);
    final style = StyleSpec.of(context);

    return CraftBackdrop(
      child: asyncState.when(
        loading: () => const Scaffold(
          backgroundColor: Colors.transparent,
          body: Center(child: CircularProgressIndicator()),
        ),
        error: (err, _) => Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(),
          body: Center(child: Text(err.toString())),
        ),
        data: (state) {
          final isRu = state.settings.language == AppLanguage.russian;
          final hidden = state.settings.privacyHidden;
          final currency = state.settings.currency;
          final goals = state.goals;
          const finance = FinanceService();
          final now = DateTime.now();

          return Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              title: Text(isRu ? 'Финансовые цели' : 'Financial Goals'),
              actions: [
                IconButton(
                  tooltip: isRu ? 'Добавить цель' : 'Add goal',
                  icon: const Icon(Icons.add_rounded),
                  onPressed: () => _openGoalEditor(context, ref, state: state),
                ),
              ],
            ),
            body: SafeArea(
              child: goals.isEmpty
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.all(style.sectionGap),
                        child: CraftCard(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.flag_outlined,
                                size: 40,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                isRu ? 'Целей пока нет' : 'No goals yet',
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: style.headingWeight),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                isRu
                                    ? 'Поставьте финансовую цель и отслеживайте, сколько нужно зарабатывать за смену с учётом налогов и расходов.'
                                    : 'Set a savings target and track how much you need per shift after taxes and expenses.',
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 16),
                              CraftButton(
                                label: isRu ? 'Создать цель' : 'Create goal',
                                icon: Icons.add_rounded,
                                expand: true,
                                onPressed: () =>
                                    _openGoalEditor(context, ref, state: state),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        style.cardPadding,
                        style.elementGap,
                        style.cardPadding,
                        style.sectionGap * 2,
                      ),
                      itemCount: goals.length + 1,
                      separatorBuilder: (_, _) =>
                          SizedBox(height: style.elementGap),
                      itemBuilder: (context, index) {
                        if (index == goals.length) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: CraftButton(
                              label: isRu ? 'Добавить цель' : 'Add goal',
                              icon: Icons.add_rounded,
                              secondary: true,
                              expand: true,
                              onPressed: () =>
                                  _openGoalEditor(context, ref, state: state),
                            ),
                          );
                        }
                        final goal = goals[index];
                        final progress = finance.calculateGoalProgress(
                          goal,
                          state,
                          now,
                        );
                        return StaggeredEntrance(
                          index: index,
                          child: GoalSummaryCard(
                            goal: goal,
                            progress: progress,
                            hidden: hidden,
                            isRussian: isRu,
                            currency: currency,
                            deductionNote: _deductionNoteFor(state, goal, isRu),
                            onTap: () => _openGoalEditor(
                              context,
                              ref,
                              state: state,
                              existing: goal,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openGoalEditor(
    BuildContext context,
    WidgetRef ref, {
    required AppState state,
    FinancialGoal? existing,
  }) async {
    final isRu = state.settings.language == AppLanguage.russian;
    final currency = state.settings.currency;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final amountCtrl = TextEditingController(
      text: existing != null
          ? (existing.targetMinor % 100 == 0
                ? (existing.targetMinor ~/ 100).toString()
                : (existing.targetMinor / 100.0).toStringAsFixed(2))
          : '',
    );
    DateTime deadline =
        existing?.deadline ?? DateTime.now().add(const Duration(days: 30));
    final multiWp = state.settings.featureModules.multiWorkplaceEnabled;
    String? workplaceId = existing?.workplaceId;
    final activeWorkplaces = state.workplaces
        .where((w) => !w.archived)
        .toList();
    final existingWp = workplaceId == null
        ? null
        : state.workplaces.where((w) => w.id == workplaceId).firstOrNull;
    if (workplaceId != null && existingWp == null) {
      workplaceId = null;
    }
    final selectableWorkplaces = [
      ...activeWorkplaces,
      if (existingWp != null && existingWp.archived) existingWp,
    ];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final style = StyleSpec.of(sheetCtx);
        final scheme = Theme.of(sheetCtx).colorScheme;
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
            final selectedWp = workplaceId == null
                ? null
                : state.workplaces
                      .where((w) => w.id == workplaceId)
                      .firstOrNull;
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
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
                                  ? (isRu ? 'Новая цель' : 'New goal')
                                  : (isRu ? 'Редактировать цель' : 'Edit goal'),
                              style: Theme.of(ctx).textTheme.titleLarge
                                  ?.copyWith(fontWeight: style.headingWeight),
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
                                      isRu ? 'Удалить цель?' : 'Delete goal?',
                                    ),
                                    content: Text(existing.title),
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
                                if (!ctx.mounted) return;
                                if (confirmed == true) {
                                  final deleted = await ref
                                      .read(appControllerProvider.notifier)
                                      .deleteGoal(existing.id);
                                  if (!ctx.mounted) return;
                                  if (!deleted) {
                                    ScaffoldMessenger.of(ctx).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          Strings(
                                            state.settings.language,
                                          ).saveFailedError,
                                        ),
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
                        controller: titleCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          labelText: isRu ? 'Название цели' : 'Goal title',
                          hintText: isRu ? 'Например: Отпуск' : 'e.g. Vacation',
                          prefixIcon: const Icon(Icons.flag_rounded),
                        ),
                      ),
                      SizedBox(height: style.elementGap),
                      TextField(
                        controller: amountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: const TextStyle(
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        decoration: InputDecoration(
                          labelText: isRu
                              ? 'Сумма (${currency.symbol})'
                              : 'Target amount (${currency.symbol})',
                          prefixIcon: const Icon(Icons.savings_outlined),
                        ),
                      ),
                      SizedBox(height: style.elementGap),
                      CraftCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: deadline,
                            firstDate: DateTime.now().subtract(
                              const Duration(days: 365),
                            ),
                            lastDate: DateTime.now().add(
                              const Duration(days: 3650),
                            ),
                          );
                          if (!ctx.mounted || picked == null) return;
                          setModalState(() => deadline = picked);
                        },
                        child: Row(
                          children: [
                            const Icon(Icons.event_rounded, size: 20),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                isRu ? 'Дедлайн' : 'Deadline',
                                style: Theme.of(ctx).textTheme.bodyMedium,
                              ),
                            ),
                            Text(
                              DateFormat('dd.MM.yyyy').format(deadline),
                              style: Theme.of(ctx).textTheme.titleSmall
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
                      if (multiWp && selectableWorkplaces.isNotEmpty) ...[
                        SizedBox(height: style.elementGap),
                        CraftCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          onTap: () async {
                            final picked = await showCraftSelectorSheet<String>(
                              context: ctx,
                              title: isRu ? 'Место работы' : 'Workplace',
                              items: [
                                CraftOptionItem<String>(
                                  value: _allWorkplacesSentinel,
                                  title: isRu ? 'Все места' : 'All workplaces',
                                  subtitle: isRu
                                      ? 'Учитывать заработок по всем точкам'
                                      : 'Include earnings across all workplaces',
                                  icon: Icons.all_inclusive_rounded,
                                ),
                                for (final wp in selectableWorkplaces)
                                  CraftOptionItem<String>(
                                    value: wp.id,
                                    title: wp.archived
                                        ? '${wp.name} (${isRu ? 'Архив' : 'Archived'})'
                                        : wp.name,
                                    accentColor: Color(wp.colorValue),
                                  ),
                              ],
                              selectedValue:
                                  workplaceId ?? _allWorkplacesSentinel,
                              searchable: selectableWorkplaces.length > 5,
                              isRussian: isRu,
                            );
                            if (!ctx.mounted || picked == null) return;
                            setModalState(
                              () => workplaceId =
                                  picked == _allWorkplacesSentinel
                                  ? null
                                  : picked,
                            );
                          },
                          child: Row(
                            children: [
                              if (selectedWp != null)
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: Color(selectedWp.colorValue),
                                    shape: BoxShape.circle,
                                  ),
                                )
                              else
                                const Icon(Icons.storefront_rounded, size: 20),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  isRu ? 'Место работы' : 'Workplace',
                                  style: Theme.of(ctx).textTheme.bodyMedium,
                                ),
                              ),
                              Flexible(
                                child: Text(
                                  selectedWp == null
                                      ? (isRu ? 'Все места' : 'All workplaces')
                                      : (selectedWp.archived
                                            ? '${selectedWp.name} (${isRu ? 'Архив' : 'Archived'})'
                                            : selectedWp.name),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(ctx).textTheme.titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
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
                      SizedBox(height: style.elementGap),
                      Text(
                        isRu
                            ? 'В прогресс цели засчитывается чистый заработок за вычетом налогов и рабочих расходов.'
                            : 'Goal progress tracks net earnings after taxes and work expenses.',
                        style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      SizedBox(height: style.sectionGap),
                      CraftButton(
                        label: isRu ? 'Сохранить' : 'Save',
                        icon: Icons.check_rounded,
                        expand: true,
                        onPressed: () async {
                          final title = titleCtrl.text.trim();
                          final parsedMajor = double.tryParse(
                            amountCtrl.text
                                .replaceAll(RegExp(r'\s+'), '')
                                .replaceAll(',', '.'),
                          );
                          final targetMinor =
                              parsedMajor != null &&
                                  parsedMajor.isFinite &&
                                  parsedMajor > 0
                              ? (parsedMajor * 100).round()
                              : 0;
                          if (title.isEmpty || targetMinor <= 0) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isRu
                                      ? 'Введите название и сумму больше 0'
                                      : 'Enter a title and amount greater than 0',
                                ),
                              ),
                            );
                            return;
                          }
                          final saved = await ref
                              .read(appControllerProvider.notifier)
                              .saveGoal(
                                id: existing?.id,
                                title: title,
                                targetMinor: targetMinor,
                                deadline: deadline,
                                workplaceId: workplaceId,
                              );
                          if (!ctx.mounted) return;
                          if (!saved) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(
                                content: Text(
                                  Strings(
                                    state.settings.language,
                                  ).saveFailedError,
                                ),
                              ),
                            );
                            return;
                          }
                          Navigator.pop(ctx);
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

    titleCtrl.dispose();
    amountCtrl.dispose();
  }
}
