import 'dart:async';

import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/catalogue_reader.dart';
import 'package:anisched/src/services/document_session.dart';
import 'package:anisched/src/services/recovery_snapshots.dart';
import 'package:anisched/src/ui/document_menu.dart';
import 'package:anisched/src/ui/format.dart';
import 'package:anisched/src/ui/other_devices.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

/// Several devices on one document (유저 2026-12-02): a short line when
/// another device's changes are merged in, and the other devices shown
/// small beside the document's name.
final now = DateTime.utc(2026, 11, 27, 14);

class _Doc implements DocumentSessionBase {
  final said = StreamController<DocumentChange>.broadcast(sync: true);

  @override
  Stream<DocumentChange> get changes => said.stream;
  @override
  DocumentRef? get document =>
      const DocumentRef(location: '/x/11월.anisched', name: '11월.anisched');
  @override
  bool get dirty => false;
  @override
  List<RecentDocument> get recents => const [];
  @override
  Object? get lastSaveError => null;
  @override
  Future<bool> needsReconnect(DocumentRef ref) async => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a device by its name, or its platform where the name says '
      'nothing; how long ago', () {
    DeviceRow d(String name, String platform) =>
        (id: 'x', name: name, platform: platform, editedAt: null, savedAt: now);
    expect(deviceText(d('Studio-PC', 'windows')), 'Studio-PC');
    expect(deviceText(d('localhost', 'ios')), 'iOS');
    expect(deviceText(d('', 'android')), 'Android');
    expect(agoText(now, now.add(const Duration(seconds: 20))), '방금');
    expect(agoText(now, now.add(const Duration(minutes: 5))), '5분 전');
    expect(agoText(now, now.add(const Duration(hours: 3))), '3시간 전');
    expect(agoText(now, now.add(const Duration(days: 2))), '2일 전');
  });

  Future<(_Doc, Object)> pump(WidgetTester t, {String? self}) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    for (final (id, name, platform, minutes) in [
      ('me', 'MY-PC', 'windows', 1),
      ('pad', 'localhost', 'ios', 5),
    ]) {
      store.db.execute(
        'INSERT INTO devices (id, name, platform, edited_at, saved_at) '
        'VALUES (?, ?, ?, ?, ?);',
        [
          id,
          name,
          platform,
          now.subtract(Duration(minutes: minutes)).millisecondsSinceEpoch,
          now.subtract(Duration(minutes: minutes)).millisecondsSinceEpoch,
        ],
      );
    }
    final doc = _Doc();
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          initialView: AppView.list,
          reader: SyncCatalogueReader(store),
          store: store,
          session: doc,
          picker: const PathPromptPicker(),
          deviceId: self,
          clock: () => now,
        ),
      ),
    );
    await t.pumpAndSettle();
    return (doc, store);
  }

  testWidgets('the other devices beside the name: this one left out', (
    t,
  ) async {
    await pump(t, self: 'me');
    final mark = find.byKey(const Key('other-devices'));
    expect(mark, findsOneWidget);
    final tip = t.widget<Tooltip>(mark).message!;
    expect(tip, contains('iOS · 5분 전'));
    expect(tip, isNot(contains('MY-PC')));
  });

  testWidgets('no device id (the browser): no mark', (t) async {
    await pump(t);
    expect(find.byKey(const Key('other-devices')), findsNothing);
  });

  testWidgets('merged in: one short line, not a pile', (t) async {
    final (doc, _) = await pump(t, self: 'me');
    doc.said
      ..add(DocumentChange.merged)
      ..add(DocumentChange.merged);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('다른 기기의 변경을 반영했어요'), findsOneWidget);
  });

  testWidgets('the state icon after a merge says so', (t) async {
    final doc = _Doc();
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) {
            final s = SaveState.of(
              context,
              doc,
              RemoteMerged((
                path: 'x',
                takenAt: now,
                reason: SnapshotReason.values.first,
                size: 0,
              )),
            );
            return Text(s.word);
          },
        ),
      ),
    );
    expect(find.text('다른 기기의 변경을 반영했어요'), findsOneWidget);
  });

  // A phone with a long document name and the other devices' mark: the
  // name is cut, the bar never overflows.
  testWidgets('a long name on a phone is cut beside the devices mark', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = sampleCatalogue(now);
    store.db.execute(
      'INSERT INTO devices (id, name, platform, edited_at, saved_at) '
      "VALUES ('pad', 'localhost', 'ios', 0, 0);",
    );
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(
          initialView: AppView.list,
          reader: SyncCatalogueReader(store),
          store: store,
          session: _Long(),
          picker: const PathPromptPicker(),
          deviceId: 'me',
          clock: () => now,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byKey(const Key('other-devices')), findsOneWidget);
  });
}

class _Long extends _Doc {
  @override
  DocumentRef? get document => const DocumentRef(
    location: '/x/a.anisched',
    name: 'Planning de décembre pour le studio.anisched',
  );
}
