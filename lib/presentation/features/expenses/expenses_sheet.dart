import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../application/app_controller.dart';
import '../../../core/formatting/currency_formatter.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/models.dart';
import '../../../shared/widgets/craft_selectors.dart';
import '../../../shared/widgets/craft_surface.dart';

const _allWorkplacesSentinel = '__all_workplaces__';

Future<void> showExpensesSheet(
  BuildContext context,
  WidgetRef ref, {
  DateTime? initialMonth,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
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
  int _activeTab = 0;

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

  Color _categoryAccent(ExpenseCategory category, ColorScheme scheme) =>
      switch (category) {
        ExpenseCategory.transport => scheme.primary,
        ExpenseCategory.food => scheme.tertiary,
        ExpenseCategory.uniform => scheme.secondary,
        ExpenseCategory.commission => scheme.error,
        ExpenseCategory.other => scheme.onSurfaceVariant,
      };

  List<CraftOptionItem<ExpenseCategory>> _categoryOptions(
    bool isRu,
    ColorScheme scheme,
  ) => [
    for (final c in ExpenseCategory.values)
      CraftOptionItem<ExpenseCategory>(
        value: c,
        title: _categoryLabel(c, isRu),
        icon: _categoryIcon(c),
        accentColor: _categoryAccent(c, scheme),
      ),
  ];

  String _formatEditableAmount(int minor) {
    if (minor <= 0) return '';
    if (minor % 100 == 0) return (minor ~/ 100).toString();
    return (minor / 100.0).toStringAsFixed(2);
  }

  int? _parsePositiveMinor(String raw) {
    final normalized = raw.replaceAll(RegExp(r'\s+'), '').replaceAll(',', '.');
    if (normalized.isEmpty) return 0;
    final value = double.tryParse(normalized);
    if (value == null || !value.isFinite || value < 0) return null;
    return (value * 100).round();
  }

  Future<String?> _pickWorkplaceId({
    required BuildContext context,
    required List<Workplace> workplaces,
    required String? currentWorkplaceId,
    required bool isRu,
  }) async {
    final items = <CraftOptionItem<String>>[
      CraftOptionItem<String>(
        value: _allWorkplacesSentinel,
        title: isRu ? 'Все места' : 'All workplaces',
        subtitle: isRu ? 'Общий расход без привязки' : 'Shared expense',
        icon: Icons.all_inclusive_rounded,
      ),
      for (final wp in workplaces)
        CraftOptionItem<String>(
          value: wp.id,
          title: wp.name,
          accentColor: Color(wp.colorValue),
        ),
    ];
    final picked = await showCraftSelectorSheet<String>(
      context: context,
      title: isRu ? 'Место работы' : 'Workplace',
      items: items,
      selectedValue: currentWorkplaceId ?? _allWorkplacesSentinel,
      searchable: workplaces.length > 5,
      isRussian: isRu,
    );
    if (picked == null) return currentWorkplaceId;
    return picked == _allWorkplacesSentinel ? null : picked;
  }

  Future<void> _openExpenseEditor(
    AppState state,
    bool isRu, {
    Expense? existing,
  }) async {
    final currency = state.settings.currency;
    final amountCtrl = TextEditingController(
      text: existing != null ? _formatEditableAmount(existing.amountMinor) : '',
    );
    final commentCtrl = TextEditingController(text: existing?.comment ?? '');
    var category = existing?.category ?? ExpenseCategory.transport;
    var date = existing?.date ?? DateTime.now();
    if (existing == null &&
        (date.year != _month.year || date.month != _month.month)) {
      date = _month;
    }
    final workplaces = state.workplaces.where((w) => !w.archived).toList();
    final multiWp = state.settings.featureModules.multiWorkplaceEnabled;
    final activeWp = multiWp ? state.settings.activeWorkplaceId : null;
    String? workplaceId = existing != null ? existing.workplaceId : activeWp;
    if (workplaceId != null && !workplaces.any((w) => w.id == workplaceId)) {
      workplaceId = null;
    }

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
                : workplaces.where((w) => w.id == workplaceId).firstOrNull;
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
                                  ? (isRu ? 'Новый расход' : 'New expense')
                                  : (isRu
                                        ? 'Редактировать расход'
                                        : 'Edit expense'),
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
                                final deleted = await _confirmDeleteExpense(
                                  ctx,
                                  existing,
                                  currency,
                                  isRu,
                                );
                                if (deleted && ctx.mounted) {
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
                      Text(
                        isRu ? 'Категория' : 'Category',
                        style: Theme.of(ctx).textTheme.labelLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      CraftInlineSelectorGrid<ExpenseCategory>(
                        items: _categoryOptions(isRu, scheme),
                        selectedValue: category,
                        columns: 2,
                        compact: true,
                        onChanged: (val) =>
                            setModalState(() => category = val),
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
                            initialDate: date,
                            firstDate: DateTime(2020, 1, 1),
                            lastDate: DateTime.now().add(
                              const Duration(days: 365 * 5),
                            ),
                          );
                          if (!ctx.mounted || picked == null) return;
                          setModalState(() => date = picked);
                        },
                        child: Row(
                          children: [
                            Icon(
                              Icons.event_rounded,
                              size: 20,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                isRu ? 'Дата расхода' : 'Expense date',
                                style: Theme.of(ctx).textTheme.bodyMedium,
                              ),
                            ),
                            Text(
                              DateFormat('dd.MM.yyyy').format(date),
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
                      if (state.settings.featureModules.multiWorkplaceEnabled &&
                          workplaces.isNotEmpty) ...[
                        SizedBox(height: style.elementGap),
                        CraftCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          onTap: () async {
                            final picked = await _pickWorkplaceId(
                              context: ctx,
                              workplaces: workplaces,
                              currentWorkplaceId: workplaceId,
                              isRu: isRu,
                            );
                            if (!ctx.mounted) return;
                            setModalState(() => workplaceId = picked);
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
                                Icon(
                                  Icons.storefront_rounded,
                                  size: 20,
                                  color: scheme.primary,
                                ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  isRu ? 'Место работы' : 'Workplace',
                                  style: Theme.of(ctx).textTheme.bodyMedium,
                                ),
                              ),
                              Flexible(
                                child: Text(
                                  selectedWp?.name ??
                                      (isRu ? 'Все места' : 'All workplaces'),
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
                              : 'Amount (${currency.symbol})',
                          prefixIcon: const Icon(Icons.payments_outlined),
                        ),
                      ),
                      SizedBox(height: style.elementGap),
                      TextField(
                        controller: commentCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          labelText: isRu ? 'Комментарий' : 'Note',
                          prefixIcon: const Icon(Icons.notes_rounded),
                        ),
                      ),
                      SizedBox(height: style.sectionGap),
                      CraftButton(
                        label: isRu ? 'Сохранить' : 'Save',
                        icon: Icons.check_rounded,
                        expand: true,
                        onPressed: () async {
                          final parsed = _parsePositiveMinor(amountCtrl.text);
                          if (parsed == null || parsed <= 0) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isRu
                                      ? 'Введите корректную сумму больше 0'
                                      : 'Enter a valid amount greater than 0',
                                ),
                              ),
                            );
                            return;
                          }
                          final saved = await ref
                              .read(appControllerProvider.notifier)
                              .saveExpense(
                                id: existing?.id,
                                date: date,
                                category: category,
                                amountMinor: parsed,
                                comment: commentCtrl.text,
                                workplaceId: workplaceId,
                                preserveNullWorkplace: true,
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

    amountCtrl.dispose();
    commentCtrl.dispose();
  }

  Future<bool> _confirmDeleteExpense(
    BuildContext dialogContext,
    Expense item,
    Currency currency,
    bool isRu,
  ) async {
    final amountText = formatMoneyMinor(
      item.amountMinor,
      currency: currency,
      isRussian: isRu,
    );
    final label = _categoryLabel(item.category, isRu);
    final confirmed = await showDialog<bool>(
      context: dialogContext,
      builder: (dCtx) => AlertDialog(
        title: Text(isRu ? 'Удалить расход?' : 'Delete expense?'),
        content: Text(
          item.comment.isNotEmpty
              ? '$label · $amountText\n${item.comment}'
              : '$label · $amountText',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: Text(isRu ? 'Отмена' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dCtx, true),
            child: Text(isRu ? 'Удалить' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      if (!mounted) return false;
      final deleted = await ref
          .read(appControllerProvider.notifier)
          .deleteExpense(item.id);
      if (!deleted && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              Strings(
                isRu ? AppLanguage.russian : AppLanguage.english,
              ).saveFailedError,
            ),
          ),
        );
      }
      return deleted;
    }
    return false;
  }

  Future<void> _openRecurringRuleEditor(
    AppState state,
    bool isRu, {
    RecurringExpenseRule? existing,
  }) async {
    final strings = Strings(state.settings.language);
    final currency = state.settings.currency;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final amountCtrl = TextEditingController(
      text: existing != null ? _formatEditableAmount(existing.amountMinor) : '',
    );
    var category = existing?.category ?? ExpenseCategory.transport;
    var frequency =
        existing?.frequency ?? RecurringExpenseFrequency.perShift;
    var dayOfMonth = existing?.dayOfMonth ?? 1;
    var enabled = existing?.enabled ?? true;
    final workplaces = state.workplaces.where((w) => !w.archived).toList();
    final multiWp = state.settings.featureModules.multiWorkplaceEnabled;
    final activeWp = multiWp ? state.settings.activeWorkplaceId : null;
    String? workplaceId = existing != null ? existing.workplaceId : activeWp;
    if (workplaceId != null && !workplaces.any((w) => w.id == workplaceId)) {
      workplaceId = null;
    }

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
                : workplaces.where((w) => w.id == workplaceId).firstOrNull;
            final frequencyItems = [
              CraftOptionItem<RecurringExpenseFrequency>(
                value: RecurringExpenseFrequency.perShift,
                title: strings.recurringFrequencyPerShift,
                icon: Icons.work_history_outlined,
                accentColor: scheme.primary,
              ),
              CraftOptionItem<RecurringExpenseFrequency>(
                value: RecurringExpenseFrequency.monthly,
                title: strings.recurringFrequencyMonthly,
                icon: Icons.calendar_month_outlined,
                accentColor: scheme.tertiary,
              ),
            ];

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
                                  ? strings.addRecurringExpense
                                  : (isRu
                                        ? 'Редактировать правило'
                                        : 'Edit rule'),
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
                                final deleted = await _confirmDeleteRule(
                                  ctx,
                                  existing,
                                  currency,
                                  isRu,
                                );
                                if (deleted && ctx.mounted) {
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
                          labelText: strings.recurringRuleTitleLabel,
                          hintText: isRu
                              ? 'Например: Проезд или Обед'
                              : 'e.g. Commute or Lunch',
                          prefixIcon: const Icon(Icons.repeat_rounded),
                        ),
                      ),
                      SizedBox(height: style.elementGap),
                      Text(
                        isRu ? 'Категория' : 'Category',
                        style: Theme.of(ctx).textTheme.labelLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      CraftInlineSelectorGrid<ExpenseCategory>(
                        items: _categoryOptions(isRu, scheme),
                        selectedValue: category,
                        columns: 2,
                        compact: true,
                        onChanged: (val) =>
                            setModalState(() => category = val),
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
                              : 'Amount (${currency.symbol})',
                          prefixIcon: const Icon(Icons.payments_outlined),
                        ),
                      ),
                      SizedBox(height: style.elementGap),
                      Text(
                        isRu ? 'Периодичность' : 'Frequency',
                        style: Theme.of(ctx).textTheme.labelLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      CraftInlineSelectorGrid<RecurringExpenseFrequency>(
                        items: frequencyItems,
                        selectedValue: frequency,
                        columns: 2,
                        compact: true,
                        onChanged: (val) =>
                            setModalState(() => frequency = val),
                      ),
                      if (frequency == RecurringExpenseFrequency.monthly) ...[
                        SizedBox(height: style.elementGap),
                        CraftCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          onTap: () async {
                            final picked = await showCraftSelectorSheet<int>(
                              context: ctx,
                              title: strings.recurringDayOfMonthLabel,
                              items: [
                                for (var d = 1; d <= 31; d++)
                                  CraftOptionItem<int>(
                                    value: d,
                                    title: isRu ? '$d-е число' : 'Day $d',
                                    icon: Icons.today_rounded,
                                  ),
                              ],
                              selectedValue: dayOfMonth,
                              isRussian: isRu,
                            );
                            if (!ctx.mounted || picked == null) return;
                            setModalState(() => dayOfMonth = picked);
                          },
                          child: Row(
                            children: [
                              Icon(
                                Icons.event_repeat_rounded,
                                size: 20,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  strings.recurringDayOfMonthLabel,
                                  style: Theme.of(ctx).textTheme.bodyMedium,
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.remove_rounded, size: 18),
                                onPressed: dayOfMonth > 1
                                    ? () => setModalState(() => dayOfMonth--)
                                    : null,
                              ),
                              Text(
                                '$dayOfMonth',
                                style: Theme.of(ctx).textTheme.titleSmall
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.add_rounded, size: 18),
                                onPressed: dayOfMonth < 31
                                    ? () => setModalState(() => dayOfMonth++)
                                    : null,
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (state.settings.featureModules.multiWorkplaceEnabled &&
                          workplaces.isNotEmpty) ...[
                        SizedBox(height: style.elementGap),
                        CraftCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          onTap: () async {
                            final picked = await _pickWorkplaceId(
                              context: ctx,
                              workplaces: workplaces,
                              currentWorkplaceId: workplaceId,
                              isRu: isRu,
                            );
                            if (!ctx.mounted) return;
                            setModalState(() => workplaceId = picked);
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
                                Icon(
                                  Icons.storefront_rounded,
                                  size: 20,
                                  color: scheme.primary,
                                ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  isRu ? 'Место работы' : 'Workplace',
                                  style: Theme.of(ctx).textTheme.bodyMedium,
                                ),
                              ),
                              Flexible(
                                child: Text(
                                  selectedWp?.name ??
                                      (isRu ? 'Все места' : 'All workplaces'),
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
                      const SizedBox(height: 8),
                      Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            isRu ? 'Правило активно' : 'Rule enabled',
                            softWrap: true,
                          ),
                          subtitle: Text(
                            isRu
                                ? 'Автоматически учитывать в расходах'
                                : 'Automatically include in expenses',
                            softWrap: true,
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          value: enabled,
                          onChanged: (v) => setModalState(() => enabled = v),
                        ),
                      ),
                      SizedBox(height: style.elementGap),
                      CraftButton(
                        label: isRu ? 'Сохранить' : 'Save',
                        icon: Icons.check_rounded,
                        expand: true,
                        onPressed: () async {
                          final title = titleCtrl.text.trim();
                          final parsed = _parsePositiveMinor(amountCtrl.text);
                          if (title.isEmpty || parsed == null || parsed <= 0) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isRu
                                      ? 'Введите название и корректную сумму больше 0'
                                      : 'Enter a title and valid amount greater than 0',
                                ),
                              ),
                            );
                            return;
                          }
                          final saved = await ref
                              .read(appControllerProvider.notifier)
                              .saveRecurringExpense(
                                id: existing?.id,
                                title: title,
                                category: category,
                                amountMinor: parsed,
                                frequency: frequency,
                                dayOfMonth: dayOfMonth,
                                workplaceId: workplaceId,
                                enabled: enabled,
                              );
                          if (!ctx.mounted) return;
                          if (!saved) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(
                                content: Text(strings.saveFailedError),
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

  Future<bool> _confirmDeleteRule(
    BuildContext dialogContext,
    RecurringExpenseRule rule,
    Currency currency,
    bool isRu,
  ) async {
    final amountText = formatMoneyMinor(
      rule.amountMinor,
      currency: currency,
      isRussian: isRu,
    );
    final confirmed = await showDialog<bool>(
      context: dialogContext,
      builder: (dCtx) => AlertDialog(
        title: Text(isRu ? 'Удалить правило?' : 'Delete rule?'),
        content: Text('${rule.title} · $amountText'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: Text(isRu ? 'Отмена' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dCtx, true),
            child: Text(isRu ? 'Удалить' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      if (!mounted) return false;
      final deleted = await ref
          .read(appControllerProvider.notifier)
          .deleteRecurringExpense(rule.id);
      if (!deleted && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              Strings(
                isRu ? AppLanguage.russian : AppLanguage.english,
              ).saveFailedError,
            ),
          ),
        );
      }
      return deleted;
    }
    return false;
  }

  Future<void> _applyMonthlyRules(bool isRu) async {
    final now = DateTime.now();
    final currentMonthStart = DateTime(now.year, now.month, 1);
    final selectedMonthStart = DateTime(_month.year, _month.month, 1);
    final monthLabel = DateFormat(
      'LLLL yyyy',
      isRu ? 'ru_RU' : 'en_US',
    ).format(_month);
    if (selectedMonthStart.isAfter(currentMonthStart)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isRu
                  ? 'Нельзя начислить регулярные расходы за будущий месяц ($monthLabel)'
                  : 'Cannot apply recurring rules for a future month ($monthLabel)',
            ),
          ),
        );
      }
      return;
    }
    final DateTime applyDate;
    if (selectedMonthStart.isBefore(currentMonthStart)) {
      applyDate = DateTime(_month.year, _month.month + 1, 0);
    } else {
      applyDate = now;
    }
    final applied = await ref
        .read(appControllerProvider.notifier)
        .applyMonthlyRecurringExpenses(applyDate);
    if (!mounted) return;
    if (!applied) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            Strings(
              isRu ? AppLanguage.russian : AppLanguage.english,
            ).saveFailedError,
          ),
        ),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isRu
              ? 'Ежемесячные правила за $monthLabel применены'
              : 'Monthly recurring rules applied for $monthLabel',
        ),
      ),
    );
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
        final strings = Strings(state.settings.language);
        final currency = state.settings.currency;
        final mask = '•••• ${currency.symbol}';
        final hidden = state.settings.privacyHidden;
        final recurringEnabled =
            state.settings.featureModules.recurringExpensesEnabled;
        final activeTab = recurringEnabled ? _activeTab : 0;
        final activeWorkplaceId =
            state.settings.featureModules.multiWorkplaceEnabled
            ? state.settings.activeWorkplaceId
            : null;
        final items =
            state.expenses.where((e) {
              if (activeWorkplaceId != null &&
                  e.workplaceId != activeWorkplaceId) {
                return false;
              }
              return e.date.year == _month.year && e.date.month == _month.month;
            }).toList()..sort((a, b) => b.date.compareTo(a.date));
        final rules = state.recurringExpenses.where((r) {
          if (activeWorkplaceId != null &&
              r.workplaceId != null &&
              r.workplaceId != activeWorkplaceId) {
            return false;
          }
          return true;
        }).toList();
        final totalMinor = items.fold<int>(0, (s, e) => s + e.amountMinor);
        final monthTitle = DateFormat(
          'LLLL yyyy',
          isRu ? 'ru_RU' : 'en_US',
        ).format(_month);

        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.88,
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
                  if (recurringEnabled) ...[
                    SizedBox(height: style.elementGap),
                    CraftInlineSelectorGrid<int>(
                      columns: 2,
                      compact: true,
                      selectedValue: activeTab,
                      onChanged: (tab) => setState(() => _activeTab = tab),
                      items: [
                        CraftOptionItem<int>(
                          value: 0,
                          title: isRu ? 'Расходы' : 'Expenses',
                          icon: Icons.receipt_long_outlined,
                          badge: '${items.length}',
                        ),
                        CraftOptionItem<int>(
                          value: 1,
                          title: isRu ? 'Регулярные' : 'Recurring',
                          icon: Icons.repeat_rounded,
                          badge: '${rules.length}',
                        ),
                      ],
                    ),
                  ],
                  if (activeTab == 0) ...[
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
                              _month = DateTime(
                                _month.year,
                                _month.month - 1,
                                1,
                              );
                            }),
                          ),
                          Expanded(
                            child: Text(
                              monthTitle,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.chevron_right_rounded),
                            onPressed: () => setState(() {
                              _month = DateTime(
                                _month.year,
                                _month.month + 1,
                                1,
                              );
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
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          const SizedBox(width: 8),
                          CraftMoneyText(
                            formatMoneyMinor(
                              totalMinor,
                              currency: currency,
                              isRussian: isRu,
                            ),
                            hidden: hidden,
                            mask: mask,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: scheme.error,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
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
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      )
                    else
                      for (final item in items) ...[
                        CraftCard(
                          onTap: () => _openExpenseEditor(
                            state,
                            isRu,
                            existing: item,
                          ),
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
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleSmall,
                                    ),
                                    Text(
                                      item.comment.isEmpty
                                          ? DateFormat('dd.MM').format(
                                              item.date,
                                            )
                                          : '${DateFormat('dd.MM').format(item.date)} · ${item.comment}',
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
                              const SizedBox(width: 8),
                              CraftMoneyText(
                                formatMoneyMinor(
                                  item.amountMinor,
                                  currency: currency,
                                  isRussian: isRu,
                                ),
                                hidden: hidden,
                                mask: mask,
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: scheme.error,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                              IconButton(
                                tooltip: isRu ? 'Удалить' : 'Delete',
                                icon: const Icon(Icons.delete_outline_rounded),
                                onPressed: () => _confirmDeleteExpense(
                                  context,
                                  item,
                                  currency,
                                  isRu,
                                ),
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
                      onPressed: () => _openExpenseEditor(state, isRu),
                    ),
                  ] else ...[
                    SizedBox(height: style.elementGap),
                    if (rules.isEmpty)
                      CraftCard(
                        child: Text(
                          isRu
                              ? 'Регулярных правил пока нет. Добавьте правило для автоучёта проезда, обедов или подписок.'
                              : 'No recurring rules yet. Add one to auto-track commute, meals, or fees.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      )
                    else
                      for (final rule in rules) ...[
                        CraftCard(
                          onTap: () => _openRecurringRuleEditor(
                            state,
                            isRu,
                            existing: rule,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _categoryIcon(rule.category),
                                color: rule.enabled
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      rule.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall
                                          ?.copyWith(
                                            color: rule.enabled
                                                ? scheme.onSurface
                                                : scheme.onSurfaceVariant,
                                          ),
                                    ),
                                    Text(
                                      rule.frequency ==
                                              RecurringExpenseFrequency.monthly
                                          ? '${strings.recurringFrequencyName(rule.frequency)} · ${isRu ? '${rule.dayOfMonth}-го' : 'day ${rule.dayOfMonth}'}'
                                          : strings.recurringFrequencyName(
                                              rule.frequency,
                                            ),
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
                              const SizedBox(width: 8),
                              CraftMoneyText(
                                formatMoneyMinor(
                                  rule.amountMinor,
                                  currency: currency,
                                  isRussian: isRu,
                                ),
                                hidden: hidden,
                                mask: mask,
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: rule.enabled
                                          ? scheme.error
                                          : scheme.onSurfaceVariant,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                              Switch(
                                value: rule.enabled,
                                onChanged: (val) => ref
                                    .read(appControllerProvider.notifier)
                                    .saveRecurringExpense(
                                      id: rule.id,
                                      title: rule.title,
                                      category: rule.category,
                                      amountMinor: rule.amountMinor,
                                      frequency: rule.frequency,
                                      dayOfMonth: rule.dayOfMonth,
                                      workplaceId: rule.workplaceId,
                                      enabled: val,
                                    ),
                              ),
                              IconButton(
                                tooltip: isRu ? 'Удалить' : 'Delete',
                                icon: const Icon(Icons.delete_outline_rounded),
                                onPressed: () => _confirmDeleteRule(
                                  context,
                                  rule,
                                  currency,
                                  isRu,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    SizedBox(height: style.elementGap),
                    if (rules.any(
                      (r) =>
                          r.enabled &&
                          r.frequency == RecurringExpenseFrequency.monthly,
                    )) ...[
                      CraftButton(
                        label: '${strings.recurringApplyNow} · $monthTitle',
                        icon: Icons.playlist_add_check_rounded,
                        secondary: true,
                        expand: true,
                        onPressed: () => _applyMonthlyRules(isRu),
                      ),
                      const SizedBox(height: 10),
                    ],
                    CraftButton(
                      label: strings.addRecurringExpense,
                      icon: Icons.add_rounded,
                      expand: true,
                      onPressed: () => _openRecurringRuleEditor(state, isRu),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
