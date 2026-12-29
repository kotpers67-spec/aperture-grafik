import 'dart:io';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'finance_service.dart';
import 'models.dart';

class MonthPayrollSummary {
  const MonthPayrollSummary({
    required this.month,
    required this.shiftsCount,
    required this.totalHours,
    required this.grossMinor,
    required this.taxMinor,
    required this.netMinor,
    required this.estimatedAdvanceMinor,
    required this.advancePaidMinor,
    required this.advanceDueMinor,
    required this.estimatedSalaryMinor,
    required this.salaryPaidMinor,
    required this.salaryDueMinor,
    required this.totalPaidMinor,
    required this.totalDueMinor,
    required this.tipsMinor,
    required this.bonusMinor,
    required this.penaltyMinor,
    required this.expensesMinor,
    required this.netAfterExpensesMinor,
    required this.currency,
  });

  final DateTime month;
  final int shiftsCount;
  final double totalHours;
  final int grossMinor;
  final int taxMinor;
  final int netMinor;
  final int estimatedAdvanceMinor;
  final int advancePaidMinor;
  final int advanceDueMinor;
  final int estimatedSalaryMinor;
  final int salaryPaidMinor;
  final int salaryDueMinor;
  final int totalPaidMinor;
  final int totalDueMinor;
  final int tipsMinor;
  final int bonusMinor;
  final int penaltyMinor;
  final int expensesMinor;
  final int netAfterExpensesMinor;
  final Currency currency;
}

class ReportService {
  const ReportService({this.finance = const FinanceService()});

  final FinanceService finance;

  MonthPayrollSummary summarizeMonth(
    AppState state,
    DateTime month, {
    String? workplaceId,
  }) {
    final targetMonth = DateTime(month.year, month.month, 1);
    final shifts = _monthShifts(state, targetMonth, workplaceId: workplaceId);
    final payouts = _monthPayouts(state, targetMonth, workplaceId: workplaceId);
    final payment = finance.paymentForWorkplace(state, workplaceId);

    final rawEarningsMinor = shifts.fold<int>(0, (s, e) => s + e.earningsMinor);
    final TaxBreakdown tax;
    if (workplaceId != null) {
      tax = finance.calculateShiftEarningsTax(rawEarningsMinor, payment);
    } else {
      final byWp = <String?, int>{};
      for (final s in shifts) {
        byWp[s.workplaceId] = (byWp[s.workplaceId] ?? 0) + s.earningsMinor;
      }
      var sumGross = 0;
      var sumTax = 0;
      var sumNet = 0;
      for (final entry in byWp.entries) {
        final wpPay = finance.paymentForWorkplace(state, entry.key);
        final tb = finance.calculateShiftEarningsTax(entry.value, wpPay);
        sumGross += tb.grossMinor;
        sumTax += tb.taxMinor;
        sumNet += tb.netMinor;
      }
      tax = TaxBreakdown(
        grossMinor: sumGross,
        taxMinor: sumTax,
        netMinor: sumNet,
      );
    }
    final totalHours = shifts
        .where((s) => s.kind.isWorking)
        .fold<double>(0, (s, e) => s + e.durationHours);
    final tipsMinor = shifts.fold<int>(0, (s, e) => s + e.tipsMinor);
    final bonusMinor = shifts.fold<int>(0, (s, e) => s + e.bonusMinor);
    final penaltyMinor = shifts.fold<int>(0, (s, e) => s + e.penaltyMinor);
    final expensesMinor = state.settings.featureModules.expensesEnabled
        ? finance.totalExpensesMinor(
            state,
            targetMonth,
            workplaceId: workplaceId,
          )
        : 0;
    final netAfterExpensesMinor = (tax.netMinor - expensesMinor) < 0
        ? 0
        : (tax.netMinor - expensesMinor);

    // Расчётный аванс применим только для цикла «2 раза в месяц».
    final int estimatedAdvanceMinor;
    if (payment.payoutCycle != PayoutCycle.twiceMonthly) {
      estimatedAdvanceMinor = 0;
    } else {
      estimatedAdvanceMinor = _estimateAdvanceForMonth(
        shifts,
        payment,
        tax.netMinor,
      );
    }

    final advancePaidMinor = payouts
        .where((p) => p.kind == PayoutKind.advance)
        .fold<int>(0, (s, p) => s + p.amountMinor);
    final salaryPaidMinor = payouts
        .where((p) => p.kind == PayoutKind.salary)
        .fold<int>(0, (s, p) => s + p.amountMinor);

    final advanceDueMinor = (estimatedAdvanceMinor - advancePaidMinor) < 0
        ? 0
        : (estimatedAdvanceMinor - advancePaidMinor);

    // Расчётная зарплата = на руки за месяц минус учтённый аванс
    final deductedAdvance = advancePaidMinor > 0
        ? advancePaidMinor
        : estimatedAdvanceMinor;
    final estimatedSalaryMinor = (tax.netMinor - deductedAdvance) < 0
        ? 0
        : (tax.netMinor - deductedAdvance);
    final salaryDueMinor = (estimatedSalaryMinor - salaryPaidMinor) < 0
        ? 0
        : (estimatedSalaryMinor - salaryPaidMinor);

    final totalPaidMinor = advancePaidMinor + salaryPaidMinor;
    final totalDueMinor = (tax.netMinor - totalPaidMinor) < 0
        ? 0
        : (tax.netMinor - totalPaidMinor);

    return MonthPayrollSummary(
      month: targetMonth,
      shiftsCount: shifts.length,
      totalHours: totalHours,
      grossMinor: tax.grossMinor,
      taxMinor: tax.taxMinor,
      netMinor: tax.netMinor,
      estimatedAdvanceMinor: estimatedAdvanceMinor,
      advancePaidMinor: advancePaidMinor,
      advanceDueMinor: advanceDueMinor,
      estimatedSalaryMinor: estimatedSalaryMinor,
      salaryPaidMinor: salaryPaidMinor,
      salaryDueMinor: salaryDueMinor,
      totalPaidMinor: totalPaidMinor,
      totalDueMinor: totalDueMinor,
      tipsMinor: tipsMinor,
      bonusMinor: bonusMinor,
      penaltyMinor: penaltyMinor,
      expensesMinor: expensesMinor,
      netAfterExpensesMinor: netAfterExpensesMinor,
      currency: state.settings.currency,
    );
  }

  int _estimateAdvanceForMonth(
    List<Shift> shifts,
    PaymentSettings payment,
    int netMonthEarningsMinor,
  ) {
    switch (payment.advanceMode) {
      case AdvanceCalculationMode.percent:
        return (netMonthEarningsMinor * (payment.advancePercent.clamp(0, 100) / 100.0))
            .round();
      case AdvanceCalculationMode.shiftsWorked:
      case AdvanceCalculationMode.hourly:
        final periodRaw = shifts
            .where((s) => s.date.day <= payment.advanceDay)
            .fold<int>(0, (sum, s) => sum + s.earningsMinor);
        return finance.calculateShiftEarningsTax(periodRaw, payment).netMinor;
      case AdvanceCalculationMode.fixedAmount:
        return payment.fixedAdvanceMinor;
    }
  }

  String buildTextSummary(
    AppState state,
    DateTime month, {
    String? workplaceId,
    bool isRussian = true,
  }) {
    final s = summarizeMonth(state, month, workplaceId: workplaceId);
    final mStr = DateFormat('yyyy-MM').format(s.month);
    final sym = s.currency.symbol;
    final code = s.currency.code;
    if (isRussian) {
      return [
        'Aperture Grafik • Отчёт за $mStr',
        'Смен: ${s.shiftsCount} (${s.totalHours.toStringAsFixed(1)} ч)',
        'Начислено: ${_minorToStr(s.grossMinor)} $sym',
        if (s.taxMinor > 0) 'Налог: ${_minorToStr(s.taxMinor)} $sym',
        'На руки: ${_minorToStr(s.netMinor)} $sym',
        if (s.expensesMinor > 0)
          'Рабочие расходы: ${_minorToStr(s.expensesMinor)} $sym (чистыми: ${_minorToStr(s.netAfterExpensesMinor)} $sym)',
        '--- Аванс ---',
        'Расчётный аванс: ${_minorToStr(s.estimatedAdvanceMinor)} $sym',
        'Выплачено аванса: ${_minorToStr(s.advancePaidMinor)} $sym',
        'Остаток аванса: ${_minorToStr(s.advanceDueMinor)} $sym',
        '--- Зарплата ---',
        'Расчётная зарплата: ${_minorToStr(s.estimatedSalaryMinor)} $sym',
        'Выплачено зарплаты: ${_minorToStr(s.salaryPaidMinor)} $sym',
        'Остаток зарплаты: ${_minorToStr(s.salaryDueMinor)} $sym',
        '--- Итого ---',
        'Всего выплачено: ${_minorToStr(s.totalPaidMinor)} $sym',
        'К выдаче: ${_minorToStr(s.totalDueMinor)} $sym',
      ].join('\n');
    }
    return [
      'Aperture Grafik • Report $mStr',
      'Shifts: ${s.shiftsCount} (${s.totalHours.toStringAsFixed(1)} h)',
      'Gross: ${_minorToStr(s.grossMinor)} $code',
      if (s.taxMinor > 0) 'Tax: ${_minorToStr(s.taxMinor)} $code',
      'Net: ${_minorToStr(s.netMinor)} $code',
      if (s.expensesMinor > 0)
        'Work expenses: ${_minorToStr(s.expensesMinor)} $code (net after: ${_minorToStr(s.netAfterExpensesMinor)} $code)',
      '--- Advance ---',
      'Estimated advance: ${_minorToStr(s.estimatedAdvanceMinor)} $code',
      'Advance paid: ${_minorToStr(s.advancePaidMinor)} $code',
      'Advance due: ${_minorToStr(s.advanceDueMinor)} $code',
      '--- Salary ---',
      'Estimated salary: ${_minorToStr(s.estimatedSalaryMinor)} $code',
      'Salary paid: ${_minorToStr(s.salaryPaidMinor)} $code',
      'Salary due: ${_minorToStr(s.salaryDueMinor)} $code',
      '--- Total ---',
      'Total paid: ${_minorToStr(s.totalPaidMinor)} $code',
      'Remaining due: ${_minorToStr(s.totalDueMinor)} $code',
    ].join('\n');
  }

  String buildCsv(
    AppState state,
    DateTime month, {
    String? workplaceId,
    bool isRussian = true,
  }) {
    final targetMonth = DateTime(month.year, month.month, 1);
    final shifts = _monthShifts(state, targetMonth, workplaceId: workplaceId);
    final payouts = _monthPayouts(state, targetMonth, workplaceId: workplaceId);
    final summary = summarizeMonth(state, targetMonth, workplaceId: workplaceId);

    final buf = StringBuffer('\uFEFF');
    final dateFmt = DateFormat('yyyy-MM-dd');

    final sym = summary.currency.symbol;
    final code = summary.currency.code;
    if (isRussian) {
      buf.writeln('Тип,Дата,Категория,Часы,Выручка ($sym),Чаевые ($sym),Премия ($sym),Штраф ($sym),Итого ($sym),Комментарий');
    } else {
      buf.writeln('Type,Date,Category,Hours,Revenue ($code),Tips ($code),Bonus ($code),Penalty ($code),Total ($code),Comment');
    }

    for (final shift in shifts) {
      final type = isRussian ? 'Смена' : 'Shift';
      final category = _shiftKindLabel(shift.kind, isRussian);
      buf.writeln([
        _csvCell(type),
        _csvCell(dateFmt.format(shift.date)),
        _csvCell(category),
        shift.kind.isWorking ? shift.durationHours.toStringAsFixed(2) : '0.00',
        _minorToStr(shift.revenueMinor),
        _minorToStr(shift.tipsMinor),
        _minorToStr(shift.bonusMinor),
        _minorToStr(shift.penaltyMinor),
        _minorToStr(shift.earningsMinor),
        _csvCell(shift.comment),
      ].join(','));
    }

    for (final payout in payouts) {
      final type = isRussian ? 'Выплата' : 'Payout';
      final category = payout.kind == PayoutKind.advance
          ? (isRussian ? 'Аванс' : 'Advance')
          : (isRussian ? 'Зарплата' : 'Salary');
      buf.writeln([
        _csvCell(type),
        _csvCell(dateFmt.format(payout.date)),
        _csvCell(category),
        '0.00',
        '0.00',
        '0.00',
        '0.00',
        '0.00',
        _minorToStr(payout.amountMinor),
        _csvCell(payout.comment),
      ].join(','));
    }

    buf.writeln();
    if (isRussian) {
      buf.writeln('Сводка,Значение ($sym)');
      buf.writeln('Начислено (gross),${_minorToStr(summary.grossMinor)}');
      buf.writeln('Налог,${_minorToStr(summary.taxMinor)}');
      buf.writeln('На руки (net),${_minorToStr(summary.netMinor)}');
      if (summary.expensesMinor > 0) {
        buf.writeln('Рабочие расходы,${_minorToStr(summary.expensesMinor)}');
        buf.writeln('Чистыми после расходов,${_minorToStr(summary.netAfterExpensesMinor)}');
      }
      buf.writeln('Расчётный аванс,${_minorToStr(summary.estimatedAdvanceMinor)}');
      buf.writeln('Выплачено аванса,${_minorToStr(summary.advancePaidMinor)}');
      buf.writeln('Остаток аванса,${_minorToStr(summary.advanceDueMinor)}');
      buf.writeln('Расчётная зарплата,${_minorToStr(summary.estimatedSalaryMinor)}');
      buf.writeln('Выплачено зарплаты,${_minorToStr(summary.salaryPaidMinor)}');
      buf.writeln('Остаток зарплаты,${_minorToStr(summary.salaryDueMinor)}');
      buf.writeln('Всего выплачено,${_minorToStr(summary.totalPaidMinor)}');
      buf.writeln('К выдаче,${_minorToStr(summary.totalDueMinor)}');
    } else {
      buf.writeln('Summary,Amount ($code)');
      buf.writeln('Gross,${_minorToStr(summary.grossMinor)}');
      buf.writeln('Tax,${_minorToStr(summary.taxMinor)}');
      buf.writeln('Net,${_minorToStr(summary.netMinor)}');
      if (summary.expensesMinor > 0) {
        buf.writeln('Work expenses,${_minorToStr(summary.expensesMinor)}');
        buf.writeln('Net after expenses,${_minorToStr(summary.netAfterExpensesMinor)}');
      }
      buf.writeln('Estimated advance,${_minorToStr(summary.estimatedAdvanceMinor)}');
      buf.writeln('Advance paid,${_minorToStr(summary.advancePaidMinor)}');
      buf.writeln('Advance due,${_minorToStr(summary.advanceDueMinor)}');
      buf.writeln('Estimated salary,${_minorToStr(summary.estimatedSalaryMinor)}');
      buf.writeln('Salary paid,${_minorToStr(summary.salaryPaidMinor)}');
      buf.writeln('Salary due,${_minorToStr(summary.salaryDueMinor)}');
      buf.writeln('Total paid,${_minorToStr(summary.totalPaidMinor)}');
      buf.writeln('Remaining due,${_minorToStr(summary.totalDueMinor)}');
    }

    return buf.toString();
  }

  Future<Uint8List> buildPdfPayslip(
    AppState state,
    DateTime month, {
    String? workplaceId,
    bool isRussian = true,
  }) async {
    final targetMonth = DateTime(month.year, month.month, 1);
    final shifts = _monthShifts(state, targetMonth, workplaceId: workplaceId);
    final payouts = _monthPayouts(state, targetMonth, workplaceId: workplaceId);
    final summary = summarizeMonth(state, targetMonth, workplaceId: workplaceId);

    final unicodeFont = await _loadSystemUnicodeFont();
    final hasUnicode = unicodeFont != null;
    final theme = hasUnicode
        ? pw.ThemeData.withFont(base: unicodeFont, bold: unicodeFont)
        : pw.ThemeData.base();

    String t(String ru, String en) {
      if (!isRussian) return en;
      return hasUnicode ? ru : _transliterate(ru);
    }

    String safeText(String raw) => hasUnicode ? raw : _transliterate(raw);

    final doc = pw.Document(theme: theme);
    final monthStr = DateFormat('yyyy-MM').format(targetMonth);
    final dateFmt = DateFormat('dd.MM.yyyy');

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    t('РАСЧЁТНЫЙ ЛИСТОК', 'PAYSLIP STATEMENT'),
                    style: pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    'Aperture Grafik • $monthStr',
                    style: const pw.TextStyle(
                      fontSize: 10,
                      color: PdfColors.grey700,
                    ),
                  ),
                ],
              ),
              pw.Text(
                dateFmt.format(DateTime.now()),
                style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Divider(thickness: 1.2, color: PdfColors.black),
          pw.SizedBox(height: 12),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.6),
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  _pdfCell(t('Начислено', 'Gross'), bold: true),
                  _pdfCell(t('Налог', 'Tax'), bold: true),
                  _pdfCell(t('Выплачено', 'Paid'), bold: true),
                  _pdfCell(t('К выдаче', 'Due'), bold: true),
                ],
              ),
              pw.TableRow(
                children: [
                  _pdfCell(_moneyPdf(summary.grossMinor, hasUnicode, summary.currency)),
                  _pdfCell(_moneyPdf(summary.taxMinor, hasUnicode, summary.currency)),
                  _pdfCell(_moneyPdf(summary.totalPaidMinor, hasUnicode, summary.currency)),
                  _pdfCell(_moneyPdf(summary.totalDueMinor, hasUnicode, summary.currency), bold: true),
                ],
              ),
            ],
          ),
          if (summary.expensesMinor > 0) ...[
            pw.SizedBox(height: 8),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.6),
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey100),
                  children: [
                    _pdfCell(t('На руки', 'Net'), bold: true),
                    _pdfCell(t('Рабочие расходы', 'Work expenses'), bold: true),
                    _pdfCell(
                      t('Чистыми после расходов', 'Net after expenses'),
                      bold: true,
                    ),
                  ],
                ),
                pw.TableRow(
                  children: [
                    _pdfCell(
                      _moneyPdf(summary.netMinor, hasUnicode, summary.currency),
                    ),
                    _pdfCell(
                      _moneyPdf(
                        summary.expensesMinor,
                        hasUnicode,
                        summary.currency,
                      ),
                    ),
                    _pdfCell(
                      _moneyPdf(
                        summary.netAfterExpensesMinor,
                        hasUnicode,
                        summary.currency,
                      ),
                      bold: true,
                    ),
                  ],
                ),
              ],
            ),
          ],
          pw.SizedBox(height: 12),
          pw.Text(
            t('Аванс и Зарплата', 'Advance & Salary'),
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.6),
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey100),
                children: [
                  _pdfCell(t('Часть выплаты', 'Payout part'), bold: true),
                  _pdfCell(t('Расчёт', 'Estimated'), bold: true),
                  _pdfCell(t('Выплачено', 'Paid'), bold: true),
                  _pdfCell(t('Остаток', 'Remaining'), bold: true),
                ],
              ),
              pw.TableRow(
                children: [
                  _pdfCell(t('Аванс', 'Advance'), bold: true),
                  _pdfCell(_moneyPdf(summary.estimatedAdvanceMinor, hasUnicode, summary.currency)),
                  _pdfCell(_moneyPdf(summary.advancePaidMinor, hasUnicode, summary.currency)),
                  _pdfCell(_moneyPdf(summary.advanceDueMinor, hasUnicode, summary.currency), bold: true),
                ],
              ),
              pw.TableRow(
                children: [
                  _pdfCell(t('Зарплата', 'Salary'), bold: true),
                  _pdfCell(_moneyPdf(summary.estimatedSalaryMinor, hasUnicode, summary.currency)),
                  _pdfCell(_moneyPdf(summary.salaryPaidMinor, hasUnicode, summary.currency)),
                  _pdfCell(_moneyPdf(summary.salaryDueMinor, hasUnicode, summary.currency), bold: true),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 18),
          pw.Text(
            t('Смены (${shifts.length})', 'Shifts (${shifts.length})'),
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          if (shifts.isEmpty)
            pw.Text(
              t('Нет записей за выбранный месяц.', 'No shifts recorded for this month.'),
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
            )
          else
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey100),
                  children: [
                    _pdfCell(t('Дата', 'Date'), bold: true),
                    _pdfCell(t('Тип', 'Kind'), bold: true),
                    _pdfCell(t('Часы', 'Hours'), bold: true),
                    _pdfCell(t('Выручка', 'Revenue'), bold: true),
                    _pdfCell(t('Итого', 'Earnings'), bold: true),
                  ],
                ),
                for (final shift in shifts)
                  pw.TableRow(
                    children: [
                      _pdfCell(dateFmt.format(shift.date)),
                      _pdfCell(safeText(_shiftKindLabel(shift.kind, isRussian))),
                      _pdfCell(
                        shift.kind.isWorking
                            ? shift.durationHours.toStringAsFixed(1)
                            : '0.0',
                      ),
                      _pdfCell(_moneyPdf(shift.revenueMinor, hasUnicode, summary.currency)),
                      _pdfCell(_moneyPdf(shift.earningsMinor, hasUnicode, summary.currency)),
                    ],
                  ),
              ],
            ),
          pw.SizedBox(height: 18),
          pw.Text(
            t('Выплаты (${payouts.length})', 'Payouts (${payouts.length})'),
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          if (payouts.isEmpty)
            pw.Text(
              t('Выплаты не зафиксированы.', 'No payouts recorded.'),
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
            )
          else
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey100),
                  children: [
                    _pdfCell(t('Дата', 'Date'), bold: true),
                    _pdfCell(t('Вид', 'Kind'), bold: true),
                    _pdfCell(t('Сумма', 'Amount'), bold: true),
                    _pdfCell(t('Комментарий', 'Comment'), bold: true),
                  ],
                ),
                for (final payout in payouts)
                  pw.TableRow(
                    children: [
                      _pdfCell(dateFmt.format(payout.date)),
                      _pdfCell(
                        payout.kind == PayoutKind.advance
                            ? t('Аванс', 'Advance')
                            : t('Зарплата', 'Salary'),
                      ),
                      _pdfCell(_moneyPdf(payout.amountMinor, hasUnicode, summary.currency)),
                      _pdfCell(safeText(payout.comment)),
                    ],
                  ),
              ],
            ),
        ],
      ),
    );

    return doc.save();
  }

  List<Shift> _monthShifts(
    AppState state,
    DateTime month, {
    String? workplaceId,
  }) {
    final list = finance
        .visibleShifts(state, workplaceId: workplaceId)
        .where((s) => s.date.year == month.year && s.date.month == month.month)
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return list;
  }

  List<Payout> _monthPayouts(
    AppState state,
    DateTime month, {
    String? workplaceId,
  }) {
    final list = state.payouts.where((p) {
      if (workplaceId != null && p.workplaceId != workplaceId) return false;
      final payment = finance.paymentForWorkplace(
        state,
        workplaceId ?? p.workplaceId,
      );
      final accrual = finance.payoutAccrualMonthFor(p, payment);
      return accrual.year == month.year && accrual.month == month.month;
    }).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return list;
  }

  String _shiftKindLabel(ShiftKind kind, bool isRussian) {
    switch (kind) {
      case ShiftKind.scheduled:
        return isRussian ? 'По графику' : 'Scheduled';
      case ShiftKind.extra:
        return isRussian ? 'Подработка' : 'Extra';
      case ShiftKind.sickLeave:
        return isRussian ? 'Больничный' : 'Sick leave';
      case ShiftKind.vacation:
        return isRussian ? 'Отпуск' : 'Vacation';
      case ShiftKind.dayOff:
        return isRussian ? 'Отгул' : 'Day off';
      case ShiftKind.swap:
        return isRussian ? 'Обмен' : 'Swap';
      case ShiftKind.missed:
        return isRussian ? 'Пропуск' : 'Missed';
    }
  }

  String _minorToStr(int minor) => (minor / 100.0).toStringAsFixed(2);

  String _moneyPdf(int minor, bool hasUnicode, Currency currency) {
    final formatted = (minor / 100.0).toStringAsFixed(2);
    return hasUnicode
        ? '$formatted ${currency.symbol}'
        : '$formatted ${currency.code}';
  }

  String _csvCell(String raw) {
    var safe = raw;
    final trimmed = safe.trimLeft();
    if (trimmed.isNotEmpty) {
      final first = trimmed[0];
      if (first == '=' ||
          first == '+' ||
          first == '-' ||
          first == '@' ||
          safe.startsWith('\t') ||
          safe.startsWith('\r')) {
        safe = "'$safe";
      }
    }
    final escaped = safe.replaceAll('"', '""');
    return '"$escaped"';
  }

  pw.Widget _pdfCell(String text, {bool bold = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
    child: pw.Text(
      text,
      style: pw.TextStyle(
        fontSize: 9,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      ),
    ),
  );

  Future<pw.Font?> _loadSystemUnicodeFont() async {
    const candidates = <String>[
      '/system/fonts/Roboto-Regular.ttf',
      '/system/fonts/NotoSans-Regular.ttf',
      r'C:\Windows\Fonts\arial.ttf',
      r'C:\Windows\Fonts\segoeui.ttf',
      '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
    ];
    for (final path in candidates) {
      try {
        final file = File(path);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          return pw.Font.ttf(bytes.buffer.asByteData());
        }
      } catch (_) {}
    }
    return null;
  }

  String _transliterate(String input) {
    const map = <String, String>{
      'А': 'A', 'Б': 'B', 'В': 'V', 'Г': 'G', 'Д': 'D', 'Е': 'E', 'Ё': 'Yo',
      'Ж': 'Zh', 'З': 'Z', 'И': 'I', 'Й': 'Y', 'К': 'K', 'Л': 'L', 'М': 'M',
      'Н': 'N', 'О': 'O', 'П': 'P', 'Р': 'R', 'С': 'S', 'Т': 'T', 'У': 'U',
      'Ф': 'F', 'Х': 'Kh', 'Ц': 'Ts', 'Ч': 'Ch', 'Ш': 'Sh', 'Щ': 'Sch',
      'Ъ': '', 'Ы': 'Y', 'Ь': '', 'Э': 'E', 'Ю': 'Yu', 'Я': 'Ya',
      'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'yo',
      'ж': 'zh', 'з': 'z', 'и': 'i', 'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm',
      'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u',
      'ф': 'f', 'х': 'kh', 'ц': 'ts', 'ч': 'ch', 'ш': 'sh', 'щ': 'sch',
      'ъ': '', 'ы': 'y', 'ь': '', 'э': 'e', 'ю': 'yu', 'я': 'ya',
      '₽': 'RUB', '₸': 'KZT', '₴': 'UAH', '€': 'EUR',
      '•': '-', '—': '-', '–': '-',
    };
    final out = StringBuffer();
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      out.write(map[ch] ?? (rune <= 0xFF ? ch : '?'));
    }
    return out.toString();
  }
}
