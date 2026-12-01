/// Stage and client colours: bars take their stage's colour (the data's
/// `stageColorOf`), clients their own (`ClientRow.color`). A stage name
/// the user typed, or a client without a colour, picks a stable tone here.
library;

import 'package:flutter/material.dart';

import '../models/stage_names.dart';

/// Cream tones for bars: light enough that dark ink reads on them in
/// both themes.
const stageTones = [
  Color(0xFFF3E2B3), // butter
  Color(0xFFF2CFB6), // peach
  Color(0xFFDDE6BF), // sage
  Color(0xFFC9E2DA), // mint
  Color(0xFFD3DCF1), // periwinkle
  Color(0xFFE6D3EA), // lilac
  Color(0xFFF0D0D0), // rose
  Color(0xFFE5DAC4), // sand
];

/// The colours offered to pick from (유저 2026-11-30): twelve around
/// the wheel — the eight [clientSwatches] as they are, so a colour given
/// by id stays what it was, and four between them. Anything else is
/// picked from the colour wheel.
const colorPresets = [
  Color(0xFFD94B4B), // red
  Color(0xFFE0843B), // orange
  Color(0xFFD9A514), // yellow
  Color(0xFF7FB03A), // lime
  Color(0xFF2E9E6B), // green
  Color(0xFF2B9BB0), // teal
  Color(0xFF4FA3E0), // sky
  Color(0xFF3B6FE0), // blue
  Color(0xFF7A5BD6), // violet
  Color(0xFFB0459B), // magenta
  Color(0xFFE0689D), // pink
  Color(0xFF8C7A3A), // olive brown
];

/// The ink on a cream bar (light and dark mode alike).
const barInk = Color(0xFF2E2A24);

/// Client swatches: stronger, to read as a small square beside a name.
const clientSwatches = [
  Color(0xFF3B6FE0),
  Color(0xFFE0843B),
  Color(0xFF2E9E6B),
  Color(0xFFB0459B),
  Color(0xFFD94B4B),
  Color(0xFF7A5BD6),
  Color(0xFF2B9BB0),
  Color(0xFF8C7A3A),
];

int _stable(String s) =>
    s.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0x7fffffff);

/// A stage's bar colour.
Color stageColor(String stageName) => switch (stageColorOf(stageName)) {
  final argb? => Color(argb),
  null => stageTones[_stable(stageName) % stageTones.length],
};

/// A colour kept in the document ([argb]) as a colour; none for none.
Color? ownColor(int? argb) => argb == null ? null : Color(argb);

/// A client's colour: its own, else a swatch by its id.
Color clientColorOf(int clientId, [int? argb]) => argb != null
    ? Color(argb)
    : clientSwatches[clientId % clientSwatches.length];

/// A work's colour: its own, else its client's ([client]), else a swatch
/// by its id — the same every time.
Color workColorOf(int workId, [int? argb, Color? client]) => argb != null
    ? Color(argb)
    : client ?? clientSwatches[workId % clientSwatches.length];
