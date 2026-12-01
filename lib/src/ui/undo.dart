import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide UndoHistory;
import 'package:flutter/services.dart';

import '../services/device_settings.dart';
import '../services/undo_history.dart';
import 'text/strings.dart';

/// Apple keyboards: `Cmd` for `Ctrl`.
bool get appleKeys =>
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.macOS;

/// This device's key combinations per action ([ShortcutAction]); main
/// fills it from [DeviceSettings] and [saveShortcut] writes back.
final shortcutKeys = ValueNotifier<Map<String, List<String>>>(
  defaultShortcuts(apple: appleKeys),
);

/// Sets [action]'s keys (null: the default). Main points it at
/// [DeviceSettings.setShortcut]; alone it changes [shortcutKeys] only.
void Function(String action, List<String>? keys) saveShortcut = (a, keys) {
  shortcutKeys.value = {
    ...shortcutKeys.value,
    a: keys ?? defaultShortcuts(apple: appleKeys)[a] ?? const [],
  };
};

/// The settings row that waits for a key combination, if any: while it
/// holds the focus the next keys are its to keep, not the app's to run.
FocusNode? keyChooser;

/// `Ctrl+Shift+Z` as an activator; null when unreadable.
SingleActivator? parseKeys(String text) {
  final parts = text.split('+');
  final name = parts.last.toUpperCase();
  final key = LogicalKeyboardKey.knownLogicalKeys
      .where((k) => k.keyLabel.toUpperCase() == name)
      .firstOrNull;
  if (key == null) return null;
  final mods = parts.sublist(0, parts.length - 1).toSet();
  return SingleActivator(
    key,
    control: mods.contains('Ctrl'),
    meta: mods.contains('Cmd'),
    shift: mods.contains('Shift'),
    alt: mods.contains('Alt'),
  );
}

/// The keys held now with [key], as `Ctrl+Shift+Z`; null for a modifier
/// alone (still choosing).
String? keysOf(LogicalKeyboardKey key) {
  final modifiers = {
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
  };
  if (modifiers.contains(key) || key.keyLabel.isEmpty) return null;
  final k = HardwareKeyboard.instance;
  return [
    if (k.isControlPressed) 'Ctrl',
    if (k.isMetaPressed) 'Cmd',
    if (k.isAltPressed) 'Alt',
    if (k.isShiftPressed) 'Shift',
    key.keyLabel.toUpperCase(),
  ].join('+');
}

/// The physical key of a letter or digit [label] on a US layout, or
/// null: what a non-Latin layout or an input method still reports when
/// its logical key is a jamo or a kana (Ctrl+ㅋ is Ctrl+Z).
PhysicalKeyboardKey? _physicalOf(String label) {
  if (label.length != 1) return null;
  final c = label.toUpperCase().codeUnitAt(0);
  if (c >= 0x41 && c <= 0x5A) return PhysicalKeyboardKey(0x00070004 + c - 0x41);
  if (c >= 0x31 && c <= 0x39) return PhysicalKeyboardKey(0x0007001e + c - 0x31);
  if (c == 0x30) return PhysicalKeyboardKey.digit0;
  return null;
}

/// [event] with the keys held now is [keys] (`Ctrl+Shift+Z`): the same
/// modifiers, and the same key — by what it types, or, where the layout
/// types no Latin letter there (a Korean or Japanese input method, a
/// Cyrillic layout), by where it sits.
bool keysHit(String keys, KeyEvent event, HardwareKeyboard held) {
  final want = parseKeys(keys);
  if (want == null) return false;
  if (want.control != held.isControlPressed ||
      want.meta != held.isMetaPressed ||
      want.shift != held.isShiftPressed ||
      want.alt != held.isAltPressed) {
    return false;
  }
  if (event.logicalKey == want.trigger) return true;
  final typed = event.logicalKey.keyLabel;
  final latin = typed.length == 1 && typed.codeUnitAt(0) < 0x80;
  return !latin && event.physicalKey == _physicalOf(want.trigger.keyLabel);
}

/// The app's keys ([shortcutKeys]): each action id in [runs]
/// ([ShortcutAction]) to its callback.
///
/// Heard from the keyboard itself, not through the focus (유저 2026-12-01:
/// Ctrl+Z did nothing after a bar was dragged — whatever held the focus
/// then stood outside the keys' reach): they work wherever the focus
/// is, or with none. Two things still come first:
/// - a text field being typed in keeps undo and redo (its typing, not
///   the app's);
/// - a dialog, a menu or a picker over the screen: the keys wait until
///   it is gone.
class AppKeys extends StatefulWidget {
  const AppKeys({super.key, required this.runs, required this.child});

  final Map<String, VoidCallback> runs;
  final Widget child;

  @override
  State<AppKeys> createState() => _AppKeysState();
}

class _AppKeysState extends State<AppKeys> {
  static const _fieldsOwn = {ShortcutAction.undo, ShortcutAction.redo};

  static bool get _typing {
    final ctx = FocusManager.instance.primaryFocus?.context;
    return ctx != null &&
        (ctx.widget is EditableText ||
            ctx.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    // Something lies over this screen: its keys, not ours.
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    if (keyChooser?.hasFocus ?? false) return false;
    for (final MapEntry(key: action, value: run) in widget.runs.entries) {
      for (final keys in shortcutKeys.value[action] ?? const <String>[]) {
        if (!keysHit(keys, event, HardwareKeyboard.instance)) continue;
        if (_fieldsOwn.contains(action) && _typing) return false;
        run();
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// ↶ ↷ for touch: icons only (the word is the tooltip), greyed with
/// nothing to undo or redo. Follows [history].
class UndoButtons extends StatelessWidget {
  const UndoButtons({
    super.key,
    required this.history,
    required this.onUndo,
    required this.onRedo,
  });

  final UndoHistory history;
  final VoidCallback onUndo;
  final VoidCallback onRedo;

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: history.changes,
    builder: (context, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (key, icon, word, can, run) in [
          ('undo', Icons.undo, S.undo.t, history.canUndo, onUndo),
          ('redo', Icons.redo, S.redo.t, history.canRedo, onRedo),
        ])
          IconButton(
            key: Key(key),
            tooltip: word,
            onPressed: can ? run : null,
            icon: Icon(icon, size: 20),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            padding: EdgeInsets.zero,
          ),
      ],
    ),
  );
}
