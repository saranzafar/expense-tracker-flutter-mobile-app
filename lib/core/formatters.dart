import 'package:intl/intl.dart';

import 'currency.dart';

final _date = DateFormat('d MMM yyyy');
final _dayHeader = DateFormat('EEE, d MMM');
final _shortDate = DateFormat('d MMM');

String formatMoneyWith(int minor, CurrencyOption c) => formatMoney(minor, c);

String formatMoneySignedWith(int minor, CurrencyOption c,
        {required bool negative}) =>
    formatMoneySigned(minor, c, negative: negative);

String formatDate(DateTime d) => _date.format(d);
String formatDayHeader(DateTime d) => _dayHeader.format(d);
String formatShortDate(DateTime d) => _shortDate.format(d);

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// "just now", "5m ago", "2h ago", "3d ago", "2mo ago".
String timeAgo(DateTime t, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes}m ago';
  if (d.inHours < 24) return '${d.inHours}h ago';
  if (d.inDays < 30) return '${d.inDays}d ago';
  return '${(d.inDays / 30).floor()}mo ago';
}
