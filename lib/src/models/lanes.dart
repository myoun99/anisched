/// Laying schedule bars out on a calendar with a limited number of
/// parallel lanes. Pure Dart.
library;

/// One bar: a schedule unit's [key] over local dates [start]..[end]
/// (both included). A plan span's bar (유저 2026-11-29: a card has
/// several) has its own key (`span:<id>`) and names its card in [group];
/// any other bar is its card ([group] = [key]).
class Span {
  Span(this.key, DateTime start, DateTime end, {String? group})
    : group = group ?? key,
      start = _date(start),
      end = _date(end) {
    if (this.end.isBefore(this.start)) {
      throw ArgumentError('A span cannot end before it starts: $key.');
    }
  }

  final String key;

  /// The card (PartGroup.key) the bar belongs to.
  final String group;
  final DateTime start;
  final DateTime end;
}

/// The lane of a bar pinned to the overflow rows (유저 2026-12-01: a bar
/// adjusted onto another goes there and stays until dragged back) — past
/// any lane count, so adding lanes never turns it into a lane's bar.
const overflowPin = 1 << 30;

DateTime _date(DateTime t) {
  final l = t.isUtc ? t.toLocal() : t;
  return DateTime.utc(l.year, l.month, l.day);
}

/// Where each bar goes and where the lanes run out.
class LaneLayout {
  const LaneLayout({
    required this.spans,
    required this.laneOf,
    required this.lanes,
    required this.busyDays,
    this.pinned = const {},
    this.trailing = const {},
  });

  /// Bars shown only to be seen (done, handed off or put away work, by
  /// the shared filter): laid after the others, in whatever room is
  /// left, never pinned, never counted as busy or over the limit.
  final Set<String> trailing;

  /// Bars the user pinned to a lane (or to the overflow rows).
  final Set<String> pinned;

  /// The bars laid out, in placement order.
  final List<Span> spans;

  /// The lane (0-based) of each bar. Lanes at or past [lanes] are over
  /// the limit.
  final Map<String, int> laneOf;

  /// The parallel-work limit the layout was made for.
  final int lanes;

  /// How many bars run on each day that has any, oldest first.
  final List<({DateTime day, int count})> busyDays;

  /// The same bars on the same lanes, with the same marks (the busy days
  /// follow from the bars).
  bool sameAs(LaneLayout o) {
    if (identical(this, o)) return true;
    if (lanes != o.lanes ||
        spans.length != o.spans.length ||
        pinned.length != o.pinned.length ||
        !pinned.containsAll(o.pinned) ||
        trailing.length != o.trailing.length ||
        !trailing.containsAll(o.trailing)) {
      return false;
    }
    for (var i = 0; i < spans.length; i++) {
      final a = spans[i];
      final b = o.spans[i];
      if (a.key != b.key ||
          a.group != b.group ||
          a.start != b.start ||
          a.end != b.end ||
          laneOf[a.key] != o.laneOf[b.key]) {
        return false;
      }
    }
    return true;
  }

  /// Lanes actually used (may exceed [lanes]).
  int get usedLanes => laneOf.values.fold(0, (a, l) => l + 1 > a ? l + 1 : a);

  /// Bars placed past the limit ([trailing] ones are not over it: they
  /// only went where there was room).
  Set<String> get overflow => {
    for (final e in laneOf.entries)
      if (e.value >= lanes && !trailing.contains(e.key)) e.key,
  };

  /// Runs of consecutive days with more bars than [lanes].
  List<({DateTime start, DateTime end})> get overflowRanges {
    final out = <({DateTime start, DateTime end})>[];
    DateTime? from;
    DateTime? last;
    for (final d in busyDays) {
      final over = d.count > lanes;
      final contiguous = last != null && d.day.difference(last).inDays == 1;
      if (over && from != null && contiguous) {
        last = d.day;
        continue;
      }
      if (from != null) out.add((start: from, end: last!));
      from = over ? d.day : null;
      last = d.day;
    }
    if (from != null) out.add((start: from, end: last!));
    return out;
  }
}

/// Lays [spans] out on lanes — the calendar's one placement rule (the
/// views keep no copy):
///
/// 1. Bars in [pinned] (key → lane: dragged there, or held where they
///    were placed) go to their lane first. Two bars never share days in
///    a lane (유저 2026-12-01: no splitting the lane): a pinned bar that
///    would overlap one already there overflows instead — the bars in
///    [moved] (the ones just adjusted) give way to the others, and
///    otherwise the later start gives way to the earlier. A pin past
///    the lane count ([overflowPin]) overflows.
/// 2. The rest, earliest start first (longer first, then key, on ties),
///    go into the first lane with room — no bar there overlapping it.
///    Without pins this is "after the lane's last bar ends".
/// 3. A bar with no room in any of the [lanes] lanes overflows.
/// 4. Bars in [trailing] (shown, not worked on: done, handed off, put
///    away) come last, so showing them never moves another bar: the
///    pinned ones first, earliest first, back on their own lane when it
///    has room (유저 2026-12-06: 「원래 위치로 시도하고 안되면 남는줄」),
///    then the rest; else the first lane with room, else past the limit.
///    Their pins are kept as they are, not reported in
///    [LaneLayout.pinned].
///
/// Overflowing bars are still placed, on lanes past the limit, and show
/// up in [LaneLayout.overflow].
LaneLayout layoutLanes(
  List<Span> spans,
  int lanes, {
  Map<String, int> pinned = const {},
  Set<String> moved = const {},
  Set<String> trailing = const {},
}) {
  if (lanes < 1) throw ArgumentError.value(lanes, 'lanes');
  int byStart(Span a, Span b) {
    final c = a.start.compareTo(b.start);
    if (c != 0) return c;
    final d = b.end.compareTo(a.end);
    return d != 0 ? d : a.key.compareTo(b.key);
  }

  final rows = <List<Span>>[];
  bool fits(int lane, Span s) {
    while (rows.length <= lane) {
      rows.add([]);
    }
    return rows[lane].every(
      (o) => o.end.isBefore(s.start) || o.start.isAfter(s.end),
    );
  }

  final laneOf = <String, int>{};
  void put(Span s, int lane) {
    rows[lane].add(s);
    laneOf[s.key] = lane;
  }

  void overflowPut(Span s) {
    var lane = lanes;
    while (!fits(lane, s)) {
      lane++;
    }
    put(s, lane);
  }

  final pins =
      [
        for (final s in spans)
          if (pinned.containsKey(s.key) && !trailing.contains(s.key)) s,
      ]..sort((a, b) {
        final am = moved.contains(a.key);
        return am == moved.contains(b.key) ? byStart(a, b) : (am ? 1 : -1);
      });
  for (final s in pins) {
    final lane = pinned[s.key]!;
    if (lane >= 0 && lane < lanes && fits(lane, s)) {
      put(s, lane);
    } else {
      overflowPut(s);
    }
  }
  final rest = [
    for (final s in spans)
      if (!pinned.containsKey(s.key) && !trailing.contains(s.key)) s,
  ]..sort(byStart);
  final after =
      [
        for (final s in spans)
          if (trailing.contains(s.key)) s,
      ]..sort((a, b) {
        final ap = pinned.containsKey(a.key);
        return ap == pinned.containsKey(b.key) ? byStart(a, b) : (ap ? -1 : 1);
      });
  for (final s in [...rest, ...after]) {
    if (trailing.contains(s.key)) {
      final own = pinned[s.key];
      if (own != null && own >= 0 && own < lanes && fits(own, s)) {
        put(s, own);
        continue;
      }
    }
    var lane = 0;
    while (lane < lanes && !fits(lane, s)) {
      lane++;
    }
    if (lane < lanes) {
      put(s, lane);
    } else {
      overflowPut(s);
    }
  }
  final sorted = [...pins, ...rest, ...after];
  // Busy days by a sweep over start/end+1 events (the work in hand).
  final delta = <DateTime, int>{};
  for (final s in [...pins, ...rest]) {
    delta[s.start] = (delta[s.start] ?? 0) + 1;
    final after = s.end.add(const Duration(days: 1));
    delta[after] = (delta[after] ?? 0) - 1;
  }
  final days = delta.keys.toList()..sort();
  final busy = <({DateTime day, int count})>[];
  var running = 0;
  for (var i = 0; i < days.length; i++) {
    running += delta[days[i]]!;
    if (running == 0 || i + 1 == days.length) continue;
    for (
      var d = days[i];
      d.isBefore(days[i + 1]);
      d = d.add(const Duration(days: 1))
    ) {
      busy.add((day: d, count: running));
    }
  }
  return LaneLayout(
    spans: sorted,
    laneOf: laneOf,
    lanes: lanes,
    busyDays: busy,
    pinned: {for (final s in pins) s.key},
    trailing: {for (final s in after) s.key},
  );
}

/// [pinned] once the bars have given way (유저 2026-12-01: bars never
/// share days in a lane): a bar pinned to a lane where it would overlap
/// another is pinned to the overflow rows ([overflowPin]) instead — of
/// the two, the one in [moved], else the later start ([layoutLanes]).
/// What the document writes after a change, and what a view draws ahead
/// of it.
Map<String, int> settledPins(
  List<Span> spans,
  int lanes, {
  required Map<String, int> pinned,
  Set<String> moved = const {},
  Set<String> trailing = const {},
}) {
  final layout = layoutLanes(
    spans,
    lanes,
    pinned: pinned,
    moved: moved,
    trailing: trailing,
  );
  return {
    ...pinned,
    for (final key in layout.overflow)
      if ((pinned[key] ?? lanes) < lanes) key: overflowPin,
  };
}

/// Bars sharing one row, split only where they overlap (유저 2026-11-29,
/// as a calendar's day view): each run of bars that overlap one another
/// shares the row's height in [of] tracks, each bar on its [track]; a
/// bar that overlaps none keeps the whole row (track 0 of 1). The tracks
/// come from [layoutLanes] (its one placement rule), a run at a time.
Map<String, ({int track, int of})> rowTracks(List<Span> spans) {
  final sorted = [...spans]..sort((a, b) => a.start.compareTo(b.start));
  final out = <String, ({int track, int of})>{};
  var run = <Span>[];
  DateTime? runEnd;
  void flush() {
    if (run.isEmpty) return;
    final l = layoutLanes(run, run.length);
    for (final s in run) {
      out[s.key] = (track: l.laneOf[s.key]!, of: l.usedLanes);
    }
    run = [];
  }

  for (final s in sorted) {
    if (runEnd != null && s.start.isAfter(runEnd)) flush();
    run.add(s);
    runEnd = run.length == 1 || s.end.isAfter(runEnd!) ? s.end : runEnd;
  }
  flush();
  return out;
}

/// Which dates a calendar bar spans.
enum CalendarBasis {
  /// The production schedule: kickoff to deadline.
  production,

  /// The user's real work: planned start to planned end, falling back to
  /// the kickoff and the deadline where the plan is empty (as the pace
  /// does).
  work,
}

/// Where [key]'s bar is held in [l]: its lane, or the overflow rows.
int _heldLane(LaneLayout l, String key) {
  final lane = l.laneOf[key]!;
  return lane < l.lanes ? lane : overflowPin;
}

/// The layout the document will answer with after a change, drawn
/// ahead of it: [spans] on [l]'s lanes with [pinned], the bars in
/// [moved] giving way — by [settledPins] and [layoutLanes], the
/// document's own rule (no copy of it here).
LaneLayout _settled(
  LaneLayout l,
  List<Span> spans,
  Map<String, int> pinned,
  String moved,
) => layoutLanes(
  spans,
  l.lanes,
  pinned: settledPins(
    spans,
    l.lanes,
    pinned: pinned,
    moved: {moved},
    trailing: l.trailing,
  ),
  trailing: l.trailing,
);

/// [l] once [key]'s bar runs [start]..[end]: a change of dates holds
/// every bar where it shows, and the changed one gives way.
LaneLayout lanesWithDates(
  LaneLayout l,
  String key,
  DateTime start,
  DateTime end,
) => _settled(
  l,
  [
    for (final s in l.spans)
      if (s.key == key) Span(key, start, end, group: s.group) else s,
  ],
  {for (final s in l.spans) s.key: _heldLane(l, s.key)},
  key,
);

/// [l] once [key]'s bar is dropped on [lane] (past the lanes: the
/// overflow rows).
LaneLayout lanesWithPin(LaneLayout l, String key, int lane) =>
    _settled(l, l.spans, {
      for (final k in l.pinned) k: _heldLane(l, k),
      key: lane < l.lanes ? lane : overflowPin,
    }, key);
