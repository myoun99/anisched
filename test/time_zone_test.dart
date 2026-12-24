@TestOn('linux || mac-os')
library;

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
        ['test', '--no-pub', '--no-test-assets', 'test/zones/chart_probe.dart'],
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
}
