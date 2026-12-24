import 'dart:io';

import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/document_files.dart';
import 'package:anisched/src/services/document_session.dart';
import 'package:anisched/src/ui/document_menu.dart';
import 'package:anisched/src/ui/main_menu.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_session.dart';

void main() {
  saveAsTests();
  fileMenuTests();
  testWidgets('untitled shows 무제; 저장 binds a file and shows its name', (
    t,
  ) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final tmp = Directory.systemTemp.createTempSync('anisched-ui-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final working = '${tmp.path}/anisched.db';
    final db = openAppDatabase(working);
    addTearDown(db.close);
    final session = (await t.runAsync(
      () => DocumentSession.open(
        writer: db,
        workingPath: working,
        folder: tmp.path,
        files: const PathDocumentFiles(),
        autosaveDelay: const Duration(hours: 1),
      ),
    ))!;
    final store = CatalogueStore(db);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          reader: SyncCatalogueReader(store),
          store: store,
          session: session,
          picker: const PathPromptPicker(),
        ),
      ),
    );
    await t.pump();
    await t.tap(find.byKey(const Key('file-menu')));
    await t.pumpAndSettle();
    expect(find.text('무제'), findsOneWidget, reason: 'the menu names it');
    expect(find.byKey(const Key('file-save-as')), findsOneWidget);
    expect(find.byKey(const Key('file-open')), findsOneWidget);
    await t.tapAt(const Offset(1270, 700));
    await t.pumpAndSettle();

    final target = '${tmp.path}/cloud/일정';
    Directory('${tmp.path}/cloud').createSync();
    await t.runAsync(
      () => session.saveAs(
        DocumentRef(location: '$target.anisched', name: '일정.anisched'),
      ),
    );
    await t.pump();
    expect(session.document?.location, '$target.anisched');
    expect(File('$target.anisched').existsSync(), isTrue);
    await t.tap(find.byKey(const Key('file-menu')));
    await t.pumpAndSettle();
    expect(find.text('일정'), findsOneWidget);
  });

  for (final browser in [false, true]) {
    testWidgets('the menu words (browser: $browser)', (t) async {
      final tmp = Directory.systemTemp.createTempSync('anisched-ui-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final working = '${tmp.path}/anisched.db';
      final db = openAppDatabase(working);
      addTearDown(db.close);
      final session = (await t.runAsync(
        () => DocumentSession.open(
          writer: db,
          workingPath: working,
          folder: tmp.path,
          files: const PathDocumentFiles(),
          autosaveDelay: const Duration(hours: 1),
        ),
      ))!;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: _MenuButton(
              DocumentMenu(
                session: session,
                picker: const PathPromptPicker(),
                browser: browser,
              ),
            ),
          ),
        ),
      );
      await t.tap(find.byKey(const Key('file-menu')));
      await t.pumpAndSettle();
      expect(find.text('파일로 내보내기'), browser ? findsOneWidget : findsNothing);
      expect(find.text('파일 열기'), browser ? findsOneWidget : findsNothing);
      expect(find.text('저장'), browser ? findsNothing : findsOneWidget);
      expect(find.text('열기'), browser ? findsNothing : findsOneWidget);
    });
  }
}

/// The head's menu button on its own.
class _MenuButton extends StatelessWidget {
  const _MenuButton(this.file);

  final DocumentMenu file;

  @override
  Widget build(BuildContext context) => TextButton(
    key: const Key('file-menu'),
    onPressed: () => showMainMenu(context, file: file, places: const []),
    child: const Text('☰'),
  );
}

/// Remembers the name Save As was asked for.
class _NamePicker implements DocumentPicker {
  String? asked;
  int picks = 0;

  @override
  Future<DocumentRef?> pickOpen(BuildContext context) async {
    picks++;
    return null;
  }

  @override
  Future<bool> saveAs(
    BuildContext context,
    DocumentSessionBase session,
    String suggestedName,
  ) async {
    asked = suggestedName;
    return false;
  }
}

void saveAsTests() {
  test('a typed name is the file\'s, its extension taken off', () {
    expect(saveAsName(' abc.anisched '), 'abc');
    expect(saveAsName('abc.ANISCHED'), 'abc');
    expect(saveAsName('11월 일정'), '11월 일정');
  });

  testWidgets('Save As asks the name first: no extension in the field', (
    t,
  ) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final tmp = Directory.systemTemp.createTempSync('anisched-ui-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final working = '${tmp.path}/anisched.db';
    final db = openAppDatabase(working);
    addTearDown(db.close);
    final session = (await t.runAsync(
      () => DocumentSession.open(
        writer: db,
        workingPath: working,
        folder: tmp.path,
        files: const PathDocumentFiles(),
        autosaveDelay: const Duration(hours: 1),
      ),
    ))!;
    final picker = _NamePicker();
    final store = CatalogueStore(db);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          reader: SyncCatalogueReader(store),
          store: store,
          session: session,
          picker: picker,
        ),
      ),
    );
    await t.pump();
    await t.tap(find.byKey(const Key('file-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('file-save-as')));
    await t.pumpAndSettle();
    final field = t.widget<TextField>(find.byKey(const Key('name-input')));
    expect(field.controller!.text, '무제', reason: 'the name, no extension');
    expect(field.decoration!.suffixText, '.anisched', reason: 'shown faint');
    await t.enterText(find.byKey(const Key('name-input')), 'abc.anisched');
    await t.tap(find.byKey(const Key('name-ok')));
    await t.pumpAndSettle();
    expect(picker.asked, 'abc.anisched', reason: 'one extension, not two');
  });
}

/// A session for the menu alone: a bound document or none, dirty or
/// clean, some recents; counts its saves.
class _FakeSession implements DocumentSessionBase {
  _FakeSession({
    this.document,
    this.recents = const [],
    this.unreachable = false,
  });

  /// Every open fails (the file cannot be reached).
  final bool unreachable;
  final opened = <String>[];

  @override
  final DocumentRef? document;
  @override
  bool get dirty => false;
  @override
  final List<RecentDocument> recents;

  int saves = 0;
  final forced = <bool>[];
  final asked = <String>[];

  @override
  Future<void> save({bool force = false}) async {
    saves++;
    forced.add(force);
  }

  @override
  Future<bool> needsReconnect(DocumentRef ref) async {
    asked.add(ref.location);
    return false;
  }

  @override
  Future<void> openDocument(DocumentRef ref) async {
    opened.add(ref.location);
    if (unreachable) throw const FileSystemException('gone');
  }

  @override
  Stream<DocumentChange> get changes => const Stream.empty();

  @override
  Object? get lastSaveError => null;

  @override
  bool hasLastWritten(DocumentRef ref) => false;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

DocumentRef _ref(String name) =>
    DocumentRef(location: '/docs/$name.anisched', name: '$name.anisched');

Future<void> _pumpMenu(
  WidgetTester t,
  _FakeSession session, {
  DocumentPicker picker = const PathPromptPicker(),
}) async {
  await t.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      theme: AppTheme.light(),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: _MenuButton(
            DocumentMenu(session: session, picker: picker, browser: false),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.byKey(const Key('file-menu')));
  await t.pumpAndSettle();
}

void fileMenuTests() {
  // Anicel's file menu (유저 2026-11-29): 새로 · 열기 · 저장 · 다른 이름으로
  // 저장; 저장 writes now and greys when nothing is unsaved.
  // 저장 is never greyed: pressed, it writes, changes or not (유저
  // 2026-11-29), then a short 「저장함」.
  testWidgets('four items; 저장 writes even when clean, then 저장함', (t) async {
    final clean = _FakeSession(document: _ref('일정'));
    await _pumpMenu(t, clean);
    for (final k in ['file-new', 'file-open', 'file-save', 'file-save-as']) {
      expect(find.byKey(Key(k)), findsOneWidget, reason: k);
    }
    // Each says its key, resting on it.
    expect(find.byTooltip('저장  Ctrl+S'), findsOneWidget);
    await t.tap(find.byKey(const Key('file-save')));
    await t.pumpAndSettle();
    expect(clean.saves, 1, reason: 'one write with nothing changed');
    expect(clean.forced, [true], reason: 'past the clean shortcut');
    expect(find.byKey(const Key('file-saved')), findsOneWidget);
    expect(find.text('저장함'), findsOneWidget);

    // Untitled: 저장 asks the name first, as 다른 이름으로 저장.
    final untitled = _FakeSession();
    await _pumpMenu(t, untitled);
    await t.tap(find.byKey(const Key('file-save')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('name-input')), findsOneWidget);
    expect(untitled.saves, 0);
  });

  testWidgets('recent files: no line with none; their names right there', (
    t,
  ) async {
    await _pumpMenu(t, _FakeSession(document: _ref('일정')));
    expect(find.byKey(const Key('file-recent')), findsNothing);

    final now = DateTime(2026, 11, 29);
    final session = _FakeSession(
      document: _ref('일정'),
      recents: [
        (ref: _ref('일정'), openedAt: now, needsReconnect: false),
        (ref: _ref('10월 정산'), openedAt: now, needsReconnect: false),
        (ref: _ref('MV 콘티'), openedAt: now, needsReconnect: false),
      ],
    );
    await _pumpMenu(t, session);
    expect(find.byKey(const Key('file-recent')), findsOneWidget);
    // Opening the menu asks once per row shown whether it still reaches.
    expect(session.asked, [_ref('10월 정산').location, _ref('MV 콘티').location]);
    expect(find.text('10월 정산'), findsOneWidget);
    expect(find.text('MV 콘티'), findsOneWidget);
    // The open document is not among them; no extension shown.
    expect(find.byKey(const Key('file-recent-2')), findsNothing);
    expect(find.textContaining('.anisched'), findsNothing);
    expect(find.textContaining('다시 연결'), findsNothing);
  });

  // A row whose last open failed says so; pressed, it is tried once and,
  // still out of reach, the picker asks for it again (Anicel's way).
  testWidgets('a row to reconnect: marked; tried, then picked again', (
    t,
  ) async {
    final now = DateTime(2026, 11, 29);
    final picker = _NamePicker();
    final session = _FakeSession(
      document: _ref('일정'),
      unreachable: true,
      recents: [
        (ref: _ref('10월 정산'), openedAt: now, needsReconnect: true),
        (ref: _ref('MV 콘티'), openedAt: now, needsReconnect: false),
      ],
    );
    await _pumpMenu(t, session, picker: picker);
    final gone = find.byKey(const Key('file-recent-0'));
    expect(
      find.descendant(of: gone, matching: find.byIcon(Icons.link_off)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: gone, matching: find.text('— 다시 연결')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('file-recent-1')),
        matching: find.byIcon(Icons.link_off),
      ),
      findsNothing,
    );
    await t.tap(gone);
    await t.pumpAndSettle();
    expect(session.opened, [_ref('10월 정산').location]);
    expect(picker.picks, 1, reason: 'asked for it again');
    expect(find.byType(AlertDialog), findsNothing, reason: 'no error box');
  });

  // The menu's keys, through the shell: 다른 이름으로 저장 asks the name.
  testWidgets('Ctrl+Shift+S opens 다른 이름으로 저장', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final tmp = Directory.systemTemp.createTempSync('anisched-ui-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final working = '${tmp.path}/anisched.db';
    final db = openAppDatabase(working);
    addTearDown(db.close);
    final session = (await t.runAsync(
      () => DocumentSession.open(
        writer: db,
        workingPath: working,
        folder: tmp.path,
        files: const PathDocumentFiles(),
        autosaveDelay: const Duration(hours: 1),
      ),
    ))!;
    final store = CatalogueStore(db);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          reader: SyncCatalogueReader(store),
          store: store,
          session: session,
          picker: const PathPromptPicker(),
        ),
      ),
    );
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('name-input')), findsOneWidget);
  });

  // 유저 2026-12-24: 「저장버튼이 보여야 직관적」.
  testWidgets('the head\'s 저장: a dot while something waits; it saves; red '
      'with the error\'s window when it could not', (t) async {
    final session = FakeSession.named('일정', dirty: true);
    Future<void> pump() => t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SaveButton(
            key: UniqueKey(),
            menu: DocumentMenu(
              session: session,
              picker: const PathPromptPicker(),
              browser: false,
            ),
          ),
        ),
      ),
    );
    await pump();
    final button = find.byKey(const Key('save'));
    final dot = find.byKey(const Key('head-dot'));
    expect(dot, findsOneWidget);
    await t.tap(button);
    await t.pumpAndSettle();
    expect(session.saves, 1);
    expect(find.text('저장함'), findsOneWidget);
    session.dirty = false;
    await pump();
    expect(dot, findsNothing, reason: 'all saved');
    session.lastSaveError = const FileSystemException('gone');
    await pump();
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('doc-trouble')), findsOneWidget);
    expect(session.saves, 1);
  });
}
