/// A colour worn as a band (유저 2026-11-30, Anicel's colour labels): a
/// client and a work show their colour down the left edge of their chip
/// or of the cell that names them — one widget, [ColorBand], and the chip
/// built on it, [ColorChip].
library;

import 'package:flutter/material.dart';

import '../models/progress.dart';
import 'fit_text.dart';
import 'palette.dart';
import 'theme.dart';

/// A client's name and colour, as the views pass it around.
typedef ClientTag = ({String name, Color color});

/// [c] as a tag: its own colour, or one by its id.
ClientTag clientTag(ClientRow c) =>
    (name: c.name, color: clientColorOf(c.id, c.color));

/// [child] with a band of [color] down its left edge, the whole height,
/// cut to the corners' [radius]. No colour, no band — and no shift: the
/// child keeps the band's room either way, so names line up.
class ColorBand extends StatelessWidget {
  const ColorBand({
    super.key,
    required this.color,
    required this.child,
    this.radius = 2,
    this.gap = 6,
  });

  /// The band's width.
  static const width = 4.0;

  final Color? color;
  final double radius;

  /// Between the band and the child.
  final double gap;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: DecoratedBox(
      key: color == null ? null : const Key('color-band'),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: color ?? Colors.transparent, width: width),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(left: width + gap),
        child: child,
      ),
    ),
  );
}

/// A name on a card-like chip, its colour a band down the chip's left
/// edge: a client wherever one appears, a work that has a colour.
class ColorChip extends StatelessWidget {
  const ColorChip(this.name, this.color, {super.key, this.fitName = true});

  /// A client's chip.
  ColorChip.of(ClientTag client, {Key? key, bool fitName = true})
    : this(client.name, client.color, key: key, fitName: fitName);

  final String name;
  final Color? color;

  /// Condense a long name ([FitText]); off inside menus, which measure
  /// their items' natural widths.
  final bool fitName;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.panelAlt,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        // Inside the chip's own line, so the band meets it.
        padding: const EdgeInsets.all(1),
        child: ColorBand(
          color: color,
          radius: 5,
          gap: 5,
          child: Padding(
            padding: const EdgeInsets.only(right: 6, top: 2, bottom: 2),
            child: fitName
                ? FitText(name, style: const TextStyle(fontSize: 11))
                : Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  ),
          ),
        ),
      ),
    );
  }
}
