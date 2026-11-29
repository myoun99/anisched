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

class _KeyIntent extends Intent {
  const _KeyIntent(this.action);

  final String action;
}

/// Runs the action's callback. Undo and redo step aside while a text
/// field has the focus: the keys go on to the field's own undo (its
/// typing, not the app's).
class _KeyAction extends Action<_KeyIntent> {
  _KeyAction(this.runs);

  final Map<String, VoidCallback> runs;

  static const _fieldsOwn = {ShortcutAction.undo, ShortcutAction.redo};

  static bool get _typing {
    final ctx = FocusManager.instance.primaryFocus?.context;
    return ctx != null &&
        (ctx.widget is EditableText ||
            ctx.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  @override
  bool isEnabled(_KeyIntent intent) =>
      runs.containsKey(intent.action) &&
      !(_fieldsOwn.contains(intent.action) && _typing);

  @override
  Object? invoke(_KeyIntent intent) {
    runs[intent.action]!();
    return null;
  }
}

/// The app's keys over [child] ([shortcutKeys]): each action id in
/// [runs] ([ShortcutAction]) to its callback. Holds a focus of its own
/// so the keys work with nothing else focused.
class AppKeys extends StatelessWidget {
  const AppKeys({super.key, required this.runs, required this.child});

  final Map<String, VoidCallback> runs;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<Map<String, List<String>>>(
        valueListenable: shortcutKeys,
        builder: (context, keys, child) => Shortcuts(
          shortcuts: {
            for (final action in runs.keys)
              for (final k in keys[action] ?? const <String>[])
                ?parseKeys(k): _KeyIntent(action),
          },
          child: child!,
        ),
        child: Actions(
          actions: {_KeyIntent: _KeyAction(runs)},
          child: Focus(autofocus: true, child: child),
        ),
      );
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
