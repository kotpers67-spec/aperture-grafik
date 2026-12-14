import 'dart:io';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'finance_service.dart';
import 'models.dart';

class ReportService {
  const ReportService({this.finance = const FinanceService()});

  final FinanceService finance;

  String buildCsv(
    AppState state,
    DateTime month, {
    String? workplaceId,
    bool isRussian = true,
  }) {
    final targetMonth = DateTime(month.year, month.month, 1);
    final shifts = _monthShifts(state, targetMonth, workplaceId: workplaceId);
    final payouts = _monthPayouts(state, targetMonth, workplaceId: workplaceId);
    final payment = finance.paymentForWorkplace(state, workplaceId);

    final grossMinor = shifts.fold<int>(0, (s, e) => s + e.earningsMinor);
    final tax = finance.calculateTax(grossMinor, payment);
    final paidMinor = payouts.fold<int>(0, (s, e) => s + e.amountMinor);
    final dueMinor = (tax.netMinor - paidMinor) < 0 ? 0 : (tax.netMinor - paidMinor);

    final buf = StringBuffer('\uFEFF');
    final dateFmt = DateFormat('yyyy-MM-dd');

    if (isRussian) {
      buf.writeln('Тип,Дата,Категория,Часы,Выручка (₽),Чаевые (₽),Премия (₽),Штраф (₽),Итого (₽),Комментарий');
    } else {
      buf.writeln('Type,Date,Category,Hours,Revenue (RUB),Tips (RUB),Bonus (RUB),Penalty (RUB),Total (RUB),Comment');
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
      buf.writeln('Сводка,Значение (₽)');
      buf.writeln('Начислено (gross),${_minorToStr(tax.grossMinor)}');
      buf.writeln('Налог,${_minorToStr(tax.taxMinor)}');
      buf.writeln('На руки (net),${_minorToStr(tax.netMinor)}');
      buf.writeln('Выплачено,${_minorToStr(paidMinor)}');
      buf.writeln('К выдаче,${_minorToStr(dueMinor)}');
    } else {
      buf.writeln('Summary,Amount (RUB)');
      buf.writeln('Gross,${_minorToStr(tax.grossMinor)}');
      buf.writeln('Tax,${_minorToStr(tax.taxMinor)}');
      buf.writeln('Net,${_minorToStr(tax.netMinor)}');
      buf.writeln('Paid,${_minorToStr(paidMinor)}');
      buf.writeln('Remaining due,${_minorToStr(dueMinor)}');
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
    final payment = finance.paymentForWorkplace(state, workplaceId);

    final grossMinor = shifts.fold<int>(0, (s, e) => s + e.earningsMinor);
    final tax = finance.calculateTax(grossMinor, payment);
    final paidMinor = payouts.fold<int>(0, (s, e) => s + e.amountMinor);
    final dueMinor = (tax.netMinor - paidMinor) < 0 ? 0 : (tax.netMinor - paidMinor);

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
                  _pdfCell(_moneyPdf(tax.grossMinor, hasUnicode)),
                  _pdfCell(_moneyPdf(tax.taxMinor, hasUnicode)),
                  _pdfCell(_moneyPdf(paidMinor, hasUnicode)),
                  _pdfCell(_moneyPdf(dueMinor, hasUnicode), bold: true),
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
                      _pdfCell(_moneyPdf(shift.revenueMinor, hasUnicode)),
                      _pdfCell(_moneyPdf(shift.earningsMinor, hasUnicode)),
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
                      _pdfCell(_moneyPdf(payout.amountMinor, hasUnicode)),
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
    final list = state.shifts.where((s) {
      if (workplaceId != null && s.workplaceId != workplaceId) return false;
      return s.date.year == month.year && s.date.month == month.month;
    }).toList()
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
      return p.date.year == month.year && p.date.month == month.month;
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

  String _moneyPdf(int minor, bool hasUnicode) {
    final formatted = (minor / 100.0).toStringAsFixed(2);
    return hasUnicode ? '$formatted ₽' : '$formatted RUB';
  }

  String _csvCell(String raw) {
    final escaped = raw.replaceAll('"', '""');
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
      '₽': 'RUB', '•': '-',
    };
    final out = StringBuffer();
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      out.write(map[ch] ?? (rune <= 0xFF ? ch : '?'));
    }
    return out.toString();
  }
}
