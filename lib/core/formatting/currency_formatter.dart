import 'package:intl/intl.dart';

import '../../domain/models.dart';

String formatMoneyMinor(
  int minor, {
  required Currency currency,
  required bool isRussian,
  bool showDecimalsIfWhole = false,
}) {
  final value = minor / 100.0;
  final hasDecimals = minor % 100 != 0;
  final locale = isRussian ? 'ru_RU' : 'en_US';
  final formatted = NumberFormat.currency(
    locale: locale,
    symbol: currency.symbol,
    decimalDigits: (showDecimalsIfWhole || hasDecimals) ? 2 : 0,
  ).format(value);
  return formatted;
}
