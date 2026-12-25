import 'package:flutter/material.dart';

import '../models/catalogue.dart';
import '../models/progress.dart';
import 'format.dart';
import 'palette.dart';
import 'theme.dart';
import 'fit_text.dart';

extension StatusColor on AppColors {
  Color of(TaskStatus s) => switch (s) {
    TaskStatus.received => received,
    TaskStatus.inProgress => working,
    TaskStatus.submitted => submitted,
    TaskStatus.retake => retake,
  };

  /// A status as the colour of words (a cut's number): its own colour,
  /// but 받음's grey taken darker in light mode and lighter in dark so it
  /// reads as words.
  Color ink(TaskStatus s) => s == TaskStatus.received
      ? Color.lerp(
          muted,
          panel.computeLuminance() > 0.5 ? Colors.black : Colors.white,
          0.3,
        )!
      : of(s);
}

/// The one mark of what is done: a filled circle with a check, [size]
/// across — a cut's own circle once pressed, and the front of a done
/// card's bar. The work under it keeps its full colour.
class DoneMark extends StatelessWidget {
  const DoneMark({super.key, required this.size, this.ink, this.check});

  final double size;

  /// The circle and its check; the theme's own when not given (a bar is
  /// light in both themes, so it gives its own).
  final Color? ink;
  final Color? check;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: ink ?? scheme.onSurface,
      ),
      child: SizedBox.square(
        dimension: size,
        child: Icon(
          Icons.check,
          size: size * 0.7,
          color: check ?? scheme.surface,
        ),
      ),
    );
  }
}

/// A stadium outline (a thin line, round ends) round [child], on the
/// panel when [filled]: the cut tools', the date spans', the 「+」 and
/// the tray's chips (one look for every pill).
class PillBox extends StatelessWidget {
  const PillBox({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
    this.filled = false,
  });

  final Widget child;
  final EdgeInsets padding;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: filled ? c.panel : null,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Small filled dot, e.g. a status or a work colour.
class Dot extends StatelessWidget {
  const Dot(this.color, {super.key, this.size = 8});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    ),
  );
}

/// Bar split by task status: submitted, done, in progress, retake, received.
class PartProgress extends StatelessWidget {
  const PartProgress(this.group, {super.key, this.width, this.height = 6});

  final PartGroup group;
  final double? width;
  final double height;

  static const _order = [
    TaskStatus.submitted,
    TaskStatus.inProgress,
    TaskStatus.retake,
    TaskStatus.received,
  ];

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final counts = group.counts;
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: ColoredBox(
          color: c.line,
          child: Row(
            spacing: 1,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final s in _order)
                if ((counts[s] ?? 0) > 0)
                  Expanded(
                    flex: counts[s]!,
                    child: ColoredBox(color: c.of(s)),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The deadline label: quiet, red only once the deadline has passed.
class DueText extends StatelessWidget {
  const DueText(
    this.dueAt,
    this.status,
    this.now, {
    super.key,
    this.dayStartMinutes = 0,
  }) : days = null;

  /// From days already counted (e.g. a today entry's `dueInDays`).
  const DueText.days(this.days, this.status, {super.key})
    : dueAt = null,
      now = null,
      dayStartMinutes = 0;

  final DateTime? dueAt;
  final DateTime? now;
  final int? days;
  final TaskStatus status;
  final int dayStartMinutes;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = now == null
        ? dueLabelFromDays(days, status)
        : dueLabel(dueAt, now!, status, dayStartMinutes: dayStartMinutes);
    final late = l.tone == DueTone.late;
    return Text(
      l.text,
      style: TextStyle(
        color: late ? c.retake : c.muted,
        fontWeight: late ? FontWeight.w700 : FontWeight.w400,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// A tappable segment in a segmented filter. Selection shows as fill only.
class SegmentButton extends StatelessWidget {
  const SegmentButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.dot,
    this.count,
    this.icon,
    this.tooltip,
    this.compact = false,
  });

  /// Narrow side padding, for rows of many short segments.
  final bool compact;

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? dot;
  final int? count;

  /// Drawn before the label; with an empty label, the button is the icon.
  final IconData? icon;

  /// Shown on hover or long press (icon-only buttons).
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final button = Material(
      color: selected ? c.selected : c.panel,
      child: InkWell(
        onTap: onTap,
        hoverColor: c.hover,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: compact ? 2 : 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 6,
            children: [
              if (dot != null) Dot(dot!),
              if (icon != null)
                Icon(icon, size: 17, color: selected ? null : c.muted),
              if (label.isNotEmpty)
                Flexible(child: FitText(label, textAlign: TextAlign.center)),
              if (count != null)
                Text('$count', style: TextStyle(color: c.muted)),
            ],
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}

/// Bordered row of [SegmentButton]s.
class SegmentGroup extends StatelessWidget {
  const SegmentGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: SizedBox(
          height: 32,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) VerticalDivider(width: 1, color: c.line),
                children[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The D slot: the deadline label, with the plan dot before it when the
/// plan asks for action.
class SignalLabel extends StatelessWidget {
  const SignalLabel({super.key, required this.due, required this.plan});

  final DueSignal due;
  final PlanSignal plan;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = dueSignalLabel(due);
    final dot = switch (planTone(plan)) {
      PlanTone.red => c.retake,
      PlanTone.amber => c.submitted,
      PlanTone.none => null,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (dot != null) Dot(dot, key: const Key('plan-dot')),
        Text(
          l.text,
          style: TextStyle(
            color: l.late ? c.retake : (l.quiet ? c.faint : c.muted),
            fontWeight: l.late ? FontWeight.w700 : FontWeight.w400,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// A toolbar button or drop-down face; picked state shows as fill.
class ToolbarButton extends StatelessWidget {
  const ToolbarButton({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
    this.enabled = true,
    this.dropdown = false,
    this.icon,
    this.showLabel = false,
  });

  /// The words after the [icon] too (a tool that must be found at a
  /// glance, the card tray's).
  final bool showLabel;

  /// The words; with an [icon], only its tooltip (toolbars speak in
  /// icons — the user's rule).
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  /// False: drawn faint and not tappable (a tool with nothing to act
  /// on). A button whose tap a parent handles keeps [onTap] null and
  /// this true.
  final bool enabled;

  /// Shown instead of the label.
  final IconData? icon;

  /// Shows a drop-down arrow after the label.
  final bool dropdown;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final body = DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? c.selected : c.panel,
        border: Border.all(color: selected ? c.selected : c.line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: SizedBox(
        height: 34,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: icon == null || showLabel ? 10 : 7,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              if (icon case final i?)
                Icon(
                  i,
                  size: 20,
                  color: !enabled ? c.faint : (selected ? null : c.muted),
                ),
              if (icon == null || showLabel)
                Text(label, style: enabled ? null : TextStyle(color: c.faint)),
              if (dropdown && icon == null)
                Icon(Icons.arrow_drop_down, size: 20, color: c.muted),
            ],
          ),
        ),
      ),
    );
    final tapped = onTap == null || !enabled
        ? body
        : InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: body,
          );
    return icon == null || showLabel
        ? tapped
        : Tooltip(message: label, child: tapped);
  }
}

/// Gives a scroll view its own controller, so its always-visible
/// scrollbar never falls back to a shared one.
class OwnScroll extends StatefulWidget {
  const OwnScroll({super.key, required this.builder});

  final Widget Function(ScrollController controller) builder;

  @override
  State<OwnScroll> createState() => _OwnScrollState();
}

class _OwnScrollState extends State<OwnScroll> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_controller);
}

/// A cut's block: the one face of a cut on a card's details and on the
/// register's list — the plain edge (or [edge]), filled when [picked],
/// its [children] in a row (the number, then what goes with it).
class CutBlock extends StatelessWidget {
  const CutBlock({
    super.key,
    required this.children,
    this.picked = false,
    this.edge,
  });

  final List<Widget> children;
  final bool picked;
  final Color? edge;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: picked ? c.selected : c.panel,
        border: Border.all(color: edge ?? c.line),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: children,
        ),
      ),
    );
  }
}

/// A card on the page: the second panel tone, a hairline and round
/// corners — the settings groups and the statistics tiles and charts.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.padding, required this.child});

  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.panelAlt,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// A panel under its name: an icon and the title on the left (any tools
/// on the right), then its contents. The forms, today and the settings
/// are made of these.
class TitledPanel extends StatelessWidget {
  const TitledPanel({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
    this.trailing,
    this.spacing = 10,
    this.color,
  });

  final IconData icon;
  final String title;
  final Widget? trailing;
  final List<Widget> children;
  final double spacing;

  /// The title's, when it warns.
  final Color? color;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: spacing,
      children: [
        Row(
          spacing: 7,
          children: [
            Icon(icon, size: 17, color: color ?? AppColors.of(context).muted),
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            if (trailing case final t?) Expanded(child: t),
          ],
        ),
        ...children,
      ],
    ),
  );
}

/// A dialog's title: its icon, then its words, from the left like every
/// name (the buttons sit on the right).
class DialogTitle extends StatelessWidget {
  const DialogTitle(this.icon, this.text, {super.key, this.color});

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Icon(icon, color: color),
      Flexible(child: Text(text)),
    ],
  );
}

/// One choice by its name, filled dark while [selected].
class ChoicePill extends StatelessWidget {
  const ChoicePill({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.icon,
    this.dot,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final IconData? icon;
  final Color? dot;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final ink = selected ? scheme.surface : scheme.onSurface;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? scheme.onSurface : c.panelAlt,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? scheme.onSurface : c.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 38, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 6,
                children: [
                  if (dot case final d?) Dot(d, size: 9),
                  if (icon case final i?) Icon(i, size: 18, color: ink),
                  Flexible(
                    child: FitText(label, style: TextStyle(color: ink)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A wide button, its icon and word fitted: three share a phone's width.
/// [main]: the dark one.
class WideButton extends StatelessWidget {
  const WideButton({
    super.key,
    required this.icon,
    required this.word,
    required this.onTap,
    this.main = false,
  });

  final IconData icon;
  final String word;
  final VoidCallback? onTap;
  final bool main;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = AppColors.of(context);
    return FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: main ? scheme.onSurface : c.panelAlt,
        foregroundColor: main ? scheme.surface : scheme.onSurface,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: main ? BorderSide.none : BorderSide(color: c.line),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 5,
        children: [
          Icon(icon, size: 18),
          Flexible(child: FitText(word, tooltip: false)),
        ],
      ),
    );
  }
}

/// A stage's colour as a small square, edged: a pale one shows too.
class StageMark extends StatelessWidget {
  const StageMark(this.stage, {super.key});

  final String stage;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: stageColor(stage),
      border: Border.all(color: AppColors.of(context).line),
      borderRadius: BorderRadius.circular(3),
    ),
    child: const SizedBox.square(dimension: 12),
  );
}
