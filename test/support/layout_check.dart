import 'package:anisched/src/ui/frame.dart';
import 'package:anisched/src/ui/view_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Finder _key(String k) => find.byKey(Key(k));

Rect? _rect(WidgetTester t, String key) {
  final f = _key(key);
  return f.evaluate().length == 1 ? t.getRect(f) : null;
}

/// Words under [within] cut short: 「key: words」.
List<String> _cutWords(WidgetTester t, Finder within) => [
  for (final e
      in find
          .descendant(of: within, matching: find.byType(RichText))
          .evaluate())
    if ((e.renderObject! as RenderParagraph).didExceedMaxLines)
      (e.widget as RichText).text.toPlainText(),
];

/// What is wrong with the screen as it is laid out now (docs/redesign
/// 「확인」), as short lines; empty when nothing is. [safe] is the screen's
/// own edges (a notch, a home bar).
///
/// - the tabs hold their whole edge, each tab pressable;
/// - the head is one line of its own height, its buttons apart;
/// - the timer's pill, an opened card and the strip under them are on the
///   screen, over neither the tabs, the head nor each other;
/// - no button's word is cut in the tabs, the head, the strip or an open
///   window.
List<String> layoutTroubles(
  WidgetTester t, {
  EdgeInsets safe = EdgeInsets.zero,
  bool window = false,
}) {
  final size = t.view.physicalSize / t.view.devicePixelRatio;
  final screen = Offset.zero & size;
  final lying = size.width > size.height;
  final out = <String>[];
  bool near(double a, double b) => (a - b).abs() < 0.6;
  bool inside(Rect r, Rect of) =>
      of.inflate(0.6).expandToInclude(r) == of.inflate(0.6);
  bool over(Rect a, Rect b) => a.deflate(0.6).overlaps(b);

  final tabs = _rect(t, 'view-switch');
  if (tabs == null) return ['no tabs'];
  final want = lying
      ? Rect.fromLTWH(0, 0, AppFrame.tabRail + safe.left + 1, size.height)
      : Rect.fromLTWH(
          0,
          size.height - AppFrame.tabRow - safe.bottom,
          size.width,
          AppFrame.tabRow + safe.bottom,
        );
  if (!inside(tabs, want) ||
      !near(tabs.width, lying ? AppFrame.tabRail + safe.left : size.width) ||
      !near(tabs.height, want.height)) {
    out.add('tabs moved: $tabs');
  }
  for (final e
      in find
          .descendant(
            of: _key('view-switch'),
            matching: find.byWidgetPredicate(
              (w) => '${w.key}'.contains('view-tab-'),
            ),
          )
          .evaluate()) {
    final r = t.getRect(find.byElementPredicate((x) => x == e));
    if (!inside(r, tabs) || r.width < 40 || r.height < 40) {
      out.add('tab ${e.widget.key} squeezed: $r');
    }
  }
  for (final w in _cutWords(t, _key('view-switch'))) {
    out.add('tab word cut: $w');
  }

  final head = _rect(t, 'app-head');
  if (head == null) {
    out.add('no head');
  } else {
    if (!near(head.height, AppHead.height) || !near(head.top, safe.top)) {
      out.add('head not one line at the top: $head');
    }
    if (over(head, tabs)) out.add('head over the tabs');
    for (final w in _cutWords(t, _key('app-head'))) {
      out.add('head word cut: $w');
    }
    final buttons = <Rect>[
      for (final e
          in find
              .descendant(
                of: _key('app-head'),
                matching: find.byType(IconButton),
              )
              .evaluate())
        t.getRect(find.byElementPredicate((x) => x == e)),
      ?_rect(t, 'head-title'),
    ];
    for (final (i, a) in buttons.indexed) {
      if (!inside(a, head)) out.add('out of the head: $a');
      for (final b in buttons.skip(i + 1)) {
        if (over(a, b)) out.add('head pieces overlap: $a $b');
      }
    }
  }

  final places = {
    'tabs': tabs,
    'head': ?head,
    'card': ?_rect(t, 'card-panel'),
    'strip': ?_rect(t, 'pick-bar'),
    'unplanned': ?_rect(t, 'unplanned'),
    'foot': ?_rect(t, 'register-actions'),
    'pill': ?_rect(t, 'timer-pill'),
  };
  for (final name in ['card', 'strip', 'unplanned', 'foot', 'pill']) {
    final r = places[name];
    if (r == null) continue;
    if (!inside(r, screen)) out.add('$name off the screen: $r');
    for (final MapEntry(key: other, value: b) in places.entries) {
      if (other != name && over(r, b)) out.add('$name over the $other');
    }
  }
  // The strip and the register's foot stand on the floor.
  final floor = lying ? size.height - safe.bottom : tabs.top;
  for (final name in ['strip', 'foot']) {
    if (places[name] case final r? when !near(r.bottom, floor)) {
      if (!(name == 'foot' && places['strip'] != null)) {
        out.add('$name off the floor: $r');
      }
    }
  }
  // The units not planned yet: on the floor too, or on what stands there
  // (the picked tasks' strip, a card under a standing screen).
  if (places['unplanned'] case final r?) {
    final under = [
      floor,
      ?places['strip']?.top,
      if (!lying) ?places['card']?.top,
    ].reduce((a, b) => a < b ? a : b);
    if (!near(r.bottom, under)) out.add('unplanned off the floor: $r');
  }
  if (!window) {
    if (places['pill'] == null) out.add('no timer');
    if (_key('timer-toggle').hitTestable().evaluate().isEmpty) {
      out.add('timer covered');
    }
    for (final w in [
      ..._cutWords(t, _key('pick-bar')),
      ..._cutWords(t, _key('unplanned')),
    ]) {
      out.add('strip word cut: $w');
    }
  } else {
    final w = _rect(t, 'app-window');
    if (w == null) {
      out.add('no window');
    } else {
      if (!inside(w, screen)) out.add('window off the screen: $w');
      if (w.top < safe.top - 0.6) out.add('window under the notch: $w');
      if (_key('window-close').hitTestable().evaluate().isEmpty) {
        out.add('window without its close');
      }
      for (final b
          in find
              .descendant(
                of: _key('app-window'),
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is ButtonStyleButton ||
                      w is ChoicePill ||
                      '${w.key}'.contains("'file-"),
                ),
              )
              .evaluate()) {
        for (final cut in _cutWords(
          t,
          find.byElementPredicate((x) => x == b),
        )) {
          out.add('button word cut: $cut');
        }
      }
    }
  }
  return out;
}
