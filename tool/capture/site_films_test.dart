// The home page's films (anisched-site/media): the app itself played by a
// cursor, frame by frame, in each of the five languages. Run:
//   flutter test tool/capture/site_films_test.dart
// then `python3 tool/capture/site_films.py <site>` lays them on their stage
// and writes the site's files. The takes land in build/site-films/<lang>/.
// FILMS=a,b and LANGS=ko,en limit the run.
import 'dart:async';
import 'dart:io';

import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/hold_drag.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'capture_test.dart' show byKeyPrefix, loadFonts, now, raiseApp;
import 'guide_shots_test.dart' show first, named;
import 'example_document.dart';

/// The window filmed: small enough for its words to be read on the page.
const desk = Size(1024, 576);
const phone = Size(390, 844);

const _fps = 30;
const _frame = Duration(microseconds: 1000000 ~/ _fps);

final out = Directory('build/site-films');

/// Where the cursor's tip is, and whether it presses.
typedef Hand = ({Offset at, bool down});

/// A camera on the app: every step of the hand is a run of frames.
class Film {
  Film(this.t, this.size, this._scale);

  final WidgetTester t;
  final Size size;
  final double _scale;
  final hand = ValueNotifier<Hand>((at: Offset.zero, down: false));

  late final RenderRepaintBoundary _picture;
  late final Process _sink;

  /// The time played, which the app's clock goes by.
  Duration played = Duration.zero;

  int get _wide => (size.width * _scale).round();
  int get _high => (size.height * _scale).round();

  Future<void> open(File file, GlobalKey picture) async {
    _picture =
        picture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    file.parent.createSync(recursive: true);
    await t.runAsync(() async {
      _sink = await Process.start('ffmpeg', [
        ...['-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgba'],
        ...['-s', '${_wide}x$_high', '-r', '$_fps', '-i', '-'],
        // Nearly lossless: the stage is laid on afterwards.
        ...['-c:v', 'libx264', '-preset', 'veryfast', '-crf', '8'],
        ...['-pix_fmt', 'yuv444p', file.path],
      ]);
      _sink.stderr.listen(stderr.add);
    });
  }

  Future<void> close() async {
    await t.runAsync(() async {
      await _sink.stdin.close();
      expect(await _sink.exitCode, 0);
    });
  }

  Future<void> _shoot() async {
    played += _frame;
    await t.pump(_frame);
    await t.runAsync(() async {
      final image = await _picture.toImage(pixelRatio: _scale);
      final px = await image.toByteData();
      image.dispose();
      _sink.stdin.add(px!.buffer.asUint8List());
      await _sink.stdin.flush();
    });
  }

  Future<void> wait(int ms) async {
    for (var left = ms * _fps ~/ 1000; left > 0; left--) {
      await _shoot();
    }
  }

  /// The hand goes to [to], easing; a finger that is down takes [g] along.
  Future<void> go(Offset to, {int ms = 650, TestGesture? g}) async {
    final from = hand.value.at;
    final steps = ms * _fps ~/ 1000;
    for (var i = 1; i <= steps; i++) {
      final at = Offset.lerp(
        from,
        to,
        Curves.easeInOutCubic.transform(i / steps),
      )!;
      hand.value = (at: at, down: g != null);
      await g?.moveTo(at);
      await _shoot();
    }
  }

  Future<TestGesture> down() async {
    hand.value = (at: hand.value.at, down: true);
    return t.startGesture(hand.value.at);
  }

  Future<void> up(TestGesture g) async {
    await g.up();
    hand.value = (at: hand.value.at, down: false);
  }

  /// Goes to [f] and presses it; then a look at what came.
  Future<void> press(
    Finder f, {
    int look = 700,
    Offset by = Offset.zero,
  }) async {
    await go(t.getCenter(f) + by);
    final g = await down();
    await wait(100);
    await up(g);
    await wait(look);
  }

  Future<void> pressKey(String key, {int look = 700}) async {
    final f = find.byKey(Key(key));
    await bring(f);
    await press(f.hitTestable().first, look: look);
  }

  /// Scrolls [f] into sight, on film, when it lies out of it.
  Future<void> bring(Finder f) async {
    if (f.hitTestable().evaluate().isNotEmpty) return;
    const ms = 500;
    unawaited(
      Scrollable.ensureVisible(
        t.element(f.first),
        alignment: 0.5,
        duration: const Duration(milliseconds: ms),
        curve: Curves.easeInOutCubic,
      ),
    );
    await wait(ms + 150);
  }

  /// Types [text] into the field [key], a letter at a time.
  Future<void> type(String key, String text) async {
    await pressKey(key, look: 200);
    for (var i = 1; i <= text.length; i++) {
      await t.enterText(find.byKey(Key(key)), text.substring(0, i));
      await wait(170);
    }
  }

  /// Held at [from] until it comes along, carried through [path], let go.
  Future<void> carry(Offset from, List<Offset> path, {bool held = true}) async {
    await go(from);
    final g = await down();
    await wait(held ? dragHold.inMilliseconds + 130 : 130);
    for (final to in path) {
      await go(to, ms: 900, g: g);
      await wait(250);
    }
    await up(g);
    await wait(900);
  }

  CatalogueStore get store => t.widget<AppShell>(find.byType(AppShell)).store!;
}

/// The cursor: an arrow, ringed while it presses. On a phone, a fingertip.
class _Cursor extends CustomPainter {
  _Cursor(this.hand, {required this.finger}) : super(repaint: hand);

  final ValueNotifier<Hand> hand;
  final bool finger;

  @override
  void paint(Canvas canvas, Size size) {
    final (:at, :down) = hand.value;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Colors.white;
    if (finger || down) {
      final r = finger ? (down ? 17.0 : 21.0) : 15.0;
      final ink = Colors.black.withValues(alpha: down ? 0.38 : 0.2);
      canvas
        ..drawCircle(at, r, Paint()..color = ink)
        ..drawCircle(at, r, line);
    }
    if (finger) return;
    final arrow = Path()
      ..moveTo(0, 0)
      ..lineTo(0, 17)
      ..lineTo(4.2, 13.2)
      ..lineTo(7, 19.4)
      ..lineTo(9.8, 18.1)
      ..lineTo(7.1, 12.1)
      ..lineTo(12.6, 12.1)
      ..close();
    final placed = arrow.shift(at);
    canvas
      ..drawPath(placed, Paint()..color = Colors.black)
      ..drawPath(placed, line);
  }

  @override
  bool shouldRepaint(_Cursor old) => old.hand != hand;
}

typedef Take = ({
  AppView view,
  Size size,
  String base,
  void Function(CatalogueStore) prepare,
  Future<void> Function(Film f) play,
});

Take _on(
  AppView view,
  Future<void> Function(Film f) play, {
  Size size = desk,
  String base = 'site-film',
  void Function(CatalogueStore) prepare = dressed,
}) => (view: view, size: size, base: base, prepare: prepare, play: play);

/// The cut blocks of the add form.
Finder get _cells => byKeyPrefix('cell-').hitTestable();

/// The middle of line [n]'s row in the plan.
double _line(Film f, int n) =>
    f.t.getRect(find.byKey(Key('drop-lane-$n'))).center.dy;

/// The first bar on line [n].
Finder _barOn(Film f, int n) {
  final row = f.t.getRect(find.byKey(Key('drop-lane-$n')));
  return find.byElementPredicate((e) {
    if (e.widget.key != const Key('bar-move')) return false;
    final box = e.renderObject;
    return box is RenderBox &&
        row.contains(box.localToGlobal(box.size.center(Offset.zero)));
  }).first;
}

/// The plan with lines to spare: what is carried lands on empty days.
void _roomy(CatalogueStore store) {
  planned(store);
  store
    ..settings.parallelLanes = 7
    ..clearLanePins();
}

/// The recent work pressed and cuts 51 to 54 put in.
Future<void> _fill(Film f) async {
  final work = f.store.partGroups().first.workId;
  await f.pressKey('recent-work-$work');
  await f.type('reg-first', '51');
  await f.type('reg-last', '54');
  await f.pressKey('cut-add-range');
}

final takes = <String, Take>{
  // ---- add ----
  'add-range': _on(AppView.register, (f) async {
    await _fill(f);
    await f.pressKey('register', look: 1500);
  }),
  'add-share': _on(AppView.register, (f) async {
    await _fill(f);
    await f.press(_cells.at(1), look: 250);
    await f.press(_cells.at(2), look: 350);
    await f.pressKey('cut-share', look: 1500);
  }),
  // ---- the schedule ----
  'schedule-card': _on(AppView.timeline, (f) async {
    await f.press(byKeyPrefix('tl-label-').hitTestable().at(1), look: 900);
    final open = byKeyPrefix('cut-done-').hitTestable();
    await f.press(open.last, look: 1600);
  }),
  'schedule-span': _on(AppView.timeline, (f) async {
    for (final span in ['month', 'year']) {
      await f.pressKey('view-button', look: 400);
      await f.pressKey('chart-span-$span', look: 400);
      await f.pressKey('window-close', look: 1300);
    }
  }),
  'today': _on(AppView.dashboard, base: 'dashboard', (f) async {
    await f.press(byKeyPrefix('dash-plan-part:').hitTestable().at(1));
    await f.wait(500);
    await f.press(byKeyPrefix('cut-done-').hitTestable().last, look: 1600);
  }),
  // ---- the plan ----
  'plan-place': _on(AppView.work, prepare: _roomy, (f) async {
    await f.press(first('unplanned-part:'), look: 1500);
    final chip = f.t.getCenter(first('unplanned-part:'));
    await f.carry(chip, held: false, [
      chip - const Offset(0, 40),
      Offset(desk.width - 260, _line(f, 2)),
    ]);
    await f.wait(500);
  }),
  'plan-move': _on(AppView.work, prepare: _roomy, (f) async {
    final bar = f.t.getCenter(_barOn(f, 5));
    await f.carry(bar, [
      Offset(bar.dx + 80, _line(f, 6)),
      Offset(bar.dx + 180, _line(f, 5)),
    ]);
    await f.wait(500);
  }),
  'plan-length': _on(AppView.work, prepare: _roomy, (f) async {
    await f.press(_barOn(f, 5));
    final end = f.t.getCenter(
      find.byKey(const Key('bar-end')).hitTestable().last,
    );
    await f.carry(end, held: false, [end + const Offset(84, 0)]);
    await f.pressKey('undo', look: 1500);
  }),
  // ---- the hours ----
  'timer': _on(AppView.timeline, (f) async {
    await f.pressKey('timer-cut', look: 900);
    await f.press(first('timer-pick-'), look: 500);
    await f.pressKey('timer-window-toggle', look: 1200);
    await f.pressKey('window-close', look: 2600);
  }),
  'stats': _on(AppView.stats, base: 'stats', (f) async {
    await f.pressKey('stats-bucket-month', look: 900);
    await f.bring(find.byKey(const Key('wt-bars')));
    await f.pressKey('wt-span-month', look: 1000);
    await f.pressKey('wt-look-calendar', look: 1700);
  }),
  // ---- three phones ----
  'phone-today': _on(AppView.dashboard, base: 'dashboard', size: phone, (
    f,
  ) async {
    await f.wait(1200);
    await f.press(first('dash-due-part:'), look: 2200);
    await f.pressKey('card-close', look: 900);
    await f.pressKey('view-tab-timeline', look: 1800);
  }),
  'phone-plan': _on(AppView.work, prepare: _roomy, size: phone, (f) async {
    await f.wait(600);
    final bar = f.t.getCenter(_barOn(f, 5));
    await f.carry(bar, [Offset(bar.dx + 60, _line(f, 5))]);
    final chip = byKeyPrefix('unplanned-part:');
    await f.bring(chip);
    await f.press(chip.hitTestable().first, look: 1500);
  }),
  'phone-timer': _on(AppView.list, size: phone, (f) async {
    await f.pressKey('timer-cut', look: 900);
    await f.press(first('timer-pick-'), look: 500);
    await f.pressKey('timer-window-toggle', look: 1400);
    await f.pressKey('window-close', look: 2600);
  }),
};

void main() {
  setUpAll(loadFonts);
  Set<String>? asked(String name) =>
      Platform.environment[name]?.split(',').toSet();
  final only = asked('FILMS');
  final tongues = asked('LANGS');
  for (final MapEntry(key: name, value: take) in takes.entries) {
    if (only != null && !only.contains(name)) continue;
    for (final MapEntry(key: lang, value: dir) in langs.entries) {
      if (tongues != null && !tongues.contains(dir)) continue;
      testWidgets('$name $dir', timeout: const Timeout(Duration(minutes: 9)), (
        t,
      ) async {
        final finger = take.size == phone;
        final film = Film(t, take.size, finger ? 1 : 1440 / desk.width);
        film.hand.value = (
          at: take.size.bottomCenter(const Offset(60, -90)),
          down: false,
        );
        final picture = await raiseApp(
          t,
          base: take.base,
          view: take.view,
          act: (t, _) => t.pumpAndSettle(),
          size: take.size,
          lang: lang,
          prepare: take.prepare,
          session: named(lang),
          clock: () => now.add(film.played),
          over: (app) => CustomPaint(
            foregroundPainter: _Cursor(film.hand, finger: finger),
            child: app,
          ),
        );
        await film.open(File('${out.path}/$dir/$name.mp4'), picture);
        await film.wait(500);
        await take.play(film);
        await film.wait(300);
        await film.close();
        // Its timer still runs: the app goes before the test does.
        await t.pumpWidget(const SizedBox());
        debugDisableShadows = true;
      });
    }
  }
}
