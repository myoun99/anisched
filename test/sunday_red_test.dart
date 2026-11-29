// Sundays read red on every chart's ruler (유저 2026-11-29): the number
// and the weekday, over any day-off colour; Saturday as before.
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const red = Color(0xFFD1453B);
  const muted = Color(0xFF666B78);
  const rest = Color(0xFF3B78E0);
  const marks = {
    DayKind.rest: rest,
    DayKind.off: rest,
    DayKind.holiday: rest,
  };
  Color ink(DateTime d, DayKind kind, {bool today = false}) => dayLabelInk(
    d,
    today: today,
    kind: kind,
    marks: marks,
    muted: muted,
    red: red,
  );

  test('a Sunday is red, even as a rest day or holiday', () {
    final sunday = DateTime(2026, 11, 29);
    expect(sunday.weekday, DateTime.sunday);
    for (final k in DayKind.values) {
      expect(ink(sunday, k), red, reason: k.name);
    }
  });

  test('a Saturday keeps its day-off colour; a plain day is muted', () {
    final saturday = DateTime(2026, 11, 28);
    expect(ink(saturday, DayKind.rest), rest);
    expect(ink(DateTime(2026, 11, 26), DayKind.plain), muted);
    expect(ink(DateTime(2026, 11, 26), DayKind.holiday), rest);
  });

  test('today is red whatever the day', () {
    expect(ink(DateTime(2026, 11, 26), DayKind.plain, today: true), red);
  });
}
