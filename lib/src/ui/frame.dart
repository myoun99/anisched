import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../controllers/timer_cut.dart';
import '../services/device_settings.dart';
import 'fit_text.dart';
import 'theme.dart';

/// The app's one frame (docs/redesign): the head on one line, the screen,
/// and the tabs — along the bottom of a standing screen, down the left of
/// a lying one; the ratio alone decides. The tabs are outside everything
/// that opens, scrolls or slides up, so no state can move them: a card
/// ([WithCard]), the [strip] under the screen, the keyboard and notices
/// all share the room left beside them.
class AppFrame extends StatefulWidget {
  const AppFrame({
    super.key,
    required this.lying,
    required this.tabs,
    required this.head,
    required this.screen,
    this.strip,
  });

  /// Wider than tall.
  final bool lying;
  final Widget tabs;
  final Widget head;
  final Widget screen;

  /// A bar along the bottom, under the screen and the card (the picked
  /// tasks' tools).
  final Widget? strip;

  /// The tabs' side: a row's height, a rail's width.
  static const tabRow = 56.0;
  static const tabRail = 76.0;

  @override
  State<AppFrame> createState() => _AppFrameState();
}

class _AppFrameState extends State<AppFrame> {
  // The screens keep their state when the device turns.
  final _screen = GlobalKey();
  final _room = GlobalKey();
  final _floor = GlobalKey();

  /// The frame on screen: a notice asks for its room ([noticePlace]).
  static _AppFrameState? _shown;

  @override
  void initState() {
    super.initState();
    _shown = this;
  }

  @override
  void dispose() {
    if (_shown == this) _shown = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final lying = widget.lying;
    final media = MediaQuery.of(context);
    final safe = media.padding;
    final line = BorderSide(color: c.line);
    final tabs = DecoratedBox(
      key: const Key('view-switch'),
      decoration: BoxDecoration(
        color: c.panel,
        border: lying ? Border(right: line) : Border(top: line),
      ),
      child: Padding(
        padding: lying
            ? EdgeInsets.fromLTRB(safe.left, safe.top, 0, safe.bottom)
            : EdgeInsets.fromLTRB(safe.left, 0, safe.right, safe.bottom),
        child: SizedBox(
          width: lying ? AppFrame.tabRail : null,
          height: lying ? null : AppFrame.tabRow,
          child: widget.tabs,
        ),
      ),
    );
    // What the tabs already keep clear; the keyboard covers the row of
    // tabs first, and only the rest of it takes room from the screen.
    final under = lying ? 0.0 : AppFrame.tabRow + safe.bottom;
    final keys = media.viewInsets.bottom - under;
    final body = MediaQuery(
      key: _screen,
      data: media.copyWith(
        padding: EdgeInsets.fromLTRB(
          lying ? 0 : safe.left,
          safe.top,
          safe.right,
          lying ? safe.bottom : 0,
        ),
        viewPadding: EdgeInsets.zero,
        viewInsets: EdgeInsets.only(bottom: keys > 0 ? keys : 0),
      ),
      child: Scaffold(
        key: _room,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              widget.head,
              Expanded(key: _floor, child: widget.screen),
              ?widget.strip,
            ],
          ),
        ),
      ),
    );
    return Material(
      color: c.panel,
      child: Flex(
        direction: lying ? Axis.horizontal : Axis.vertical,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: lying
            ? [tabs, Expanded(child: body)]
            : [Expanded(child: body), tabs],
      ),
    );
  }
}

/// A screen with its opened [card]: under it standing, half its height;
/// beside it [lying], two fifths. The other screens keep their whole room.
class WithCard extends StatelessWidget {
  const WithCard({
    super.key,
    required this.lying,
    required this.card,
    required this.child,
  });

  final bool lying;
  final Widget? card;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = lying ? (box.maxWidth * 0.42).clamp(240.0, 420.0) : 0.0;
      return Flex(
        direction: lying ? Axis.horizontal : Axis.vertical,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: CardSide(
              full: box.maxWidth,
              side: side,
              open: card != null,
              child: child,
            ),
          ),
          if (card case final c?)
            SizedBox(
              width: lying ? side : null,
              height: lying ? null : box.maxHeight * 0.5,
              child: c,
            ),
        ],
      );
    },
  );
}

/// How the room of a screen is shared with a card beside it: a chart keeps
/// the width of its days when one opens and shows fewer of them.
class CardSide extends InheritedWidget {
  const CardSide({
    super.key,
    required this.full,
    required this.side,
    required this.open,
    required super.child,
  });

  /// The screen's width with no card.
  final double full;

  /// What a card takes of it: none when it opens under the screen.
  final double side;
  final bool open;

  /// How much of the days, [before] in from the left, a card leaves in
  /// sight.
  double leaves(double before) =>
      ((full - side - before) / (full - before)).clamp(0.05, 1.0);

  static CardSide? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CardSide>();

  @override
  bool updateShouldNotify(CardSide old) =>
      old.full != full || old.side != side || old.open != open;
}

/// One tab: its icon over its word.
typedef AppTab = ({Key key, IconData icon, String label, bool main});

/// The tabs in a row, or down a rail when [lying]: each the same share,
/// the current one dark, [AppTab.main] a filled button.
class AppTabs extends StatelessWidget {
  const AppTabs({
    super.key,
    required this.tabs,
    required this.current,
    required this.onTap,
    required this.lying,
  });

  final List<AppTab> tabs;

  /// The tab in sight; null: a screen of the menu's.
  final int? current;
  final ValueChanged<int> onTap;
  final bool lying;

  @override
  Widget build(BuildContext context) => Flex(
    direction: lying ? Axis.vertical : Axis.horizontal,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, t) in tabs.indexed)
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: lying ? 84 : double.infinity,
            ),
            child: _tab(context, t, i == current, () => onTap(i)),
          ),
        ),
    ],
  );

  Widget _tab(BuildContext context, AppTab t, bool on, VoidCallback onTap) {
    final c = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final ink = on ? scheme.onSurface : c.muted;
    return Semantics(
      selected: on,
      button: true,
      label: t.main ? t.label : null,
      child: InkWell(
        key: t.key,
        onTap: onTap,
        child: Center(
          child: t.main
              ? Tooltip(
                  message: t.label,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.onSurface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SizedBox(
                      width: 48,
                      height: 38,
                      child: Icon(t.icon, size: 24, color: scheme.surface),
                    ),
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 3,
                    children: [
                      Icon(t.icon, size: 23, color: ink),
                      FitText(
                        t.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          color: ink,
                          fontWeight: on ? FontWeight.w700 : null,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// The head: always one line. The [title] gives way, the [tools] never.
class AppHead extends StatelessWidget {
  const AppHead({
    super.key,
    required this.lead,
    required this.title,
    required this.tools,
  });

  final Widget lead;
  final Widget title;
  final List<Widget> tools;

  static const height = 50.0;

  @override
  Widget build(BuildContext context) => ColoredBox(
    key: const Key('app-head'),
    color: AppColors.of(context).panel,
    child: SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: [
            lead,
            const SizedBox(width: 4),
            Expanded(
              child: Align(alignment: Alignment.centerLeft, child: title),
            ),
            ...tools,
          ],
        ),
      ),
    ),
  );
}

/// The head's words: one line, fitted.
class HeadTitle extends StatelessWidget {
  const HeadTitle(this.word, {super.key, this.over});

  final String word;

  /// Small, above it (a month's year).
  final String? over;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('head-title'),
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (over case final o?)
        Text(
          o,
          maxLines: 1,
          style: TextStyle(
            fontSize: 11,
            height: 1.1,
            color: AppColors.of(context).muted,
          ),
        ),
      FitText(
        word,
        style: const TextStyle(
          fontSize: 18,
          height: 1.2,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

/// A button of the head: an icon, its word the tooltip.
class HeadButton extends StatelessWidget {
  const HeadButton({
    super.key,
    required this.icon,
    required this.word,
    required this.onTap,
    this.color,
    this.dot = false,
    this.inside,
  });

  final IconData icon;
  final String word;
  final VoidCallback? onTap;
  final Color? color;

  /// A number drawn in the icon (a calendar's date).
  final String? inside;

  /// A dot at its corner: something waits.
  final bool dot;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: word,
    onPressed: onTap,
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints.tightFor(width: 40, height: 40),
    padding: EdgeInsets.zero,
    color: color,
    icon: Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon, size: 22),
        if (inside case final n?)
          Positioned.fill(
            top: 6,
            child: Center(
              child: Text(
                n,
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  fontSize: 10,
                  height: 1,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        if (dot)
          Positioned(
            right: -3,
            top: -3,
            child: DecoratedBox(
              key: const Key('head-dot'),
              decoration: BoxDecoration(
                color: color ?? Theme.of(context).colorScheme.primary,
                shape: BoxShape.circle,
              ),
              child: const SizedBox.square(dimension: 8),
            ),
          ),
      ],
    ),
  );
}

/// The time bar's pill, handed to whichever part of a screen floats it
/// ([PillArea]); null while the screen is out of sight.
class PillHost extends InheritedWidget {
  const PillHost({super.key, required this.pill, required super.child});

  final Widget? pill;

  @override
  bool updateShouldNotify(PillHost old) => old.pill != pill;
}

/// Where a notice [wide] lies over the screen: at the foot of the part
/// the pill floats in, or of the whole screen when a card is open — the
/// part's own foot is then halfway up it (유저 2026-12-25: 「화면 정
/// 중앙이라 방해되는데 아래에」) — beside the pill where there is room, else over
/// it, else under it — never on the pill.
EdgeInsets noticePlace(double wide) {
  Rect? rect(GlobalKey? k) => switch (k?.currentContext?.findRenderObject()) {
    final RenderBox b when b.hasSize => b.localToGlobal(Offset.zero) & b.size,
    _ => null,
  };
  const gap = 8.0;
  const side = PillArea.margin;
  // Two lines of a notice and its button.
  const tall = 84.0;
  final room = rect(_AppFrameState._shown?._room);
  if (room == null) return const EdgeInsets.fromLTRB(side, 0, side, gap);
  final area = _PillAreaState._all
      .where((a) => a._pill.currentContext != null)
      .firstOrNull;
  final card = area?._area.currentContext
      ?.getInheritedWidgetOfExactType<CardSide>();
  final (floor, pill) = (
    rect(card?.open ?? true ? _AppFrameState._shown?._floor : area?._area) ??
        room,
    rect(area?._pill),
  );
  EdgeInsets at(double left, double width, double bottom) =>
      EdgeInsets.fromLTRB(
        left - room.left,
        0,
        room.right - left - width,
        room.bottom - bottom,
      );
  final widest = floor.width - 2 * side;
  final w = wide < widest ? wide : widest;
  final middle = floor.left + (floor.width - w) / 2;
  final low = floor.bottom - side;
  // Clear of it, under it on the floor.
  if (pill == null || low - pill.bottom >= tall + gap) {
    return at(middle, w, low);
  }
  if (pill.left - gap - (floor.left + side) >= w) {
    return at(floor.left + side, w, low);
  }
  if (floor.right - side - (pill.right + gap) >= w) {
    return at(pill.right + gap, w, low);
  }
  return pill.top - gap - tall >= room.top
      ? at(middle, w, pill.top - gap)
      : at(middle, w, low);
}

/// [child] with the pill floating over it at [pillPlace], over nothing
/// that opens beside or under it. The pill goes where it is dragged — at
/// once, no long press — and keeps to the nearer side when let go (유저
/// 2026-12-24); it stays inside [child], however small that gets, and is
/// back in its place when there is room. Whatever scrolls in [child] ends
/// [room] early, so its last line can always be brought clear.
class PillArea extends StatefulWidget {
  const PillArea({super.key, required this.child});

  final Widget child;

  static const height = 52.0;
  static const margin = 12.0;

  /// What a scroll view keeps free at its end; none outside an area.
  static double room(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PillRoom>()?.height ?? 0;

  @override
  State<PillArea> createState() => _PillAreaState();
}

class _PillAreaState extends State<PillArea> {
  final _area = GlobalKey();
  final _pill = GlobalKey();

  /// Every screen's area; the one in sight has the pill.
  static final _all = <_PillAreaState>{};

  @override
  void initState() {
    super.initState();
    _all.add(this);
    FocusManager.instance.addListener(_focusMoved);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focusMoved);
    _all.remove(this);
    super.dispose();
  }

  /// A field in the area is being typed in: the pill steps aside, off the
  /// field, what follows it, and the keyboard's little room.
  bool _typing = false;

  void _focusMoved() {
    final at = FocusManager.instance.primaryFocus?.context;
    final typing =
        at != null &&
        at.mounted &&
        at.findAncestorWidgetOfExactType<EditableText>() != null &&
        at.findAncestorStateOfType<_PillAreaState>() == this;
    if (typing != _typing && mounted) setState(() => _typing = typing);
  }

  /// The pill's corner while it is dragged, in the area.
  Offset? _at;

  Size get _areaSize => _area.currentContext!.size!;
  Size get _pillSize => _pill.currentContext!.size!;

  static double _span(double room, double of) {
    final free = room - of - PillArea.margin * 2;
    return free < 0 ? 0 : free;
  }

  void _start(DragStartDetails _) {
    final box = _pill.currentContext!.findRenderObject()! as RenderBox;
    setState(
      () => _at = box.localToGlobal(
        Offset.zero,
        ancestor: _area.currentContext!.findRenderObject(),
      ),
    );
  }

  void _move(DragUpdateDetails d) {
    final (area, pill) = (_areaSize, _pillSize);
    const m = PillArea.margin;
    final to = _at! + d.delta;
    setState(
      () => _at = Offset(
        to.dx.clamp(m, m + _span(area.width, pill.width)),
        to.dy.clamp(m, m + _span(area.height, pill.height)),
      ),
    );
  }

  void _drop() {
    final at = _at;
    if (at == null) return;
    final (area, pill) = (_areaSize, _pillSize);
    final free = _span(area.height, pill.height);
    setState(() => _at = null);
    pillPlace.value = (
      left: at.dx + pill.width / 2 < area.width / 2,
      down: free == 0
          ? pillPlace.value.down
          : ((at.dy - PillArea.margin) / free).clamp(0, 1),
    );
  }

  @override
  Widget build(BuildContext context) {
    final host = context.dependOnInheritedWidgetOfExactType<PillHost>();
    if (host == null) return widget.child;
    // Taken away in the middle of its drag, the pill is not told the end.
    if (host.pill == null || _typing) _at = null;
    return Stack(
      key: _area,
      fit: StackFit.expand,
      children: [
        _PillRoom(
          height: PillArea.height + PillArea.margin * 2,
          child: widget.child,
        ),
        if (host.pill case final pill? when !_typing)
          ValueListenableBuilder<PillPlace>(
            valueListenable: pillPlace,
            builder: (context, place, child) => CustomSingleChildLayout(
              delegate: _PillLayout(place, _at),
              child: child,
            ),
            child: RawGestureDetector(
              key: _pill,
              gestures: {
                _PillDrag: GestureRecognizerFactoryWithHandlers<_PillDrag>(
                  _PillDrag.new,
                  (r) => r
                    ..dragStartBehavior = DragStartBehavior.down
                    ..onStart = _start
                    ..onUpdate = _move
                    ..onEnd = ((_) => _drop())
                    ..onCancel = _drop,
                ),
              },
              child: pill,
            ),
          ),
      ],
    );
  }
}

/// The pill in its area: where it is dragged, or at its [place]'s side
/// and share of the free height.
class _PillLayout extends SingleChildLayoutDelegate {
  const _PillLayout(this.place, this.at);

  final PillPlace place;
  final Offset? at;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints box) {
    final wide = box.maxWidth - PillArea.margin * 2;
    return BoxConstraints(
      maxWidth: wide < 0 ? 0 : wide,
      minHeight: PillArea.height,
      maxHeight: PillArea.height,
    );
  }

  @override
  Offset getPositionForChild(Size area, Size pill) {
    const m = PillArea.margin;
    final right = m + _PillAreaState._span(area.width, pill.width);
    final free = _PillAreaState._span(area.height, pill.height);
    if (at case final p?) {
      return Offset(p.dx.clamp(m, right), p.dy.clamp(m, m + free));
    }
    return Offset(place.left ? m : right, m + free * place.down);
  }

  @override
  bool shouldRelayout(_PillLayout old) => old.place != place || old.at != at;
}

/// A drag that takes over after a few pixels any way, touch or mouse: the
/// button under the finger is then not pressed when it lets go; a press
/// that only trembles stays a press.
class _PillDrag extends PanGestureRecognizer {
  Offset _moved = Offset.zero;

  static const slop = 8.0;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _moved = Offset.zero;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) _moved += event.delta;
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => _moved.distance > slop;
}

class _PillRoom extends InheritedWidget {
  const _PillRoom({required this.height, required super.child});

  final double height;

  @override
  bool updateShouldNotify(_PillRoom old) => old.height != height;
}
