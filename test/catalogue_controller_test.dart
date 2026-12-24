// The screens' state without a screen: reading, the shared filter, writes,
// and what is drawn ahead of the document's answer.
import 'package:anisched/src/controllers/catalogue_controller.dart';
import 'package:anisched/src/controllers/timer_cut.dart';
import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:anisched/src/services/work_timer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

void main() {
  late CatalogueController data;
  late int told;

  setUp(() async {
    final store = sampleCatalogue(now);
    data = CatalogueController(
      reader: SyncCatalogueReader(store),
      store: store,
      clock: () => now,
    );
    told = 0;
    data.addListener(() => told++);
    await data.load();
  });

  test('the first read tells once', () {
    expect((data.loaded, told, data.loads), (true, 1, 1));
    expect(data.groups, isNotEmpty);
  });

  test('a write tells when the document answers, a drawn one at once '
      'too', () async {
    final keys = [for (final g in data.groups) g.key];
    final order = data.drawOrder(keys.reversed.toList());
    expect([for (final g in data.groups) g.key], order);
    data.write((s) => s.setGroupOrder(order), drawn: true);
    expect((told, data.refresh), (2, 0));
    await pumpEventQueue();
    expect((told, data.refresh), (3, 1));
    expect([for (final g in data.groups) g.key], order);

    data.write((s) => s.clearGroupOrder());
    expect(told, 3, reason: 'nothing drawn: not told yet');
    await pumpEventQueue();
    expect(told, 4);
  });

  test('a work bar drawn on a lane is where the document puts it', () async {
    final before = data.lanes!;
    final key = before.laneOf.keys.first;
    data.drawPin(key, before.lanes - 1);
    final drawn = data.lanes!;
    data.write((s) => s.pinLane(key, before.lanes - 1), drawn: true);
    await pumpEventQueue();
    expect(data.lanes!.laneOf[key], drawn.laneOf[key]);
  });

  test('the filter narrows at once and reads again only for hidden '
      'work', () async {
    final g = data.groups.first;
    data.filter = data.filter.copyWith(workId: () => g.workId);
    expect(told, 2);
    expect({for (final x in data.visible(now)) x.workId}, {g.workId});
    await pumpEventQueue();
    expect(data.loads, 1);
    data.write(
      (s) => s.setStatusMany([
        for (final t in g.tasks) t.id,
      ], TaskStatus.submitted),
    );
    await pumpEventQueue();
    expect(data.groups.map((x) => x.key), isNot(contains(g.key)));
    data.filter = data.filter.copyWith(showDone: true);
    await pumpEventQueue();
    expect(data.visible(now).map((x) => x.key), contains(g.key));
  });

  test('undo and redo read again; the picked rows follow the cards', () async {
    final history = UndoHistory.attach(data.store!.db);
    addTearDown(history.detach);
    final t = data.groups.first.tasks.first;
    data.selection.toggleUnit([t]);
    expect(data.picked.single.id, t.id);
    data.write((s) => s.setStatus(t.id, TaskStatus.retake));
    await pumpEventQueue();
    expect(data.picked.single.status, TaskStatus.retake);
    data.undo();
    await pumpEventQueue();
    expect(data.picked.single.status, t.status);
    data.redo();
    await pumpEventQueue();
    expect(data.picked.single.status, TaskStatus.retake);
  });

  test('an answer after the end tells nobody', () async {
    data.write((s) => s.clearGroupOrder());
    data.dispose();
    await pumpEventQueue();
    expect(told, 1);
  });

  test('the time bar keeps its cut when the cards hide it', () async {
    final cut = TimerCut(data, WorkTimerStore(data.store!.db));
    addTearDown(cut.dispose);
    await pumpEventQueue();
    final g = data.groups.first;
    cut.pick(g.tasks.first.id);
    expect(cut.target?.$2.key, g.key);
    data.write(
      (s) => s.setStatusMany([
        for (final t in g.tasks) t.id,
      ], TaskStatus.submitted),
    );
    await pumpEventQueue();
    cut.target; // asks the document
    await pumpEventQueue();
    expect(cut.target?.$1.id, g.tasks.first.id);
    expect(cut.target?.$1.status, TaskStatus.submitted);
  });
}
