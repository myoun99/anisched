import 'package:anisched/src/controllers/registration.dart';
import 'package:anisched/src/controllers/unit_actions.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';
import 'support/store_reads.dart';

final now = DateTime(2026, 11, 27, 14);

PartGroup openPart(CatalogueStore s) => s.partGroups().firstWhere(
  (g) =>
      g.kind == GroupKind.part &&
      g.tasks.where((t) => t.status.isOpen).length > 1,
);

PartGroup again(CatalogueStore s, PartGroup g) =>
    s.partGroups(includeHandedOff: true).firstWhere((x) => x.key == g.key);

void main() {
  group('dueTargets', () {
    test('a part has one deadline; loose cuts and storyboards their own', () {
      final s = sampleCatalogue(now);
      final groups = s.partGroups();
      final part = groups.firstWhere((g) => g.kind == GroupKind.part);
      expect(dueTargets(part), [DueTarget.part(part.partId!, part.stageId)]);
      for (final g in groups.where((g) => g.kind != GroupKind.part)) {
        expect(dueTargets(g), [for (final t in g.tasks) DueTarget.task(t.id)]);
      }
    });
  });

  // The date just picked stands; the other meets it, never crosses it.
  group('a start and a deadline never cross', () {
    test('a deadline before the start brings the start to that day', () {
      final s = sampleCatalogue(now);
      final g = openPart(s);
      final due = g.kickoffAt!.subtract(const Duration(days: 3));
      extendUnitDue(s, g, endOfDay(due));
      final after = again(s, g);
      expect(after.dueAt, endOfDay(due).toUtc());
      expect(startOfDay(after.kickoffAt!), startOfDay(due));
    });

    test('a start past the deadline starts that day', () {
      final s = sampleCatalogue(now);
      final g = openPart(s);
      kickOffUnit(s, g, g.dueAt!.add(const Duration(days: 9)));
      final after = again(s, g);
      expect(after.dueAt, g.dueAt);
      expect(startOfDay(after.kickoffAt!), startOfDay(g.dueAt!));
    });

    test('the latest round corrected before the start moves it too', () {
      final s = sampleCatalogue(now);
      final g = openPart(s);
      final due = endOfDay(g.kickoffAt!.subtract(const Duration(days: 1)));
      editUnitRevision(s, g, g.dueRevision, due);
      final after = again(s, g);
      expect(after.kickoffAt!.isAfter(after.dueAt!), isFalse);
    });
  });

  group('HoldPlan', () {
    test('a whole part waits as a part, so later cuts follow', () {
      final s = sampleCatalogue(now);
      final g = openPart(s);
      final plan = HoldPlan.of(s.partGroups(), g.tasks);
      expect(plan.release, isFalse);
      expect(plan.parts.single.partId, g.partId);
      expect(plan.loose, isEmpty);
      plan.apply(s, reason: 'LO', until: now);
      final after = again(s, g);
      expect(after.partWaiting, isTrue);
      expect(
        after.tasks
            .where((t) => t.status.isOpen)
            .every((t) => t.waitingFromPart),
        isTrue,
      );
      expect(after.tasks.first.waitReason, 'LO');
    });

    test('some cuts of a part wait on their own', () {
      final s = sampleCatalogue(now);
      final g = openPart(s);
      final one = g.tasks.firstWhere((t) => t.status.isOpen);
      final plan = HoldPlan.of(s.partGroups(), [one]);
      expect(plan.parts, isEmpty);
      expect(plan.loose, {one.id});
      plan.apply(s);
      final after = again(s, g);
      expect(after.partWaiting, isFalse);
      expect(after.waiting, 1);
    });

    test('when every picked open task waits, the plan releases', () {
      final s = sampleCatalogue(now);
      final g = openPart(s);
      HoldPlan.of(s.partGroups(), g.tasks).apply(s, reason: 'x');
      final held = again(s, g);
      final plan = HoldPlan.of(s.partGroups(), held.tasks);
      expect(plan.release, isTrue);
      plan.apply(s, reason: 'ignored');
      final after = again(s, g);
      expect(after.waiting, 0);
      expect(after.partWaiting, isFalse);
    });

    test('done work is never held', () {
      final s = sampleCatalogue(now);
      final done = s
          .partGroups(includeDone: true)
          .expand((g) => g.tasks)
          .where((t) => !t.status.isOpen)
          .toList();
      expect(done, isNotEmpty);
      expect(HoldPlan.of(s.partGroups(), done).isEmpty, isTrue);
    });
  });

  group('planHandOff', () {
    test('pulls what is still there; brings back when all are pulled', () {
      final s = sampleCatalogue(now);
      final g = openPart(s);
      final first = planHandOff(g.tasks);
      expect(first.back, isFalse);
      expect(first.ids, [for (final t in g.tasks) t.id]);
      s.handOff([g.tasks.first.id]);
      final mixed = planHandOff(again(s, g).tasks);
      expect(mixed.back, isFalse);
      expect(mixed.ids, isNot(contains(g.tasks.first.id)));
      s.handOff(mixed.ids);
      final all = planHandOff(again(s, g).tasks);
      expect(all.back, isTrue);
      expect(all.ids, hasLength(g.tasks.length));
    });
  });

  group('HoldPlan edges', () {
    test('a pick with some cuts waiting puts the rest on hold', () {
      final s = sampleCatalogue(now);
      final g = openPart(s);
      final open = g.tasks.where((t) => t.status.isOpen).toList();
      s.setTaskWaiting(open.first.id, waiting: true);
      final plan = HoldPlan.of(s.partGroups(), again(s, g).tasks);
      expect(plan.release, isFalse);
    });

    test("a part hold overrides its cuts' own settings", () {
      final s = sampleCatalogue(now);
      final g = openPart(s);
      final open = g.tasks.where((t) => t.status.isOpen).toList();
      // One cut said 'not waiting' on its own before the part was held.
      s.setTaskWaiting(open.first.id, waiting: false);
      HoldPlan.of(s.partGroups(), again(s, g).tasks).apply(s);
      expect(again(s, g).inHand, 0);
    });
  });

  group('adding cuts to a card goes by the register screen\'s rule', () {
    late CatalogueStore store;
    late int ep;
    late int w;
    setUp(() {
      store = CatalogueStore(openAppDatabase(':memory:'), clock: () => now);
      w = store.createWork('W');
      ep = store.addEpisode(w, '#01');
    });

    int stage(String name) =>
        store.stages(w).firstWhere((s) => s.name == name).id;

    test('a cut of the episode takes the card\'s stage; one that has it is '
        'skipped; a new cut joins the part', () {
      final r = store.addEpisodeWithCuts(w, '#02', 'C001~C005', partLabel: 'A');
      store
        ..addTasksForPart(r.partId!, stage('원화/작감'))
        ..addTask(stage('LO'), cutId: r.cutIds[0])
        ..addTask(stage('LO'), cutId: r.cutIds[1]);
      final lo = store.partGroups().firstWhere((g) => g.stageName == 'LO');
      final names = ['C003', 'C001', 'C010'];
      expect(
        unitAddPreview(store, lo, names).values.map((p) => p.runtimeType),
        [CellClash, CellReuse, CellNew], // C001 · C003 · C010, in cut order
      );
      final done = addCutsToUnit(store, lo, names);
      expect(done.skipped, ['C001']);
      expect(done.tasks, hasLength(2));
      final after = store.partGroups().firstWhere((g) => g.stageName == 'LO');
      expect(after.tasks.map((t) => t.cutNumber), [
        'C001',
        'C002',
        'C003',
        'C010',
      ]);
      expect(store.cuts(r.episodeId), hasLength(6));
    });

    test('a part-less card\'s new cut takes its deadline', () {
      final due = DateTime(2026, 12, 3);
      store.addTask(stage('LO'), cutId: store.addCut(ep, 'C001'), dueAt: due);
      final card = store.partGroups().single;
      expect(addCutsToUnit(store, card, ['C002']).tasks, hasLength(1));
      final after = store.partGroups().single;
      expect(after.tasks.map((t) => (t.cutNumber, t.dueAt)), [
        ('C001', due.toUtc()),
        ('C002', due.toUtc()),
      ]);
    });
  });
}
