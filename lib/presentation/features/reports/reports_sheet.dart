import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../application/app_controller.dart';
import '../../../core/formatting/currency_formatter.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/models.dart';
import '../../../domain/report_service.dart';
import '../../../shared/widgets/craft_surface.dart';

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
    if (_workplaceId != null) {
      final wp = state.workplaces
          .where((w) => w.id == _workplaceId)
          .firstOrNull;
      if (wp != null) {
        await notifier.saveWorkplace(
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
        return;
      }
    }
    await notifier.updatePayment(
      state.payment.copyWith(
        taxMode: mode,
        taxPercent: customPercent ?? state.payment.taxPercent,
      ),
    );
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
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isRu ? 'Ставка налога (%)' : 'Tax rate (%)'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
              final parsed =
                  double.tryParse(ctrl.text.trim().replaceAll(',', '.')) ?? 0;
              Navigator.pop(ctx, parsed.clamp(0.0, 60.0));
            },
            child: Text(isRu ? 'Сохранить' : 'Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null) {
      await _updateTaxMode(state, TaxMode.custom, customPercent: result);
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
        if (!_initializedWorkplace) {
          _initializedWorkplace = true;
          _workplaceId = state.settings.activeWorkplaceId;
        }
        final isRu = state.settings.language == AppLanguage.russian;
        final hidden = state.settings.privacyHidden;
        final workplaces = state.workplaces.where((w) => !w.archived).toList();
        if (_workplaceId != null &&
            !workplaces.any((w) => w.id == _workplaceId)) {
          _workplaceId = null;
        }

        const finance = FinanceService();
        const reportService = ReportService();
        final payment = finance.paymentForWorkplace(state, _workplaceId);
        final summary = reportService.summarizeMonth(
          state,
          _selectedMonth,
          workplaceId: _workplaceId,
        );

        final monthTitle = DateFormat(
          'LLLL yyyy',
          isRu ? 'ru_RU' : 'en_US',
        ).format(_selectedMonth);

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
                  if (workplaces.isNotEmpty) ...[
                    SizedBox(height: style.elementGap),
                    DropdownButtonFormField<String?>(
                      initialValue: _workplaceId,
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
                      onChanged: (val) => setState(() => _workplaceId = val),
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
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final mode in TaxMode.values)
                        ChoiceChip(
                          label: Text(_taxModeLabel(mode, isRu)),
                          selected: payment.taxMode == mode,
                          onSelected: (_) {
                            if (mode == TaxMode.custom) {
                              _promptCustomTaxPercent(state, payment, isRu);
                            } else {
                              _updateTaxMode(state, mode);
                            }
                          },
                        ),
                    ],
                  ),
                  SizedBox(height: style.elementGap),
                  CraftCard(
                    elevated: true,
                    child: Column(
                      children: [
                        _SummaryRow(
                          label: isRu ? 'Начислено (gross)' : 'Gross',
                          value: _formatMoney(summary.grossMinor, currency: summary.currency, isRu: isRu),
                          hidden: hidden,
                        ),
                        const Divider(height: 16),
                        _SummaryRow(
                          label: isRu
                              ? 'Налог (${payment.effectiveTaxPercent.toStringAsFixed(payment.effectiveTaxPercent % 1 == 0 ? 0 : 1)}%)'
                              : 'Tax (${payment.effectiveTaxPercent.toStringAsFixed(payment.effectiveTaxPercent % 1 == 0 ? 0 : 1)}%)',
                          value: _formatMoney(summary.taxMinor, currency: summary.currency, isRu: isRu),
                          hidden: hidden,
                          valueColor: scheme.error,
                        ),
                        const Divider(height: 16),
                        _SummaryRow(
                          label: isRu ? 'На руки (net)' : 'Net',
                          value: _formatMoney(summary.netMinor, currency: summary.currency, isRu: isRu),
                          hidden: hidden,
                          emphasize: true,
                        ),
                        if (summary.expensesMinor > 0) ...[
                          const Divider(height: 16),
                          _SummaryRow(
                            label: isRu ? 'Рабочие расходы' : 'Work expenses',
                            value: _formatMoney(summary.expensesMinor, currency: summary.currency, isRu: isRu),
                            hidden: hidden,
                            valueColor: scheme.error,
                          ),
                          const SizedBox(height: 6),
                          _SummaryRow(
                            label: isRu ? 'Чистыми после расходов' : 'Net after expenses',
                            value: _formatMoney(summary.netAfterExpensesMinor, currency: summary.currency, isRu: isRu),
                            hidden: hidden,
                            emphasize: true,
                          ),
                        ],
                        const Divider(height: 16),
                        _SummaryRow(
                          label: isRu ? 'Всего выплачено' : 'Total paid',
                          value: _formatMoney(summary.totalPaidMinor, currency: summary.currency, isRu: isRu),
                          hidden: hidden,
                        ),
                        const SizedBox(height: 8),
                        _SummaryRow(
                          label: isRu ? 'К выдаче' : 'Remaining due',
                          value: _formatMoney(summary.totalDueMinor, currency: summary.currency, isRu: isRu),
                          hidden: hidden,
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
    this.emphasize = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool hidden;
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
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: emphasize ? scheme.onSurface : scheme.onSurfaceVariant,
              fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 12),
        CraftMoneyText(
          value,
          hidden: hidden,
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
      ],
    );
  }
}
