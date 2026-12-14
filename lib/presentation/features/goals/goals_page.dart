import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../application/app_controller.dart';
import '../../../core/motion/tactile_physics.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/models.dart';
import '../../../shared/widgets/craft_surface.dart';

String _formatRubMinor(int minor, {Currency currency = Currency.rub}) {
  final rubles = minor / 100.0;
  final hasKopecks = minor % 100 != 0;
  final fmt = NumberFormat.currency(
    locale: 'ru_RU',
    symbol: currency.symbol,
    decimalDigits: hasKopecks ? 2 : 0,
  );
  return fmt.format(rubles);
}

class GoalSummaryCard extends StatelessWidget {
  const GoalSummaryCard({
    super.key,
    required this.goal,
    required this.progress,
    required this.hidden,
    required this.isRussian,
    required this.onTap,
    this.currency = Currency.rub,
  });

  final FinancialGoal goal;
  final GoalProgress progress;
  final bool hidden;
  final bool isRussian;
  final VoidCallback onTap;
  final Currency currency;

  @override
  Widget build(BuildContext context) {
    final style = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final pct = (progress.percent * 100).clamp(0, 100).round();
    final dateFmt = DateFormat('dd.MM.yyyy');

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
                  maxLines: 1,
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: CraftMoneyText(
                  _formatRubMinor(progress.savedMinor),
                  hidden: hidden,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: style.headingWeight,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '/ ',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              Flexible(
                child: CraftMoneyText(
                  _formatRubMinor(goal.targetMinor),
                  hidden: hidden,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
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
            children: [
              Expanded(
                child: progress.isCompleted
                    ? Text(
                        isRussian ? 'Цель достигнута' : 'Goal reached',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.tertiary,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    : Row(
                        children: [
                          Text(
                            isRussian
                                ? 'Смен: ${progress.remainingShifts} • по '
                                : 'Shifts: ${progress.remainingShifts} • ',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Flexible(
                            child: CraftMoneyText(
                              _formatRubMinor(progress.neededPerShiftMinor),
                              hidden: hidden,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurface,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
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
        ],
      ),
    );
  }
}

class GoalsPage extends ConsumerWidget {
  const GoalsPage({super.key});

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
                                    ? 'Поставьте финансовую цель и отслеживайте, сколько нужно зарабатывать за смену.'
                                    : 'Set a savings target and track how much you need per shift.',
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
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final amountCtrl = TextEditingController(
      text: existing != null
          ? (existing.targetMinor / 100).round().toString()
          : '',
    );
    DateTime deadline =
        existing?.deadline ?? DateTime.now().add(const Duration(days: 30));
    String? workplaceId = existing?.workplaceId;
    final workplaces = state.workplaces.where((w) => !w.archived).toList();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final style = StyleSpec.of(sheetCtx);
        final scheme = Theme.of(sheetCtx).colorScheme;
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
                                ? (isRu ? 'Новая цель' : 'New goal')
                                : (isRu ? 'Редактировать цель' : 'Edit goal'),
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
                              if (confirmed == true) {
                                await ref
                                    .read(appControllerProvider.notifier)
                                    .deleteGoal(existing.id);
                                if (ctx.mounted) Navigator.pop(ctx);
                              }
                            },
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
                      keyboardType: TextInputType.number,
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                      decoration: InputDecoration(
                        labelText: isRu ? 'Сумма (₽)' : 'Target amount (₽)',
                        prefixIcon: const Icon(Icons.currency_ruble_rounded),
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
                        if (picked != null) {
                          setModalState(() => deadline = picked);
                        }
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
                            style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (workplaces.isNotEmpty) ...[
                      SizedBox(height: style.elementGap),
                      DropdownButtonFormField<String?>(
                        initialValue:
                            workplaces.any((w) => w.id == workplaceId)
                                ? workplaceId
                                : null,
                        decoration: InputDecoration(
                          labelText: isRu ? 'Место работы' : 'Workplace',
                          prefixIcon: const Icon(Icons.storefront_rounded),
                        ),
                        items: [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text(isRu ? 'Все места' : 'All workplaces'),
                          ),
                          for (final wp in workplaces)
                            DropdownMenuItem<String?>(
                              value: wp.id,
                              child: Text(wp.name),
                            ),
                        ],
                        onChanged: (val) =>
                            setModalState(() => workplaceId = val),
                      ),
                    ],
                    SizedBox(height: style.sectionGap),
                    CraftButton(
                      label: isRu ? 'Сохранить' : 'Save',
                      icon: Icons.check_rounded,
                      expand: true,
                      onPressed: () async {
                        final title = titleCtrl.text.trim();
                        final rubles =
                            int.tryParse(
                              amountCtrl.text.replaceAll(RegExp(r'\s+'), ''),
                            ) ??
                            0;
                        if (title.isEmpty || rubles <= 0) {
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
                        await ref
                            .read(appControllerProvider.notifier)
                            .saveGoal(
                              id: existing?.id,
                              title: title,
                              targetMinor: rubles * 100,
                              deadline: deadline,
                              workplaceId: workplaceId,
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

    titleCtrl.dispose();
    amountCtrl.dispose();
  }
}
