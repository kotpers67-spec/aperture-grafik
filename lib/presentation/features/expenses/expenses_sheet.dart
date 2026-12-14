import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../application/app_controller.dart';
import '../../../core/formatting/currency_formatter.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/models.dart';
import '../../../shared/widgets/craft_surface.dart';

Future<void> showExpensesSheet(
  BuildContext context,
  WidgetRef ref, {
  DateTime? initialMonth,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ExpensesSheetBody(initialMonth: initialMonth),
  );
}

class _ExpensesSheetBody extends ConsumerStatefulWidget {
  const _ExpensesSheetBody({this.initialMonth});

  final DateTime? initialMonth;

  @override
  ConsumerState<_ExpensesSheetBody> createState() => _ExpensesSheetBodyState();
}

class _ExpensesSheetBodyState extends ConsumerState<_ExpensesSheetBody> {
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final now = widget.initialMonth ?? DateTime.now();
    _month = DateTime(now.year, now.month, 1);
  }

  String _categoryLabel(ExpenseCategory category, bool isRu) =>
      switch (category) {
        ExpenseCategory.transport => isRu ? 'Дорога' : 'Transport',
        ExpenseCategory.food => isRu ? 'Обеды' : 'Meals',
        ExpenseCategory.uniform => isRu ? 'Форма' : 'Uniform',
        ExpenseCategory.commission => isRu ? 'Комиссия' : 'Fee',
        ExpenseCategory.other => isRu ? 'Другое' : 'Other',
      };

  IconData _categoryIcon(ExpenseCategory category) => switch (category) {
    ExpenseCategory.transport => Icons.directions_bus_outlined,
    ExpenseCategory.food => Icons.restaurant_outlined,
    ExpenseCategory.uniform => Icons.checkroom_outlined,
    ExpenseCategory.commission => Icons.percent_rounded,
    ExpenseCategory.other => Icons.receipt_long_outlined,
  };

  Future<void> _addExpense(AppState state, bool isRu) async {
    final amountCtrl = TextEditingController();
    final commentCtrl = TextEditingController();
    var category = ExpenseCategory.transport;
    var date = DateTime.now();
    if (date.year != _month.year || date.month != _month.month) {
      date = _month;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(isRu ? 'Новый расход' : 'New expense'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in ExpenseCategory.values)
                      ChoiceChip(
                        label: Text(_categoryLabel(c, isRu)),
                        selected: category == c,
                        onSelected: (_) => setDialogState(() => category = c),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: isRu
                        ? 'Сумма (${state.settings.currency.symbol})'
                        : 'Amount (${state.settings.currency.code})',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: commentCtrl,
                  decoration: InputDecoration(
                    labelText: isRu ? 'Комментарий' : 'Note',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(isRu ? 'Отмена' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(isRu ? 'Сохранить' : 'Save'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      final parsed =
          ((num.tryParse(amountCtrl.text.trim().replaceAll(',', '.')) ?? 0) *
                  100)
              .round();
      if (parsed > 0) {
        await ref
            .read(appControllerProvider.notifier)
            .saveExpense(
              date: date,
              category: category,
              amountMinor: parsed,
              comment: commentCtrl.text,
              workplaceId: state.settings.activeWorkplaceId,
            );
      }
    }
    amountCtrl.dispose();
    commentCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
        final hidden = state.settings.privacyHidden;
        final activeWorkplaceId = state.settings.featureModules.multiWorkplaceEnabled
            ? state.settings.activeWorkplaceId
            : null;
        final items = state.expenses.where((e) {
          if (activeWorkplaceId != null &&
              e.workplaceId != activeWorkplaceId) {
            return false;
          }
          return e.date.year == _month.year && e.date.month == _month.month;
        }).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
        final totalMinor = items.fold<int>(0, (s, e) => s + e.amountMinor);
        final monthTitle = DateFormat(
          'LLLL yyyy',
          isRu ? 'ru_RU' : 'en_US',
        ).format(_month);

        return Container(
          decoration: BoxDecoration(
            color: style.surfaceOverlay,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(style.outerRadius),
            ),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.all(style.cardPadding),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.receipt_long_outlined,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isRu ? 'Рабочие расходы' : 'Work expenses',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: style.headingWeight),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  SizedBox(height: style.elementGap),
                  CraftCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.chevron_left_rounded),
                          onPressed: () => setState(() {
                            _month = DateTime(_month.year, _month.month - 1, 1);
                          }),
                        ),
                        Expanded(
                          child: Text(
                            monthTitle,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.chevron_right_rounded),
                          onPressed: () => setState(() {
                            _month = DateTime(_month.year, _month.month + 1, 1);
                          }),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: style.elementGap),
                  CraftCard(
                    elevated: true,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            isRu ? 'Итого за месяц' : 'Month total',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        CraftMoneyText(
                          formatMoneyMinor(
                            totalMinor,
                            currency: state.settings.currency,
                            isRussian: isRu,
                          ),
                          hidden: hidden,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: scheme.error,
                              ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: style.elementGap),
                  if (items.isEmpty)
                    CraftCard(
                      child: Text(
                        isRu
                            ? 'Расходов за этот месяц нет'
                            : 'No expenses recorded for this month',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    for (final item in items) ...[
                      CraftCard(
                        child: Row(
                          children: [
                            Icon(
                              _categoryIcon(item.category),
                              color: scheme.primary,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _categoryLabel(item.category, isRu),
                                    style: Theme.of(context).textTheme.titleSmall,
                                  ),
                                  Text(
                                    item.comment.isEmpty
                                        ? DateFormat('dd.MM').format(item.date)
                                        : '${DateFormat('dd.MM').format(item.date)} · ${item.comment}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            CraftMoneyText(
                              formatMoneyMinor(
                                item.amountMinor,
                                currency: state.settings.currency,
                                isRussian: isRu,
                              ),
                              hidden: hidden,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: scheme.error,
                                  ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline_rounded),
                              onPressed: () => ref
                                  .read(appControllerProvider.notifier)
                                  .deleteExpense(item.id),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  SizedBox(height: style.elementGap),
                  CraftButton(
                    label: isRu ? 'Добавить расход' : 'Add expense',
                    icon: Icons.add_rounded,
                    expand: true,
                    onPressed: () => _addExpense(state, isRu),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
