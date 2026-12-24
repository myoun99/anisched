@TestOn('linux || mac-os')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The user's days in other time zones than this process's: the checks of
/// `zones/probe.dart`, in a process of its own for each zone. (Windows
/// does not read `TZ`, so there it is skipped.)
void main() {
  // Each with its offsets in January and July, in minutes — the probe
  // checks it really runs there, and never passes in the wrong zone.
  const zones = {
    'UTC': '0/0',
    'Asia/Tokyo': '540/540',
    'America/New_York': '-300/-240',
    'America/Los_Angeles': '-480/-420',
    'Europe/Paris': '60/120',
  };
  final dart =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/dart-sdk/bin/dart';

  // Pressed and carried on the charts (the day pressed is the day kept): west and
  // east of Greenwich.
  for (final zone in ['Asia/Tokyo', 'America/New_York']) {
    test('days pressed and carried on the charts in $zone', () async {
      final r = await Process.run(
        '${Platform.environment['FLUTTER_ROOT']}/bin/flutter',
        [
          'test',
          '--no-pub',
          '--no-test-assets',
          // Named: on GitHub the default one words its last line otherwise.
          '--reporter=expanded',
          'test/zones/chart_probe.dart',
        ],
        environment: {'TZ': zone, 'PROBE_OFFSETS': zones[zone]!},
      );
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(r.stdout, contains('All tests passed'));
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  for (final MapEntry(key: zone, value: offsets) in zones.entries) {
    test('the user\'s days in $zone', () async {
      final r = await Process.run(
        dart,
        ['run', 'test/zones/probe.dart', offsets],
        environment: {'TZ': zone},
      );
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(r.stdout, contains('checked '));
    }, timeout: const Timeout(Duration(minutes: 2)));
  }

  // 관제 2026-12-24: what is stored is the instant, so two devices agree on
  // which change was later whatever their walls say.
  group('two devices in different zones', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('zones'));
    tearDown(() => dir.deleteSync(recursive: true));

    Future<Map<String, dynamic>> device(String zone, List<String> args) async {
      final r = await Process.run(
        dart,
        ['run', 'test/zones/sync_probe.dart', dir.path, ...args],
        environment: {'TZ': zone},
      );
      expect(r.exitCode, 0, reason: '${r.stderr}');
      final out = RegExp('RESULT (.*)').firstMatch('${r.stdout}')?[1];
      return out == null ? {} : jsonDecode(out) as Map<String, dynamic>;
    }

    // 8 in the morning of the 25th in Tokyo is 6 in the evening of the
    // 24th in New York: by the wall Tokyo is always hours later.
    final instant = DateTime.utc(2026, 12, 24, 23).millisecondsSinceEpoch;
    const minute = Duration.millisecondsPerMinute;

    for (final (what, tokyo, newYork) in [
      ('New York ten minutes later', instant, instant + 10 * minute),
      ('Tokyo ten minutes later', instant + 10 * minute, instant),
    ]) {
      test(
        '$what: its change wins, and every time is kept as it was',
        () async {
          await device('UTC', ['make']);
          final first = await device('Asia/Tokyo', ['edit', 'tokyo', '$tokyo']);
          expect((first['offset'], first['title']), (540, 'tokyo'));
          expect((first['submittedAt'], first['titleAt']), (tokyo, tokyo));
          final r = await device('America/New_York', [
            'merge',
            'new_york',
            '$newYork',
            'tokyo',
          ]);
          expect(r['offset'], -300);
          final later = newYork > tokyo ? 'new_york' : 'tokyo';
          expect((r['title'], r['note']), (later, later));
          expect(r['submittedAt'], newYork > tokyo ? newYork : tokyo);
          // Both stretches: the earlier cut where the later begins.
          final starts = [tokyo - 30 * minute, newYork - 30 * minute]..sort();
          expect(r['timers'], [
            [starts[0], starts[1]],
            [starts[1], starts[1] + 30 * minute],
          ]);
          expect(r['savedAt'], {'tokyo': tokyo, 'new_york': newYork});
        },
        timeout: const Timeout(Duration(minutes: 2)),
      );
    }
  });
}
