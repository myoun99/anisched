import 'package:anisched/src/models/span_length.dart';
import 'package:anisched/src/ui/format.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // n days from 2026-11-01, both ends included.
  SpanLength? of(int n) => spanLength(
    DateTime(2026, 11, 1),
    DateTime(2026, 11, 1).add(Duration(days: n - 1)),
  );

  test('one day: nothing to say', () => expect(of(1), isNull));
  test('2 days', () => expect(of(2), (years: 0, months: 0, weeks: 0, days: 2)));
  test('7 days = 1 week', () {
    expect(of(7), (years: 0, months: 0, weeks: 1, days: 0));
  });
  test('14 = 2 weeks; 16 = 2 weeks 2 days', () {
    expect(of(14), (years: 0, months: 0, weeks: 2, days: 0));
    expect(of(16), (years: 0, months: 0, weeks: 2, days: 2));
  });
  test('30 days of November = 1 month; 31 = 1 month 1 day', () {
    expect(of(30), (years: 0, months: 1, weeks: 0, days: 0));
    expect(of(31), (years: 0, months: 1, weeks: 0, days: 1));
  });
  // No unit left out (유저 2026-11-30).
  test('45 = 1 month 2 weeks 1 day', () {
    expect(of(45), (years: 0, months: 1, weeks: 2, days: 1));
  });
  test('400 days = 1 year 1 month 5 days', () {
    // 2026-11-01 .. 2027-12-05: a year and a month to 12-01, 5 days on.
    expect(of(400), (years: 1, months: 1, weeks: 0, days: 5));
  });
  test(
    'a month by the calendar: all of February is one; a day short is not',
    () {
      expect(spanLength(DateTime(2026, 2, 1), DateTime(2026, 2, 28)), (
        years: 0,
        months: 1,
        weeks: 0,
        days: 0,
      ));
      expect(spanLength(DateTime(2026, 2, 1), DateTime(2026, 2, 27)), (
        years: 0,
        months: 0,
        weeks: 3,
        days: 6,
      ));
    },
  );
  test('an end before the start: nothing', () {
    expect(spanLength(DateTime(2026, 11, 5), DateTime(2026, 11, 1)), isNull);
  });
  test('said a unit each in every language; one day says nothing', () {
    addTearDown(() => appLang.value = Lang.ko);
    final a = DateTime(2026, 11, 1);
    final b = DateTime(2026, 11, 16);
    const want = {
      Lang.ko: '2주 2일',
      Lang.ja: '2週 2日',
      Lang.en: '2w 2d',
      Lang.fr: '2 sem 2 j',
      Lang.zhHans: '2周 2天',
    };
    for (final MapEntry(key: lang, value: text) in want.entries) {
      appLang.value = lang;
      expect(spanLengthText(a, b), text, reason: lang.name);
    }
    appLang.value = Lang.ko;
    expect(spanLengthText(a, a), isNull);
    expect(spanLengthText(a, null), isNull);
    expect(spanLengthText(a, DateTime(2026, 11, 14)), '2주');
    // Every unit that is not zero.
    expect(spanLengthText(a, DateTime(2027, 12, 12)), '1년 1개월 1주 5일');
    expect(spanLengthText(a, DateTime(2026, 12, 15)), '1개월 2주 1일');
  });
}
