import 'dart:async';

/// Runs [job] with [act] in the gap before its [n]th step — each time an
/// `await` of its (or of what it calls) is about to go on. Answers how
/// many steps there were: from [n] = 0 up to that, every gap a job has is
/// tried, in an order no load changes.
Future<int> actBeforeStep(
  int n,
  void Function() act,
  Future<void> Function() job,
) async {
  var steps = 0;
  void step(Zone parent) {
    if (steps++ == n) parent.run(act);
  }

  await runZoned(
    job,
    zoneSpecification: ZoneSpecification(
      runUnary: <R, T>(self, parent, zone, f, arg) {
        step(self.parent!);
        return parent.runUnary(zone, f, arg);
      },
    ),
  );
  return steps;
}
