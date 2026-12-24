import 'package:anisched/src/models/catalogue.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/device_settings.dart';
import 'package:anisched/src/services/sample_data.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/store_reads.dart';

/// The example catalogue in each language the app ships (유저 2026-12-02):
/// its names change, nothing else does.
void main() {
  final now = DateTime(2026, 12, 2, 15);
  final shipped = LanguageChoice.values.where((l) => l.tag != null).toList();

  List<String> wordsOf(LanguageChoice lang) {
    final w = sampleWords(lang);
    return [
      w.clients.$1,
      w.clients.$2,
      w.clients.$3,
      w.works.$1,
      w.works.$2,
      w.works.$3,
      w.works.$4,
      w.works.$5,
      w.movie,
      w.storyboard,
      w.characters.$1,
      w.characters.$2,
      w.characters.$3,
      w.events.$1,
      w.events.$2,
      w.events.$3,
    ];
  }

  CatalogueStore fill(LanguageChoice lang) {
    final store = CatalogueStore(openAppDatabase(':memory:'), clock: () => now);
    addTearDown(store.db.close);
    fillSample(store, now, lang: lang);
    return store;
  }

  /// Tables of the seeded stage, role and preset names, the same in every
  /// language (a stage may share a name with an item: 콘티).
  bool seeded(Object? table) =>
      RegExp('stage|role|preset').hasMatch(table.toString());

  /// Every row of every table, with [lang]'s words (and the sort keys made
  /// from them) replaced by their place in the table of words.
  String shape(CatalogueStore store, LanguageChoice lang) {
    final slot = <Object?, String>{};
    for (final (i, w) in wordsOf(lang).indexed) {
      slot[w] = slot[naturalSortKey(w)] = '<$i>';
    }
    final tables = store.db.select(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite_%' ORDER BY name;",
    );
    return [
      for (final t in tables)
        for (final r in store.db.select(
          'SELECT * FROM "${t['name']}" ORDER BY rowid;',
        ))
          '${t['name']}: ${r.values.map((v) => seeded(t['name']) ? v : slot[v] ?? v).join(' | ')}',
    ].join('\n');
  }

  test('the five languages are the five the screens show', () {
    expect(shipped, hasLength(Lang.values.length));
    expect({for (final l in Lang.values) l.choice}, shipped.toSet());
  });

  test('every language names everything, each name once', () {
    for (final lang in shipped) {
      final words = wordsOf(lang);
      expect(words.every((w) => w.trim() == w && w.isNotEmpty), isTrue);
      expect(words.toSet(), hasLength(words.length), reason: lang.name);
    }
  });

  test('numbers, dates and shape are the same in every language', () {
    final korean = shape(fill(LanguageChoice.ko), LanguageChoice.ko);
    expect(korean, contains('<3>'), reason: 'the words were found');
    for (final lang in shipped) {
      expect(shape(fill(lang), lang), korean, reason: lang.name);
    }
  });

  test('only the Korean example has Korean in it, but for the stages', () {
    final hangul = RegExp('[가-힣]');
    for (final lang in shipped) {
      final store = fill(lang);
      // Stage, role and preset names are seeded data the screens label in
      // the user's language.
      final seeded = {
        ...defaultStageNames,
        for (final w in store.works())
          for (final s in store.stages(w.id)) s.name,
        for (final r in store.roles()) ...[r.name, ...r.stages],
        for (final p in store.presets()) ...[p.name, ...p.stages],
      };
      final found = <String>{};
      for (final t in store.db.select(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%';",
      )) {
        for (final r in store.db.select('SELECT * FROM "${t['name']}";')) {
          for (final v in r.values.whereType<String>()) {
            if (hangul.hasMatch(v) && !seeded.contains(v)) found.add(v);
          }
        }
      }
      if (lang == LanguageChoice.ko) {
        expect(found, containsAll(['별빛 정류장', '아후레코']));
      } else {
        expect(found, isEmpty, reason: lang.name);
      }
    }
  });

  test('enough cards to fill a desktop window, of every kind', () {
    // 관제 2026-12-02: the scenes at 1600×900 looked empty below.
    final store = fill(LanguageChoice.ko);
    final groups = store.partGroups();
    expect(groups.length, inInclusiveRange(10, 12));
    expect(store.works(), hasLength(5));
    expect(
      {
        for (final g in groups)
          if (g.kind == GroupKind.items) g.stageName,
      },
      {'콘티', '캐릭터디자인'},
    );
    expect(
      {for (final g in groups) (g.workId, g.episodeNumber)}.length,
      greaterThan(store.works().length),
      reason: 'a work with more than one episode',
    );
    // Received on different days: on five lanes the bars fit. Two cards
    // wait to be planned, in the strip.
    store
      ..settings.parallelLanes = 5
      ..clearLanePins();
    final l = store.calendarLayout();
    expect(l.unplaced, hasLength(2));
    expect(l.layout.spans, hasLength(groups.length - 2));
    expect(l.layout.laneOf.values.where((v) => v >= 5), isEmpty);
  });

  test('the device\'s choice is not a language of its own', () {
    expect(() => sampleWords(LanguageChoice.device), throwsArgumentError);
  });
}
