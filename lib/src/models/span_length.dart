/// How long a stretch of days is, said in its two largest calendar
/// units (유저 2026-11-29): the bars' lower right corner and the details'
/// date rows say it the same way. Pure Dart.
library;

/// A length in at most two units, the larger first; zero units unused.
typedef SpanLength = ({int years, int months, int weeks, int days});

/// [start]..[end] (both days included) in at most two units:
/// - under 7 days: days;
/// - under a month: weeks and days (`2주2일`, `2주`);
/// - a calendar month or more: months and weeks, or months and days when
///   less than a week is left (`1개월 2주`, `1개월 1일`);
/// - a year or more: years and months (`1년 1개월`, `1년`).
///
/// Null for a single day (or an end before the start): nothing to say.
SpanLength? spanLength(DateTime start, DateTime end) {
  final a = DateTime.utc(start.year, start.month, start.day);
  final b = DateTime.utc(end.year, end.month, end.day);
  final n = b.difference(a).inDays + 1;
  if (n < 2) return null;
  // The day after the last: whole months fit when they reach it.
  final after = b.add(const Duration(days: 1));
  var months = 0;
  while (!_plusMonths(a, months + 1).isAfter(after)) {
    months++;
  }
  if (months == 0) {
    return n < 7
        ? (years: 0, months: 0, weeks: 0, days: n)
        : (years: 0, months: 0, weeks: n ~/ 7, days: n % 7);
  }
  if (months >= 12) {
    return (years: months ~/ 12, months: months % 12, weeks: 0, days: 0);
  }
  final left = after.difference(_plusMonths(a, months)).inDays;
  return left >= 7
      ? (years: 0, months: months, weeks: left ~/ 7, days: 0)
      : (years: 0, months: months, weeks: 0, days: left);
}

/// [d] moved [n] calendar months on, its day kept (or the month's last).
DateTime _plusMonths(DateTime d, int n) {
  final m = d.month - 1 + n;
  final y = d.year + m ~/ 12;
  final month = m % 12 + 1;
  final last = DateTime.utc(y, month + 1, 0).day;
  return DateTime.utc(y, month, d.day > last ? last : d.day);
}
