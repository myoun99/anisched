import 'dart:async';

import 'package:anisched/src/core/size_class.dart';
import 'package:anisched/src/models/catalogue.dart';

import 'dart:io';

import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/document_files.dart';
import 'package:anisched/src/services/document_session.dart';
import 'package:anisched/src/services/undo_history.dart' as undo;
import 'package:anisched/src/services/work_timer.dart';
import 'package:anisched/src/ui/document_menu.dart';
import 'package:anisched/src/ui/frame.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:anisched/src/ui/views/chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fonts.dart';
import 'support/hands.dart';
import 'support/layout_check.dart';

/// Save As without the platform's window: into [folder].
class _Folder implements DocumentPicker {
  _Folder(this.folder);

  final String folder;

  @override
  Future<DocumentRef?> pickOpen(BuildContext context) async => null;

  @override
  Future<bool> saveAs(
    BuildContext context,
    DocumentSessionBase session,
    String suggestedName,
  ) async {
    await session.saveAs(
      DocumentRef(location: '$folder/$suggestedName', name: suggestedName),
    );
    return true;
  }
}

/// The app from an empty document to a saved one, by the hand alone:
/// registered, its schedule moved, planned, worked on by the timer, a cut
/// done, undone and done again, saved, another begun, the first opened
/// again with all of it there.
void main() {
  setUpAll(loadAppFonts);

  const screens = [
    Size(390, 844),
    Size(844, 390),
    Size(820, 1180),
    Size(1440, 900),
  ];
  for (final (i, lang) in Lang.values.indexed) {
    // Every language somewhere, every screen in the user's own.
    final on = lang == Lang.ko ? screens : [screens[i % screens.length]];
    for (final size in on) {
      testWidgets('$size ${lang.name}: from nothing to a saved document', (
        t,
      ) async {
        appLang.value = lang;
        chartView.value = const ChartView();
        t.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        final tmp = Directory.systemTemp.createTempSync('anisched_walk');
        addTearDown(() {
          t.view.reset();
          appLang.value = Lang.ko;
          tmp.deleteSync(recursive: true);
        });
        var now = DateTime(2026, 11, 27, 9);
        final db = openAppDatabase('${tmp.path}/working.db');
        undo.UndoHistory.attach(db);
        final session = (await t.runAsync(
          () => DocumentSession.open(
            writer: db,
            workingPath: '${tmp.path}/working.db',
            folder: tmp.path,
            files: const PathDocumentFiles(),
            autosaveDelay: const Duration(hours: 1),
            clock: () => now.toUtc(),
          ),
        ))!;
        final store = CatalogueStore(db, clock: () => now);
        final timer = WorkTimerStore(db, clock: () => now);
        await t.pumpWidget(
          MaterialApp(
            locale: lang.locale,
            supportedLocales: [for (final l in Lang.values) l.locale],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: AppTheme.light(lang),
            home: AppShell(
              initialView: AppView.dashboard,
              reader: SyncCatalogueReader(store),
              store: store,
              timer: timer,
              session: session,
              picker: _Folder(tmp.path),
              clock: () => now,
            ),
          ),
        );

        void check(String at, {bool window = false}) {
          expect(t.takeException(), isNull, reason: at);
          expect(layoutTroubles(t, window: window), isEmpty, reason: at);
        }

        Future<void> settle() async {
          await t.pump();
          await t.pump();
        }

        Future<void> tapOn(Finder f) async {
          await t.ensureVisible(f.first);
          await t.pump();
          await t.tap(f.first);
          await settle();
        }

        Future<void> tap(String key) => tapOn(find.byKey(Key(key)));

        /// Lets real files be read and written, until [done].
        Future<void> until(bool Function() done, String what) async {
          for (var k = 0; k < 100 && !done(); k++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)),
            );
            await settle();
          }
          expect(done(), isTrue, reason: what);
          await settle();
        }

        Future<void> forReal(String key, bool Function() done) async {
          await t.tap(find.byKey(Key(key)));
          await until(done, key);
        }

        Future<void> make(String field, String name) async {
          await tap(field);
          await t.enterText(find.byKey(const Key('pick-search')), name);
          await settle();
          await tap('pick-create');
        }

        PartGroup card() => store.partGroups(includeDone: true).first;
        await settle();

        /// Every screen and the windows over them, as they are now.
        Future<void> look(String at) async {
          for (final v in AppView.tabs) {
            await tap('view-tab-${v.name}');
            check('$at: ${v.name}');
          }
          await tap('stats-table');
          check('$at: the table');
          await tap('stats-summary');
          await tap('file-menu');
          check('$at: the menu', window: true);
          await tap('menu-settings');
          check('$at: the settings');
          await tap('head-back');
        }

        // ---- opened for the first time: nothing there ----
        await look('empty');

        // ---- registered ----
        await tap('view-tab-register');
        check('an empty form');
        await make('pick-client', 'Sky');
        await make('pick-work', 'Star Stop');
        await make('pick-episode', '7');
        await make('pick-part', 'A');
        await tap('stage-LO'); // off: one stage is one card
        await tap('reg-due-원화');
        await t.tap(find.text('30').last);
        await t.pump();
        await t.tap(
          find
              .descendant(
                of: find.byType(DatePickerDialog),
                matching: find.byType(TextButton),
              )
              .last,
        );
        await settle();
        await t.enterText(find.byKey(const Key('reg-first')), '1');
        await t.enterText(find.byKey(const Key('reg-last')), '4');
        await settle();
        await tap('cut-add-range');
        check('ready to register');
        await tap('register');
        expect(card().total, 4);
        expect(card().stageName, '원화');

        // ---- its schedule moved ----
        await tap('view-tab-timeline');
        final was = (card().kickoffAt!, card().dueAt!);
        final bar = find.descendant(
          of: find.byKey(Key('tl-bar-${card().key}')),
          matching: find.byKey(const Key('bar-face')),
        );
        final day =
            t.getRect(find.byKey(const Key('ruler-press')).first).width /
            ChartWindow.of(
              now,
              SizeClass.ofWidth(
                size.width - (size.width > size.height ? AppFrame.tabRail : 0),
              ),
              chartView.value,
            ).days;
        final grip = await hold(
          t,
          t.getRect(bar).centerLeft + Offset(day / 2, 0),
        );
        for (var k = 0; k < 6; k++) {
          await grip.moveBy(Offset(day * 2 / 6, 0));
          await t.pump(const Duration(milliseconds: 20));
        }
        await grip.up();
        await settle();
        expect(
          card().dueAt!.difference(was.$2).inDays,
          2,
          reason: 'carried two days on',
        );
        check('moved');

        // ---- into the plan, from the strip ----
        await tap('view-tab-work');
        expect(card().unplanned, isTrue);
        check('not planned yet');
        await tap('unplanned-${card().key}');
        expect(card().unplanned, isFalse);
        check('planned');
        await tapOn(
          find.descendant(
            of: find.byWidgetPredicate(
              (w) => '${w.key}'.contains("'work-bar-"),
            ),
            matching: find.byKey(const Key('bar-tap')),
          ),
        );
        expect(find.byKey(Key('details-${card().key}')), findsOneWidget);
        check('its card');

        // ---- an hour and a half on the timer ----
        await tap('card-start');
        final on = timer.running()!.taskId!;
        now = now.add(const Duration(minutes: 90));
        await tap('timer-toggle');
        expect(timer.running(), isNull);
        expect(timer.workedOn(on), const Duration(minutes: 90));

        // ---- a cut done, taken back, and done again ----
        TaskStatus status() =>
            card().tasks.firstWhere((x) => x.id == on).status;
        await tap('cut-done-$on');
        expect(status(), TaskStatus.submitted);
        await tap('undo');
        expect(status(), isNot(TaskStatus.submitted));
        check('taken back');
        await tap('redo');
        expect(status(), TaskStatus.submitted);

        // ---- saved, another begun, the first opened again ----
        await tap('save');
        expect(t.takeException(), isNull, reason: 'asking where to save');
        await t.enterText(find.byKey(const Key('name-input')), 'walk');
        await t.pump();
        await forReal(
          'name-ok',
          () => session.document?.name == 'walk.anisched' && !session.dirty,
        );
        expect(File('${tmp.path}/walk.anisched').existsSync(), isTrue);
        final before = card();
        await tap('file-menu');
        check('the menu', window: true);
        await forReal(
          'file-new',
          () => store.partGroups(includeDone: true).isEmpty,
        );
        check('a new document');
        await tap('file-menu');
        await t.ensureVisible(find.byKey(const Key('file-recent-0')));
        await t.pump();
        await forReal(
          'file-recent-0',
          () => store.partGroups(includeDone: true).isNotEmpty,
        );
        final after = card();
        expect(after.total, 4);
        expect(after.dueAt, before.dueAt);
        expect(after.planSpans.length, before.planSpans.length);
        expect(after.handed, 1);
        expect(after.worked, const Duration(minutes: 90));
        await look('opened again');

        // ---- the last of it done: nothing left in hand ----
        await tap('view-tab-timeline');
        if (find.byKey(const Key('card-finish')).evaluate().isEmpty) {
          await tapOn(
            find.byWidgetPredicate((w) => '${w.key}'.contains("'tl-label-")),
          );
        }
        await tap('card-finish');
        expect(card().handed, 4);
        await tap('card-close');
        await look('all done');

        await t.pumpWidget(const SizedBox());
        var closed = false;
        unawaited(session.close().then((_) => closed = true));
        await until(() => closed, 'closed');
        db.close();
      });
    }
  }
}
