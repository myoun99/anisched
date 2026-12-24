// The guide's pictures (anisched-site/guide, as Anicel's): screens and
// panels, and every button the pages name cut out of the real screen by
// its widget key, light, at twice its size — in each of the five
// languages, the example document in that language. A button with words
// on it goes to its language's folder; one that is only an icon is the
// same in every language and goes once to the shared folder. Run:
//   flutter test tool/capture/guide_shots_test.dart
// PNGs land in build/guide-shots/<lang>/img/ and build/guide-shots/img/,
// laid out as the site's guide/ folder. SHOTS=start,screen limits the run.
import 'dart:io';

import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/empty_start.dart';
import 'package:anisched/src/ui/selection_bar.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test/support/hands.dart';
import 'capture_test.dart'
    show MenuSession, Scenario, byKeyPrefix, loadFonts, shoot;
import 'site_shots_test.dart' show dressed, langs, timing;

/// The guide's desktop window and a phone.
const desk = Size(1280, 800);
const phone = Size(390, 844);

final out = Directory('build/guide-shots');

/// A language's picture.
File own(String dir, String name) => File('${out.path}/$dir/img/$name.png');

/// A picture the same in every language.
File shared(String name) => File('${out.path}/img/$name.png');

/// The example document's name, as a user would call it.
const docName = {
  Lang.ja: '12月のスケジュール',
  Lang.ko: '12월 일정',
  Lang.en: 'December schedule',
  Lang.fr: 'Planning de décembre',
  Lang.zhHans: '12月日程',
};

/// A document named as the user would see it.
MenuSession named(String name) => MenuSession(
  document: DocumentRef(
    location: '/docs/$name.anisched',
    name: '$name.anisched',
  ),
);

Future<void> settle(WidgetTester t, Size size) => t.pumpAndSettle();

/// One shot of the guide: what it plays and what it keeps.
typedef GuideShot = ({
  AppView view,
  Size size,
  Scenario act,
  bool blank,
  bool session,
  void Function(CatalogueStore store)? prepare,

  /// The screen itself, under this name (null: only its pieces).
  String? screen,

  /// Pieces with words (a language's own) and without (shared), by key.
  Map<String, Finder> worded,
  Map<String, Finder> plain,
});

final shots = <String, List<GuideShot>>{
  // 처음 시작: an empty document's first screen — register, or the
  // example to look around.
  'start': [
    (
      view: AppView.list,
      size: desk,
      act: settle,
      blank: true,
      session: true,
      prepare: null,
      screen: 'start-empty',
      worded: {
        'icon-empty-register': find.byKey(const Key('empty-register')),
        'icon-empty-sample': find.byKey(const Key('empty-sample')),
        // The words and buttons with their margin, not the whole empty view.
        'start-empty-panel': find.descendant(
          of: find.byType(EmptyStart),
          matching: find.byType(SingleChildScrollView),
        ),
      },
      plain: const {},
    ),
  ],
  // 화면 구성: the whole window, its top bar, tabs and time bar; a phone.
  'screen': [
    (
      view: AppView.list,
      size: desk,
      act: settle,
      blank: false,
      session: true,
      prepare: timing,
      screen: 'overview',
      worded: {
        for (final v in AppView.tabs)
          if (v != AppView.dashboard)
            'icon-tab-${v.name}': find.byKey(Key('view-tab-${v.name}')),
        'icon-file-menu': find.byKey(const Key('file-menu')),
        'timer-bar': find.byKey(const Key('timer-pill')),
      },
      plain: {
        'icon-tab-dashboard': find.byKey(const Key('view-tab-dashboard')),
        'icon-undo': find.byKey(const Key('undo')),
        'icon-redo': find.byKey(const Key('redo')),
        'icon-timer-toggle': find.byKey(const Key('timer-toggle')),
      },
    ),
    (
      view: AppView.list,
      size: phone,
      act: settle,
      blank: false,
      session: true,
      prepare: dressed,
      screen: 'overview-phone',
      worded: const {},
      plain: const {},
    ),
    // A line picked: the selection bar above the time bar.
    (
      view: AppView.list,
      size: desk,
      act: pickTwo,
      blank: false,
      session: true,
      prepare: dressed,
      screen: null,
      worded: {'selection-bar': find.byType(SelectionBar)},
      plain: const {},
    ),
  ],
};

/// Two lines picked (a long press, then a tap).
Future<void> pickTwo(WidgetTester t, Size size) async {
  await t.pumpAndSettle();
  final lines = byKeyPrefix('line-');
  await pickRow(t, lines.at(0));
  await t.pumpAndSettle();
  await t.tap(lines.at(2));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadFonts);
  final only = Platform.environment['SHOTS']?.split(',').toSet();
  for (final MapEntry(key: page, value: list) in shots.entries) {
    if (only != null && !only.contains(page)) continue;
    for (final (i, s) in list.indexed) {
      for (final MapEntry(key: lang, value: dir) in langs.entries) {
        // The shared pieces once, from the first language.
        final first = lang == langs.keys.first;
        testWidgets('$page-$i $dir', (t) async {
          final sink = File('${out.path}/.scratch/$page-$i-$dir.png');
          await shoot(
            t,
            base: 'guide-$page',
            view: s.view,
            act: s.act,
            size: s.size,
            dark: false,
            lang: lang,
            blank: s.blank,
            session: s.session ? named(docName[lang]!) : null,
            prepare: s.prepare,
            file: s.screen == null ? sink : own(dir, s.screen!),
            crops: {
              for (final MapEntry(key: name, value: f) in s.worded.entries)
                own(dir, name): f,
              if (first)
                for (final MapEntry(key: name, value: f) in s.plain.entries)
                  shared(name): f,
            },
          );
        });
      }
    }
  }
}
