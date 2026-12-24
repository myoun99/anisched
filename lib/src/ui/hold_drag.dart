/// 「길게 눌러 끌기」 (docs/redesign 「조작 법」), once for everything that is
/// carried: a finger or a pen holds, then drags; a mouse just drags. A
/// swipe that does not wait is never one — it scrolls what is under it.
library;

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// How long a finger holds before what it holds comes along.
const dragHold = Duration(milliseconds: 320);

/// Carries something by its place on the screen: [onStart] where the
/// pointer went down, [onMove] as it goes, [onDrop] where it lets go;
/// [onCancel] in place of the last when the gesture is taken away.
class HoldDrag extends OneSequenceGestureRecognizer {
  HoldDrag({super.debugOwner});

  ValueChanged<Offset>? onStart;
  ValueChanged<Offset>? onMove;
  VoidCallback? onDrop;
  VoidCallback? onCancel;

  /// The pointer is let go of, whatever came of it.
  VoidCallback? onLeft;

  /// A mouse need not hold; false: it does too (empty days, which a mouse
  /// drags to scroll).
  bool mouseAtOnce = true;

  /// A finger that wanders this far before the hold is up is swiping.
  static const wander = 10.0;

  /// The one pointer that waits or carries, of all the things that can
  /// be: a second finger anywhere is a pinch.
  static HoldDrag? _busy;

  int? _pointer;
  Offset _from = Offset.zero;
  Timer? _timer;
  bool _atOnce = false;
  bool _on = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer != null) return;
    final other = _busy;
    if (other != null && other._pointer != event.pointer) {
      if (!other._on) other._giveUp();
      return;
    }
    _busy = this;
    super.addAllowedPointer(event);
    _pointer = event.pointer;
    _from = event.position;
    _on = false;
    _atOnce = mouseAtOnce && event.kind == PointerDeviceKind.mouse;
    if (_atOnce) return;
    _timer = Timer(dragHold, _start);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_another);
  }

  /// A second finger down while the first still waits: a pinch.
  void _another(PointerEvent e) {
    if (e is PointerDownEvent && e.pointer != _pointer && !_on) _giveUp();
  }

  void _start() {
    _wait();
    _on = true;
    resolve(GestureDisposition.accepted);
    if (!_atOnce) unawaited(HapticFeedback.mediumImpact());
    onStart?.call(_from);
  }

  void _giveUp() {
    final p = _pointer;
    if (p == null) return;
    resolve(GestureDisposition.rejected);
    stopTrackingPointer(p);
  }

  /// Ends the waiting.
  void _wait() {
    if (_timer == null) return;
    _timer!.cancel();
    _timer = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_another);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      if (!_on) {
        final moved = (event.position - _from).distance;
        if (_atOnce) {
          if (moved < kPrecisePointerHitSlop) return;
          _start();
        } else {
          if (moved > wander) _giveUp();
          return;
        }
      }
      onMove?.call(event.position);
    } else if (event is PointerUpEvent) {
      if (_on) {
        _on = false;
        onDrop?.call();
        stopTrackingPointer(event.pointer);
      } else {
        _giveUp();
      }
    } else if (event is PointerCancelEvent) {
      _giveUp();
    }
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer == _pointer) stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _wait();
    _pointer = null;
    if (_busy == this) _busy = null;
    if (_on) {
      _on = false;
      onCancel?.call();
    }
    onLeft?.call();
  }

  @override
  void dispose() {
    _wait();
    if (_busy == this) _busy = null;
    super.dispose();
  }

  @override
  String get debugDescription => 'hold and drag';
}

/// [child] carried by a [HoldDrag].
class HoldDragArea extends StatelessWidget {
  const HoldDragArea({
    super.key,
    required this.child,
    required this.onStart,
    required this.onMove,
    required this.onDrop,
    required this.onCancel,
    this.mouseAtOnce = true,
    this.behavior,
  });

  final Widget? child;
  final ValueChanged<Offset> onStart;
  final ValueChanged<Offset> onMove;
  final VoidCallback onDrop;
  final VoidCallback onCancel;
  final bool mouseAtOnce;
  final HitTestBehavior? behavior;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: behavior,
    gestures: {
      HoldDrag: GestureRecognizerFactoryWithHandlers<HoldDrag>(
        HoldDrag.new,
        (r) => r
          ..mouseAtOnce = mouseAtOnce
          ..onStart = onStart
          ..onMove = onMove
          ..onDrop = onDrop
          ..onCancel = onCancel,
      ),
    },
    child: child,
  );
}

/// Row [index] of a reorderable list, carried by [child] to another place
/// the same way. The list hears of it only once it is really carried: it
/// builds its rows again at every touch otherwise, a scroll's too.
class HoldDragRow extends StatelessWidget {
  const HoldDragRow({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  void _touched(BuildContext context, PointerDownEvent e) {
    final list = SliverReorderableList.maybeOf(context);
    if (list == null || e.buttons != kPrimaryButton) return;
    // Its own recogniser, not the row's: the row is taken out of the list
    // while it is carried.
    final hold = HoldDrag(debugOwner: this);
    Drag? drag;
    var last = e.position;
    hold
      ..onStart = (at) {
        final handed = _HandedOver();
        list.startItemDragReorder(index: index, event: e, recognizer: handed);
        drag = handed.drag;
      }
      ..onMove = (at) {
        drag?.update(DragUpdateDetails(globalPosition: at, delta: at - last));
        last = at;
      }
      ..onDrop = (() => drag?.end(DragEndDetails()))
      ..onCancel = (() => drag?.cancel())
      ..onLeft = (() => scheduleMicrotask(hold.dispose))
      ..addPointer(e);
  }

  @override
  Widget build(BuildContext context) =>
      Listener(onPointerDown: (e) => _touched(context, e), child: child);
}

/// Gives the list's own [drag] to a gesture already won.
class _HandedOver extends MultiDragGestureRecognizer {
  _HandedOver() : super(debugOwner: null);

  Drag? drag;

  @override
  void addPointer(PointerDownEvent event) =>
      drag = onStart?.call(event.position);

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      throw StateError('handed a pointer of its own');

  @override
  String get debugDescription => 'handed over';
}

/// Ctrl, ⌘ or Shift is down: a press picks one more, on any row or bar
/// (a desktop's way to pick several).
bool get pickKeyHeld {
  final k = HardwareKeyboard.instance;
  return k.isControlPressed || k.isMetaPressed || k.isShiftPressed;
}
