import 'dart:async';

import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/document_session.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart' hide UndoHistory;
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

final now = DateTime(2026, 11, 27, 14);

/// A session that only says "the document changed".
class _Doc implements DocumentSessionBase {
  final said = StreamController<DocumentChange>.broadcast();

  @override
  Stream<DocumentChange> get changes => said.stream;
  @override
  DocumentRef? get document => null;
  @override
  bool get dirty => false;
  @override
  List<RecentDocument> get recents => const [];
  @override
  Object? get lastSaveError => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Every word the rows show, top to bottom.
String words(WidgetTester t, Finder rows) => [
  for (final e
      in find.descendant(of: rows, matching: find.byType(RichText)).evaluate())
    (e.widget as RichText).text.toPlainText(),
].join('|');

void main() {
  // Rows are kept while what they are made of is the same ([Kept]); a
  // row must never stay as it was when something it shows changed
  // (관제 2026-11-30: pinned by tests, not by looking).
  for (final (view, area) in [
    (AppView.list, find.byKey(const Key('sheet-rows'))),
    (AppView.timeline, find.byType(ChartBoard)),
  ]) {
    testWidgets('${view.name}: rows follow the language, renames, a status '
        'and undo', (t) async {
      t.view.physicalSize = const Size(1280, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(() {
        appLang.value = Lang.ko;
      });
      chartView.value = const ChartView();
      final store = sampleCatalogue(now);
      final history = UndoHistory.attach(store.db);
      final doc = _Doc();
      addTearDown(doc.said.close);
      final reader = SyncCatalogueReader(store, remember: true);
      await t.pumpWidget(
        // The app builds its shell again for a language.
        ListenableBuilder(
          listenable: appLang,
          builder: (context, _) => MaterialApp(
            theme: AppTheme.light(),
            home: AppShell(
              initialView: view,
              reader: reader,
              store: store,
              session: doc,
              clock: () => now,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> changed() async {
        doc.said.add(DocumentChange.content);
        await t.pumpAndSettle();
      }

      final first = words(t, area);
      expect(first, contains('#07'));

      // The screen's language: stage names and weekdays.
      appLang.value = Lang.ja;
      await t.pumpAndSettle();
      final ja = words(t, area);
      expect(ja, isNot(first), reason: 'language');
      expect(ja, contains('原画'));
      appLang.value = Lang.ko;
      await t.pumpAndSettle();
      expect(words(t, area), first);

      // A work renamed.
      final g = store.partGroups().first;
      store.renameWork(g.workId, '새 제목 XYZ');
      await changed();
      expect(words(t, area), contains('새 제목 XYZ'), reason: 'work title');

      // A client renamed (the list's chip).
      if (view == AppView.list) {
        final client = store.clients().first;
        store.renameClient(client.id, '거래처QQ');
        await changed();
        expect(words(t, area), contains('거래처QQ'), reason: 'client');
      }

      // A status, then undo: back to what it showed.
      final before = words(t, area);
      store.setStatusMany([
        for (final x in g.tasks) x.id,
      ], TaskStatus.submitted);
      await changed();
      final after = words(t, area);
      expect(after, isNot(before), reason: 'status');
      history.undo();
      await changed();
      expect(words(t, area), before, reason: 'undo');
      history.redo();
      await changed();
      expect(words(t, area), after, reason: 'redo');
    });
  }
}
