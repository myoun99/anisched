/// How long a stretch of days is, said in calendar units (유저
/// 2026-11-29/30): the bars and the details' date rows say it the same
/// way. Pure Dart.
library;

/// A length in years, months, weeks and days; a unit not needed is 0.
typedef SpanLength = ({int years, int months, int weeks, int days});

/// [start]..[end] (both days included) in every unit it fills — none
/// left out (유저 2026-11-30): whole calendar months first (twelve of
/// them a year), then the days left over as weeks and days. `2주 2일`,
/// `1개월 2주 1일`, `1년 1개월 4일`.
///
/// Null for a single day (or an end before the start): nothing to say.
SpanLength? spanLength(DateTime start, DateTime end) {
  final a = DateTime.utc(start.year, start.month, start.day);
  final b = DateTime.utc(end.year, end.month, end.day);
  if (b.difference(a).inDays + 1 < 2) return null;
  // The day after the last: whole months fit when they reach it.
  final after = b.add(const Duration(days: 1));
  var months = 0;
  while (!_plusMonths(a, months + 1).isAfter(after)) {
    months++;
  }
  final left = after.difference(_plusMonths(a, months)).inDays;
  return (
    years: months ~/ 12,
    months: months % 12,
    weeks: left ~/ 7,
    days: left % 7,
  );
}

/// [d] moved [n] calendar months on, its day kept (or the month's last).
DateTime _plusMonths(DateTime d, int n) {
  final m = d.month - 1 + n;
  final y = d.year + m ~/ 12;
  final month = m % 12 + 1;
  final last = DateTime.utc(y, month + 1, 0).day;
  return DateTime.utc(y, month, d.day > last ? last : d.day);
}
