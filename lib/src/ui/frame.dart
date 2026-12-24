import 'package:flutter/material.dart';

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
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              widget.head,
              Expanded(child: widget.screen),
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
    builder: (context, box) => Flex(
      direction: lying ? Axis.horizontal : Axis.vertical,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: child),
        if (card case final c?)
          SizedBox(
            width: lying ? (box.maxWidth * 0.42).clamp(240.0, 420.0) : null,
            height: lying ? null : box.maxHeight * 0.5,
            child: c,
          ),
      ],
    ),
  );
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
  });

  final IconData icon;
  final String word;
  final VoidCallback? onTap;
  final Color? color;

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

/// [child] with the pill floating at its bottom right corner, over
/// nothing that opens beside or under it. Whatever scrolls in [child]
/// ends [room] early, so its last line can always be brought clear.
class PillArea extends StatelessWidget {
  const PillArea({super.key, required this.child});

  final Widget child;

  static const height = 52.0;
  static const margin = 12.0;

  /// What a scroll view keeps free at its end; none outside an area.
  static double room(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PillRoom>()?.height ?? 0;

  @override
  Widget build(BuildContext context) {
    final host = context.dependOnInheritedWidgetOfExactType<PillHost>();
    if (host == null) return child;
    return Stack(
      fit: StackFit.expand,
      children: [
        _PillRoom(height: height + margin * 2, child: child),
        Positioned(
          left: margin,
          right: margin,
          bottom: margin,
          height: height,
          child: Align(alignment: Alignment.centerRight, child: host.pill),
        ),
      ],
    );
  }
}

class _PillRoom extends InheritedWidget {
  const _PillRoom({required this.height, required super.child});

  final double height;

  @override
  bool updateShouldNotify(_PillRoom old) => old.height != height;
}
