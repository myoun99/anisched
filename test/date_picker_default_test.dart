import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'date_span_test.dart' show now, open, pumpAt;
import 'support/sample_catalogue.dart';

DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Taps [key] and reads the day the picker opened on (its month shown,
/// that day marked), then closes it.
Future<DateTime?> openedOn(WidgetTester t, String key) async {
  await t.tap(find.byKey(Key(key)));
  await t.pump();
  final picker = t.widget<DatePickerDialog>(find.byType(DatePickerDialog));
  await t.tapAt(const Offset(2, 2));
  await t.pump();
  return picker.initialDate;
}

void main() {
  // The picker opens on the date there is; else on the paired one (a
  // start's deadline, a deadline's start; the estimate's other end); else
  // on today (유저 2026-11-28).
  PartGroup pick(Iterable<PartGroup> gs) => gs.firstWhere(
    (g) =>
        g.kind == GroupKind.part &&
        g.kickoffAt != null &&
        g.dueAt != null &&
        g.dueAt!.isAfter(now) &&
        g.planStartAt == null &&
        g.planEndAt == null,
  );

  testWidgets('a date that is set: the picker opens on it', (t) async {
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    // Its pair on another day, so 「its own」 and 「its pair」 differ.
    final store = sampleCatalogue(now);
    final g = pick(store.partGroups());
    store.setPartKickoff(g.partId!, g.stageId, DateTime(2026, 11, 20));
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          initialView: AppView.list,
          reader: SyncCatalogueReader(store),
          store: store,
          clock: () => now,
        ),
      ),
    );
    await t.pump();
    final h = store.partGroups().firstWhere((x) => x.key == g.key);
    expect(day(h.kickoffAt!), isNot(day(h.dueAt!)));
    await open(t, AppView.list, h);
    expect(await openedOn(t, 'details-due-${h.key}'), day(h.dueAt!));
    expect(await openedOn(t, 'details-kickoff-${h.key}'), day(h.kickoffAt!));
  });

  testWidgets('an empty start: the picker opens on the deadline', (t) async {
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    final g = pick(store.partGroups());
    store.setPartKickoff(g.partId!, g.stageId, null);
    final h = store.partGroups().firstWhere((x) => x.key == g.key);
    expect(h.kickoffAt, isNull);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          initialView: AppView.list,
          reader: SyncCatalogueReader(store),
          store: store,
          clock: () => now,
        ),
      ),
    );
    await t.pump();
    await open(t, AppView.list, h);
    expect(await openedOn(t, 'details-kickoff-${h.key}'), day(h.dueAt!));
  });

  testWidgets('nothing on either end: the picker opens on today', (t) async {
    final store = await pumpAt(t, AppView.list);
    final g = pick(store.partGroups());
    await open(t, AppView.list, g);
    // No estimate yet: its 「+」 picks a new stretch's start.
    expect(await openedOn(t, 'span-add-${g.key}'), day(DateTime.now()));
  });

  // The estimate's stretches (유저 2026-11-29): a 「+」 adds one, picking
  // its start then its end; a × takes it away.
  testWidgets('the 「+」 adds a stretch and its × takes it away', (t) async {
    final store = await pumpAt(t, AppView.list);
    final g = pick(store.partGroups());
    await open(t, AppView.list, g);
    expect(find.byKey(Key('span-work-${g.key}')), findsNothing);
    await t.tap(find.byKey(Key('span-add-${g.key}')));
    await t.pump();
    // Start: the picker's own day (today), confirmed; the end opens on it
    // and is moved on to another day, so the next 「+」 can tell.
    await t.tap(find.text('OK'));
    await t.pump();
    final end = t.widget<DatePickerDialog>(find.byType(DatePickerDialog));
    expect(end.initialDate, day(DateTime.now()));
    final later = day(DateTime.now()).add(const Duration(days: 1));
    // On a month's last day tomorrow is on the next page of the picker.
    if (later.month != DateTime.now().month) {
      await t.tap(find.byTooltip('Next month'));
      await t.pumpAndSettle();
    }
    await t.tap(find.text('${later.day}').last);
    await t.pump();
    await t.tap(find.text('OK'));
    await t.pump();
    PartGroup now() => store.partGroups().firstWhere((x) => x.key == g.key);
    final first = now().planSpans.single;
    expect(day(first.start), day(DateTime.now()));
    expect(day(first.end), later);
    expect(find.byKey(Key('span-work-${g.key}')), findsOneWidget);
    // Several stretches (data v23): the 「+」 stays; a second one's start
    // opens on the first's end.
    await t.tap(find.byKey(Key('span-add-${g.key}')));
    await t.pump();
    final second = t.widget<DatePickerDialog>(find.byType(DatePickerDialog));
    expect(second.initialDate, day(first.end));
    await t.tap(find.text('OK'));
    await t.pump();
    await t.tap(find.text('OK'));
    await t.pump();
    expect(now().planSpans, hasLength(2));
    expect(find.byKey(Key('span-work-${g.key}-1')), findsOneWidget);
    // The first's × takes only it away.
    await t.tap(find.byKey(Key('span-remove-${g.key}-0')));
    await t.pump();
    expect(now().planSpans, hasLength(1));
    expect(now().planSpans.single.id, isNot(first.id));
  });
}
