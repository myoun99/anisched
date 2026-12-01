// Picking a colour (유저 2026-11-30): twelve presets, then any colour from
// a wheel — a hue ring round a triangle of that hue, white and black, as
// paint tools have it. The one way a client's or a work's colour is set.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'instant.dart';

import 'package:flutter/services.dart';

import 'palette.dart';
import 'text/strings.dart';
import 'theme.dart';

/// 「#3B6FE0」.
String colorHex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// The colour 「#3B6FE0」 (or 「3b6fe0」) names; null when it names none.
Color? parseColorHex(String text) {
  final t = text.trim().replaceFirst('#', '');
  if (t.length != 6) return null;
  final v = int.tryParse(t, radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

enum _Other { custom, none }

/// A square of [color] — nothing on it (유저 2026-11-30), an empty
/// outlined one for no colour — that opens the colours to pick from: the
/// [colorPresets], a 「+」 for any other colour ([showColorWheel]), and —
/// with [onCleared] — a cell for none at all.
class ColorPickButton extends StatelessWidget {
  const ColorPickButton({
    super.key,
    required this.color,
    required this.onPicked,
    this.onCleared,
    this.tooltip,
    this.menuKey = const Key('color-pick'),
  });

  /// The menu's key (each pick-list line keys its own).
  final Key menuKey;

  /// Null: none set (a work may have none).
  final Color? color;
  final ValueChanged<Color> onPicked;

  /// Takes the colour away (a work may have none); null: no such cell.
  final VoidCallback? onCleared;
  final String? tooltip;

  static Widget _square(
    Color col,
    Color ring, {
    bool on = false,
    Widget? child,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      color: col,
      borderRadius: BorderRadius.circular(5),
      border: on ? Border.all(color: ring, width: 2) : null,
    ),
    child: SizedBox.square(dimension: 26, child: child),
  );

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final color = this.color;
    final custom = color != null && !colorPresets.contains(color);
    return AppMenu<Object>(
      key: menuKey,
      tooltip: tooltip ?? '',
      onSelected: (picked) async {
        switch (picked) {
          case final Color col:
            onPicked(col);
          case _Other.none:
            onCleared?.call();
          case _Other.custom:
            final col = await showColorWheel(
              context,
              color ?? colorPresets.first,
            );
            if (col != null) onPicked(col);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<Object>(
          enabled: false,
          child: SizedBox(
            width: 4 * 34 - 8,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, s) in colorPresets.indexed)
                  InkWell(
                    key: Key('color-preset-$i'),
                    onTap: () => Navigator.of(context).pop(s),
                    child: _square(s, c.muted, on: s == color),
                  ),
                // Any other colour: the one in use (ringed), or a 「+」.
                Tooltip(
                  message: S.colorCustom.t,
                  child: InkWell(
                    key: const Key('color-custom'),
                    onTap: () => Navigator.of(context).pop(_Other.custom),
                    child: _square(
                      custom ? color : c.panelAlt,
                      c.muted,
                      on: custom,
                      child: custom
                          ? null
                          : Icon(Icons.add, size: 16, color: c.muted),
                    ),
                  ),
                ),
                if (onCleared != null)
                  Tooltip(
                    message: S.colorNone.t,
                    child: InkWell(
                      key: const Key('color-none'),
                      onTap: () => Navigator.of(context).pop(_Other.none),
                      child: _square(
                        c.panelAlt,
                        c.muted,
                        child: Icon(
                          Icons.format_color_reset_outlined,
                          size: 16,
                          color: c.muted,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: color == null
            ? DecoratedBox(
                key: const Key('color-empty'),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: c.line, width: 1.5),
                ),
                child: const SizedBox.square(dimension: 26),
              )
            : _square(color, c.muted),
      ),
    );
  }
}

/// Any colour, picked on the wheel from [initial]; null when backed out.
Future<Color?> showColorWheel(BuildContext context, Color initial) =>
    showInstantDialog<Color>(
      context: context,
      builder: (context) => _WheelDialog(initial),
    );

class _WheelDialog extends StatefulWidget {
  const _WheelDialog(this.initial);

  final Color initial;

  @override
  State<_WheelDialog> createState() => _WheelDialogState();
}

class _WheelDialogState extends State<_WheelDialog> {
  late HSVColor _now = HSVColor.fromColor(widget.initial);
  late final _hex = TextEditingController(text: colorHex(widget.initial));

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _set(HSVColor c) => setState(() {
    _now = c;
    _hex.text = colorHex(c.toColor());
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    Widget half(Color col, BorderRadius r) => Expanded(
      child: DecoratedBox(
        decoration: BoxDecoration(color: col, borderRadius: r),
        child: const SizedBox(height: 28),
      ),
    );
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: ColorWheel(
                  key: const Key('color-wheel'),
                  color: _now,
                  onChanged: _set,
                ),
              ),
              // Before and after, side by side; its HEX, typed if wanted.
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        half(
                          widget.initial,
                          const BorderRadius.horizontal(
                            left: Radius.circular(6),
                          ),
                        ),
                        half(
                          _now.toColor(),
                          const BorderRadius.horizontal(
                            right: Radius.circular(6),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 112,
                    child: TextField(
                      key: const Key('color-hex'),
                      controller: _hex,
                      style: const TextStyle(fontSize: 13),
                      decoration: const InputDecoration(
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp('[#0-9a-fA-F]'),
                        ),
                        LengthLimitingTextInputFormatter(7),
                      ],
                      onChanged: (t) {
                        if (parseColorHex(t) case final col?) {
                          setState(() => _now = HSVColor.fromColor(col));
                        }
                      },
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 4,
                children: [
                  IconButton(
                    key: const Key('color-cancel'),
                    tooltip: S.cancel.t,
                    icon: Icon(Icons.close, color: c.muted),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  IconButton.filled(
                    key: const Key('color-ok'),
                    tooltip: S.ok.t,
                    icon: const Icon(Icons.check),
                    onPressed: () => Navigator.of(context).pop(_now.toColor()),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The wheel's shapes for a size and a hue: the ring, and the triangle
/// inside it whose corners are the hue, white and black.
class WheelShape {
  WheelShape(Size size, double hue)
    : center = size.center(Offset.zero),
      outer = size.shortestSide / 2 {
    final a = hue * math.pi / 180;
    Offset at(double angle) =>
        center + Offset(math.cos(angle), math.sin(angle)) * inner;
    hueCorner = at(a);
    white = at(a + 2 * math.pi / 3);
    black = at(a + 4 * math.pi / 3);
  }

  final Offset center;
  final double outer;
  late final Offset hueCorner;
  late final Offset white;
  late final Offset black;

  /// The ring's width, and the triangle's reach inside it.
  double get ring => outer * 0.17;
  double get inner => outer - ring - 5;

  /// Where saturation [s] and value [v] lie in the triangle.
  Offset pointOf(double s, double v) =>
      hueCorner * (s * v) + white * (v * (1 - s)) + black * (1 - v);

  /// The saturation and value at [p], brought inside the triangle.
  (double, double) at(Offset p) {
    double cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;
    final area = cross(white - hueCorner, black - hueCorner);
    var h = cross(white - p, black - p) / area;
    var w = cross(black - p, hueCorner - p) / area;
    var b = cross(hueCorner - p, white - p) / area;
    h = h.clamp(0.0, 1.0);
    w = w.clamp(0.0, 1.0);
    b = b.clamp(0.0, 1.0);
    final sum = h + w + b;
    if (sum == 0) return (0, 0);
    h /= sum;
    w /= sum;
    final v = h + w;
    return (v == 0 ? 0 : h / v, v);
  }
}

/// The colour wheel: drag round the ring for the hue, in the triangle for
/// how light and how strong. Mouse, pen and touch alike.
class ColorWheel extends StatefulWidget {
  const ColorWheel({super.key, required this.color, required this.onChanged});

  final HSVColor color;
  final ValueChanged<HSVColor> onChanged;

  @override
  State<ColorWheel> createState() => _ColorWheelState();
}

class _ColorWheelState extends State<ColorWheel> {
  /// What the finger took hold of: the ring, or the triangle.
  bool? _onRing;

  void _move(Offset p, Size size) {
    final shape = WheelShape(size, widget.color.hue);
    final d = p - shape.center;
    _onRing ??= d.distance > shape.inner + 2;
    if (_onRing!) {
      final hue = (math.atan2(d.dy, d.dx) * 180 / math.pi + 360) % 360;
      widget.onChanged(widget.color.withHue(hue));
    } else {
      final (s, v) = shape.at(p);
      widget.onChanged(widget.color.withSaturation(s).withValue(v));
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanDown: (d) {
          _onRing = null;
          _move(d.localPosition, size);
        },
        onPanUpdate: (d) => _move(d.localPosition, size),
        onPanEnd: (_) => _onRing = null,
        onPanCancel: () => _onRing = null,
        child: CustomPaint(size: size, painter: _WheelPainter(widget.color)),
      );
    },
  );
}

class _WheelPainter extends CustomPainter {
  _WheelPainter(this.color);

  final HSVColor color;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = WheelShape(size, color.hue);
    final mid = shape.outer - shape.ring / 2;
    canvas.drawCircle(
      shape.center,
      mid,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = shape.ring
        ..shader = SweepGradient(
          colors: [
            for (var h = 0; h <= 360; h += 30)
              HSVColor.fromAHSV(1, h % 360, 1, 1).toColor(),
          ],
        ).createShader(Rect.fromCircle(center: shape.center, radius: mid)),
    );
    // The three corners' colours meet across the triangle.
    canvas.drawVertices(
      ui.Vertices(
        VertexMode.triangles,
        [shape.hueCorner, shape.white, shape.black],
        colors: [
          HSVColor.fromAHSV(1, color.hue, 1, 1).toColor(),
          Colors.white,
          Colors.black,
        ],
      ),
      BlendMode.dst,
      Paint(),
    );
    void knob(Offset at, double r) {
      canvas
        ..drawCircle(
          at,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = Colors.black.withValues(alpha: 0.55),
        )
        ..drawCircle(
          at,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = Colors.white,
        );
    }

    final a = color.hue * math.pi / 180;
    knob(
      shape.center + Offset(math.cos(a), math.sin(a)) * mid,
      shape.ring / 2 - 2,
    );
    knob(shape.pointOf(color.saturation, color.value), 7);
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.color != color;
}
