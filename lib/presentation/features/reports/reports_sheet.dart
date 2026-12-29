import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../application/app_controller.dart';
import '../../../core/formatting/currency_formatter.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/models.dart';
import '../../../domain/report_service.dart';
import '../../../shared/widgets/craft_selectors.dart';
import '../../../shared/widgets/craft_surface.dart';

const _allWorkplacesSentinel = '__all_workplaces__';

String _formatMoney(
  int minor, {
  required Currency currency,
  required bool isRu,
}) => formatMoneyMinor(minor, currency: currency, isRussian: isRu);

Future<void> showReportsSheet(
  BuildContext context,
  WidgetRef ref, {
  DateTime? initialMonth,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ReportsSheetBody(initialMonth: initialMonth),
  );
}

class _ReportsSheetBody extends ConsumerStatefulWidget {
  const _ReportsSheetBody({this.initialMonth});

  final DateTime? initialMonth;

  @override
  ConsumerState<_ReportsSheetBody> createState() => _ReportsSheetBodyState();
}

class _ReportsSheetBodyState extends ConsumerState<_ReportsSheetBody> {
  late DateTime _selectedMonth;
  String? _workplaceId;
  bool _busy = false;
  bool _initializedWorkplace = false;

  @override
  void initState() {
    super.initState();
    final now = widget.initialMonth ?? DateTime.now();
    _selectedMonth = DateTime(now.year, now.month, 1);
  }

  Future<void> _exportCsv(AppState state, bool isRu) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      const reportService = ReportService();
      final csv = reportService.buildCsv(
        state,
        _selectedMonth,
        workplaceId: _workplaceId,
        isRussian: isRu,
      );
      final dir = await getTemporaryDirectory();
      final stamp = DateFormat('yyyy-MM').format(_selectedMonth);
      final file = File(
        '${dir.path}${Platform.pathSeparator}aperture_grafik_$stamp.csv',
      );
      await file.writeAsString(csv);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/csv')],
          text: isRu
              ? 'Отчёт CSV за $stamp (Aperture Grafik)'
              : 'CSV report for $stamp (Aperture Grafik)',
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isRu
                  ? 'Не удалось сформировать CSV.'
                  : 'Failed to generate CSV.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportPdf(AppState state, bool isRu) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      const reportService = ReportService();
      final bytes = await reportService.buildPdfPayslip(
        state,
        _selectedMonth,
        workplaceId: _workplaceId,
        isRussian: isRu,
      );
      final dir = await getTemporaryDirectory();
      final stamp = DateFormat('yyyy-MM').format(_selectedMonth);
      final file = File(
        '${dir.path}${Platform.pathSeparator}aperture_grafik_payslip_$stamp.pdf',
      );
      await file.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/pdf')],
          text: isRu
              ? 'Расчётный листок PDF за $stamp (Aperture Grafik)'
              : 'PDF payslip for $stamp (Aperture Grafik)',
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isRu
                  ? 'Не удалось сформировать PDF.'
                  : 'Failed to generate PDF.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateTaxMode(
    AppState state,
    TaxMode mode, {
    double? customPercent,
  }) async {
    final notifier = ref.read(appControllerProvider.notifier);
    var saved = true;
    if (_workplaceId != null) {
      final wp = state.workplaces
          .where((w) => w.id == _workplaceId)
          .firstOrNull;
      if (wp != null) {
        saved = await notifier.saveWorkplace(
          id: wp.id,
          name: wp.name,
          colorValue: wp.colorValue,
          schedule: wp.schedule,
          payment: wp.payment.copyWith(
            taxMode: mode,
            taxPercent: customPercent ?? wp.payment.taxPercent,
          ),
          archived: wp.archived,
        );
      } else {
        saved = await notifier.updatePayment(
          state.payment.copyWith(
            taxMode: mode,
            taxPercent: customPercent ?? state.payment.taxPercent,
          ),
        );
      }
    } else {
      saved = await notifier.updatePayment(
        state.payment.copyWith(
          taxMode: mode,
          taxPercent: customPercent ?? state.payment.taxPercent,
        ),
      );
    }
    if (!saved && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Strings(state.settings.language).saveFailedError),
        ),
      );
    }
  }

  Future<void> _promptCustomTaxPercent(
    AppState state,
    PaymentSettings payment,
    bool isRu,
  ) async {
    final ctrl = TextEditingController(
      text: payment.taxPercent.toStringAsFixed(
        payment.taxPercent % 1 == 0 ? 0 : 1,
      ),
    );
    var wasClamped = false;
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isRu ? 'Ставка налога (%)' : 'Tax rate (%)'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
          decoration: InputDecoration(
            labelText: isRu ? 'Процент (0–60%)' : 'Percent (0–60%)',
            suffixText: '%',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(isRu ? 'Отмена' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final clean = ctrl.text
                  .replaceAll(RegExp(r'\s+'), '')
                  .replaceAll(',', '.');
              final parsed = double.tryParse(clean);
              if (parsed == null || !parsed.isFinite || parsed < 0) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(
                    content: Text(
                      isRu
                          ? 'Введите корректный процент налога (0–60%)'
                          : 'Enter a valid tax rate (0–60%)',
                    ),
                  ),
                );
                return;
              }
              if (parsed > 60.0) {
                wasClamped = true;
                Navigator.pop(ctx, 60.0);
                return;
              }
              Navigator.pop(ctx, parsed);
            },
            child: Text(isRu ? 'Сохранить' : 'Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (!mounted || result == null) return;
    await _updateTaxMode(state, TaxMode.custom, customPercent: result);
    if (mounted && wasClamped) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isRu
                ? 'Ставка налога ограничена максимумом 60%'
                : 'Tax rate was clamped to 60% maximum',
          ),
        ),
      );
    }
  }

  Future<void> _copySummary(AppState state, bool isRu) async {
    const reportService = ReportService();
    final text = reportService.buildTextSummary(
      state,
      _selectedMonth,
      workplaceId: _workplaceId,
      isRussian: isRu,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isRu
                ? 'Сводка скопирована в буфер обмена.'
                : 'Summary copied to clipboard.',
          ),
        ),
      );
    }
  }

  String _taxModeLabel(TaxMode mode, bool isRu) => switch (mode) {
    TaxMode.none => isRu ? 'Без налога' : 'None',
    TaxMode.ndfl13 => isRu ? 'НДФЛ 13%' : 'Tax 13%',
    TaxMode.selfEmployed4 => isRu ? 'НПД 4%' : 'SE 4%',
    TaxMode.selfEmployed6 => isRu ? 'НПД 6%' : 'SE 6%',
    TaxMode.custom => isRu ? 'Свой %' : 'Custom %',
  };

  IconData _taxModeIcon(TaxMode mode) => switch (mode) {
    TaxMode.none => Icons.money_off_csred_outlined,
    TaxMode.ndfl13 => Icons.account_balance_outlined,
    TaxMode.selfEmployed4 => Icons.person_outline_rounded,
    TaxMode.selfEmployed6 => Icons.business_center_outlined,
    TaxMode.custom => Icons.tune_rounded,
  };

  String _taxModeBadge(TaxMode mode, PaymentSettings payment) => switch (mode) {
    TaxMode.none => '0%',
    TaxMode.ndfl13 => '13%',
    TaxMode.selfEmployed4 => '4%',
    TaxMode.selfEmployed6 => '6%',
    TaxMode.custom =>
      '${payment.taxPercent.toStringAsFixed(payment.taxPercent % 1 == 0 ? 0 : 1)}%',
  };

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(appControllerProvider);
    final style = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;

    return asyncState.when(
      loading: () => const SizedBox(
        height: 220,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (err, _) => SizedBox(
        height: 220,
        child: Center(child: Text(err.toString())),
      ),
      data: (state) {
        final multiWp = state.settings.featureModules.multiWorkplaceEnabled;
        if (!_initializedWorkplace) {
          _initializedWorkplace = true;
          _workplaceId = multiWp ? state.settings.activeWorkplaceId : null;
        }
        if (!multiWp) {
          _workplaceId = null;
        }
        final isRu = state.settings.language == AppLanguage.russian;
        final hidden = state.settings.privacyHidden;
        final workplaces = state.workplaces.where((w) => !w.archived).toList();
        if (_workplaceId != null &&
            !workplaces.any((w) => w.id == _workplaceId)) {
          _workplaceId = null;
        }
        final selectedWp = _workplaceId == null
            ? null
            : workplaces.where((w) => w.id == _workplaceId).firstOrNull;

        const finance = FinanceService();
        const reportService = ReportService();
        final payment = finance.paymentForWorkplace(state, _workplaceId);
        final summary = reportService.summarizeMonth(
          state,
          _selectedMonth,
          workplaceId: _workplaceId,
        );
        final taxLabel = (_workplaceId == null && multiWp && workplaces.isNotEmpty)
            ? (isRu ? 'Налог (итого)' : 'Tax (total)')
            : (isRu
                  ? 'Налог (${payment.effectiveTaxPercent.toStringAsFixed(payment.effectiveTaxPercent % 1 == 0 ? 0 : 1)}%)'
                  : 'Tax (${payment.effectiveTaxPercent.toStringAsFixed(payment.effectiveTaxPercent % 1 == 0 ? 0 : 1)}%)');
        final showExpenses =
            state.settings.featureModules.expensesEnabled &&
            summary.expensesMinor > 0;
        final mask = '•••• ${summary.currency.symbol}';

        final monthTitle = DateFormat(
          'LLLL yyyy',
          isRu ? 'ru_RU' : 'en_US',
        ).format(_selectedMonth);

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
                        Icons.description_outlined,
                        size: 22,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isRu ? 'Отчёты и налоги' : 'Reports & Tax',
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
                  // Month switcher
                  CraftCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.chevron_left_rounded),
                          onPressed: () => setState(() {
                            _selectedMonth = DateTime(
                              _selectedMonth.year,
                              _selectedMonth.month - 1,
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
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.chevron_right_rounded),
                          onPressed: () => setState(() {
                            _selectedMonth = DateTime(
                              _selectedMonth.year,
                              _selectedMonth.month + 1,
                              1,
                            );
                          }),
                        ),
                      ],
                    ),
                  ),
                  if (multiWp && workplaces.isNotEmpty) ...[
                    SizedBox(height: style.elementGap),
                    CraftCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      onTap: () async {
                        final picked = await showCraftSelectorSheet<String>(
                          context: context,
                          title: isRu ? 'Место работы' : 'Workplace',
                          items: [
                            CraftOptionItem<String>(
                              value: _allWorkplacesSentinel,
                              title: isRu ? 'Все места' : 'All workplaces',
                              subtitle: isRu
                                  ? 'Сводка по всем рабочим точкам'
                                  : 'Combined summary across all workplaces',
                              icon: Icons.all_inclusive_rounded,
                            ),
                            for (final wp in workplaces)
                              CraftOptionItem<String>(
                                value: wp.id,
                                title: wp.name,
                                accentColor: Color(wp.colorValue),
                              ),
                          ],
                          selectedValue:
                              _workplaceId ?? _allWorkplacesSentinel,
                          searchable: workplaces.length > 5,
                          isRussian: isRu,
                        );
                        if (!mounted || picked == null) return;
                        setState(() {
                          _workplaceId = picked == _allWorkplacesSentinel
                              ? null
                              : picked;
                        });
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
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                          Flexible(
                            child: Text(
                              selectedWp?.name ??
                                  (isRu ? 'Все места' : 'All workplaces'),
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
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ],
                  SizedBox(height: style.elementGap),
                  Text(
                    isRu ? 'Налоговый режим' : 'Tax mode',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  CraftInlineSelectorGrid<TaxMode>(
                    columns: 2,
                    compact: true,
                    selectedValue: payment.taxMode,
                    items: [
                      for (final mode in TaxMode.values)
                        CraftOptionItem<TaxMode>(
                          value: mode,
                          title: _taxModeLabel(mode, isRu),
                          icon: _taxModeIcon(mode),
                          badge: _taxModeBadge(mode, payment),
                          accentColor: mode == TaxMode.none
                              ? scheme.onSurfaceVariant
                              : scheme.primary,
                        ),
                    ],
                    onChanged: (mode) {
                      if (mode == TaxMode.custom) {
                        _promptCustomTaxPercent(state, payment, isRu);
                      } else {
                        _updateTaxMode(state, mode);
                      }
                    },
                  ),
                  SizedBox(height: style.elementGap),
                  CraftCard(
                    elevated: true,
                    child: Column(
                      children: [
                        _SummaryRow(
                          label: isRu ? 'Начислено (gross)' : 'Gross',
                          value: _formatMoney(
                            summary.grossMinor,
                            currency: summary.currency,
                            isRu: isRu,
                          ),
                          hidden: hidden,
                          mask: mask,
                        ),
                        const Divider(height: 16),
                        _SummaryRow(
                          label: taxLabel,
                          value: _formatMoney(
                            summary.taxMinor,
                            currency: summary.currency,
                            isRu: isRu,
                          ),
                          hidden: hidden,
                          mask: mask,
                          valueColor: scheme.error,
                        ),
                        const Divider(height: 16),
                        _SummaryRow(
                          label: isRu ? 'На руки (net)' : 'Net',
                          value: _formatMoney(
                            summary.netMinor,
                            currency: summary.currency,
                            isRu: isRu,
                          ),
                          hidden: hidden,
                          mask: mask,
                          emphasize: true,
                        ),
                        if (showExpenses) ...[
                          const Divider(height: 16),
                          _SummaryRow(
                            label: isRu ? 'Рабочие расходы' : 'Work expenses',
                            value: _formatMoney(
                              summary.expensesMinor,
                              currency: summary.currency,
                              isRu: isRu,
                            ),
                            hidden: hidden,
                            mask: mask,
                            valueColor: scheme.error,
                          ),
                          const SizedBox(height: 6),
                          _SummaryRow(
                            label: isRu
                                ? 'Чистыми после расходов'
                                : 'Net after expenses',
                            value: _formatMoney(
                              summary.netAfterExpensesMinor,
                              currency: summary.currency,
                              isRu: isRu,
                            ),
                            hidden: hidden,
                            mask: mask,
                            emphasize: true,
                          ),
                        ],
                        const Divider(height: 16),
                        _SummaryRow(
                          label: isRu ? 'Всего выплачено' : 'Total paid',
                          value: _formatMoney(
                            summary.totalPaidMinor,
                            currency: summary.currency,
                            isRu: isRu,
                          ),
                          hidden: hidden,
                          mask: mask,
                        ),
                        const SizedBox(height: 8),
                        _SummaryRow(
                          label: isRu ? 'К выдаче' : 'Remaining due',
                          value: _formatMoney(
                            summary.totalDueMinor,
                            currency: summary.currency,
                            isRu: isRu,
                          ),
                          hidden: hidden,
                          mask: mask,
                          emphasize: true,
                          valueColor: scheme.primary,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: style.elementGap),
                  CraftCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          isRu ? 'Аванс и Зарплата' : 'Advance & Salary',
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: style.headingWeight,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _SummaryRow(
                          label: isRu ? 'Аванс (расчёт)' : 'Advance (est.)',
                          value: _formatMoney(
                            summary.estimatedAdvanceMinor,
                            currency: summary.currency,
                            isRu: isRu,
                          ),
                          hidden: hidden,
                          mask: mask,
                        ),
                        const SizedBox(height: 6),
                        _SummaryRow(
                          label: isRu ? 'Выплачено аванса' : 'Advance paid',
                          value: _formatMoney(
                            summary.advancePaidMinor,
                            currency: summary.currency,
                            isRu: isRu,
                          ),
                          hidden: hidden,
                          mask: mask,
                        ),
                        const SizedBox(height: 6),
                        _SummaryRow(
                          label: isRu ? 'Остаток аванса' : 'Advance due',
                          value: _formatMoney(
                            summary.advanceDueMinor,
                            currency: summary.currency,
                            isRu: isRu,
                          ),
                          hidden: hidden,
                          mask: mask,
                          emphasize: summary.advanceDueMinor > 0,
                          valueColor: summary.advanceDueMinor > 0
                              ? scheme.error
                              : scheme.primary,
                        ),
                        const Divider(height: 18),
                        _SummaryRow(
                          label: isRu ? 'Зарплата (расчёт)' : 'Salary (est.)',
                          value: _formatMoney(
                            summary.estimatedSalaryMinor,
                            currency: summary.currency,
                            isRu: isRu,
                          ),
                          hidden: hidden,
                          mask: mask,
                        ),
                        const SizedBox(height: 6),
                        _SummaryRow(
                          label: isRu ? 'Выплачено зарплаты' : 'Salary paid',
                          value: _formatMoney(
                            summary.salaryPaidMinor,
                            currency: summary.currency,
                            isRu: isRu,
                          ),
                          hidden: hidden,
                          mask: mask,
                        ),
                        const SizedBox(height: 6),
                        _SummaryRow(
                          label: isRu ? 'Остаток зарплаты' : 'Salary due',
                          value: _formatMoney(
                            summary.salaryDueMinor,
                            currency: summary.currency,
                            isRu: isRu,
                          ),
                          hidden: hidden,
                          mask: mask,
                          emphasize: true,
                          valueColor: scheme.primary,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: style.sectionGap),
                  if (_busy)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: CraftButton(
                                label: 'CSV',
                                icon: Icons.table_chart_outlined,
                                secondary: true,
                                expand: true,
                                onPressed: () => _exportCsv(state, isRu),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: CraftButton(
                                label: isRu ? 'PDF листок' : 'PDF payslip',
                                icon: Icons.picture_as_pdf_outlined,
                                expand: true,
                                onPressed: () => _exportPdf(state, isRu),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        CraftButton(
                          label: isRu ? 'Копировать сводку' : 'Copy summary',
                          icon: Icons.copy_all_rounded,
                          secondary: true,
                          expand: true,
                          onPressed: () => _copySummary(state, isRu),
                        ),
                      ],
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

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    required this.hidden,
    required this.mask,
    this.emphasize = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool hidden;
  final String mask;
  final bool emphasize;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: emphasize ? scheme.onSurface : scheme.onSurfaceVariant,
              fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: CraftMoneyText(
            value,
            hidden: hidden,
            mask: mask,
            style:
                (emphasize
                        ? theme.textTheme.titleMedium
                        : theme.textTheme.bodyLarge)
                    ?.copyWith(
                      color: valueColor ?? scheme.onSurface,
                      fontWeight: emphasize ? FontWeight.w800 : FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
          ),
        ),
      ],
    );
  }
}
