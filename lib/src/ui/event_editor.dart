/// One window for a dated event (アフレコ, 打ち合わせ…), like a calendar
/// app's: title, an optional time, a note. The same window edits or
/// removes one.
library;

import 'package:flutter/material.dart';

import '../models/progress.dart';
import 'due_button.dart';
import 'format.dart';
import 'instant.dart';
import 'text/strings.dart';
import 'theme.dart';
import 'widgets.dart';

/// What the window answers: the event to save, or its removal.
sealed class EventAnswer {
  const EventAnswer();
}

class EventSave extends EventAnswer {
  const EventSave({
    required this.title,
    this.timeMinutes,
    this.note,
    this.rest = false,
  });

  final String title;

  /// A day off (only for events on no episode: the ruler's).
  final bool rest;

  /// Minutes past midnight; null = all day.
  final int? timeMinutes;
  final String? note;
}

class EventRemove extends EventAnswer {
  const EventRemove();
}

/// Opens the window for a new event on [day], or for [existing].
Future<EventAnswer?> showEventEditor(
  BuildContext context, {
  required DateTime day,
  EventRow? existing,
  bool global = false,
}) => showInstantDialog<EventAnswer>(
  context: context,
  builder: (_) => _EventEditor(day: day, existing: existing, global: global),
);

/// 「09:30」.
String eventTimeLabel(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
    '${(minutes % 60).toString().padLeft(2, '0')}';

class _EventEditor extends StatefulWidget {
  const _EventEditor({required this.day, this.existing, this.global = false});

  final DateTime day;
  final EventRow? existing;

  /// An event on no episode (the date ruler's): it can be a day off.
  final bool global;

  @override
  State<_EventEditor> createState() => _EventEditorState();
}

class _EventEditorState extends State<_EventEditor> {
  late final _words = EventWords(widget.existing);

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _save() {
    final a = _words.answer(rest: widget.global && _words.rest);
    if (a != null) Navigator.of(context).pop<EventAnswer>(a);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: DialogTitle(
      Icons.event_note_outlined,
      formatDate(startOfDay(widget.day)),
    ),
    content: SizedBox(
      width: 360,
      child: EventFields(
        words: _words,
        canRest: widget.global,
        autofocus: widget.existing == null,
        onSubmit: _save,
      ),
    ),
    actions: [
      if (widget.existing != null)
        TextButton.icon(
          key: const Key('event-delete'),
          onPressed: () =>
              Navigator.of(context).pop<EventAnswer>(const EventRemove()),
          icon: const Icon(Icons.delete_outline, size: 18),
          label: Text(S.remove.t),
        ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(S.cancel.t),
      ),
      FilledButton(
        key: const Key('event-ok'),
        onPressed: _save,
        child: Text(S.ok.t),
      ),
    ],
  );
}

/// An event as it is typed: its title, time and note, a day off or not.
class EventWords extends ChangeNotifier {
  EventWords([EventRow? of])
    : title = TextEditingController(text: of?.title),
      note = TextEditingController(text: of?.note),
      _time = of?.timeMinutes,
      _rest = of?.rest ?? false {
    title.addListener(notifyListeners);
  }

  final TextEditingController title;
  final TextEditingController note;

  /// Minutes past midnight; null: all day.
  int? get time => _time;
  int? _time;
  set time(int? t) {
    _time = t;
    notifyListeners();
  }

  bool get rest => _rest;
  bool _rest;
  set rest(bool r) {
    _rest = r;
    notifyListeners();
  }

  /// What was typed; null: no title ([orElse] in its place).
  EventSave? answer({required bool rest, String? orElse}) {
    final typed = title.text.trim();
    final name = typed.isEmpty ? orElse : typed;
    if (name == null) return null;
    final more = note.text.trim();
    return EventSave(
      title: name,
      timeMinutes: _time,
      note: more.isEmpty ? null : more,
      rest: rest,
    );
  }

  void clear() {
    title.clear();
    note.clear();
    _time = null;
    _rest = false;
    notifyListeners();
  }

  @override
  void dispose() {
    title.dispose();
    note.dispose();
    super.dispose();
  }
}

/// The fields of an event, in its window and on the add screen.
class EventFields extends StatelessWidget {
  const EventFields({
    super.key,
    required this.words,
    required this.onSubmit,
    this.canRest = false,
    this.timed = true,
    this.autofocus = false,
  });

  final EventWords words;
  final VoidCallback onSubmit;

  /// An event on no episode can be a day off.
  final bool canRest;

  /// Whether it takes a time of day.
  final bool timed;
  final bool autofocus;

  Future<void> _pickTime(BuildContext context) async {
    final at = words.time;
    final t = await pickTime(
      context,
      title: S.eventTime.t,
      initial: at == null
          ? const TimeOfDay(hour: 10, minute: 0)
          : TimeOfDay(hour: at ~/ 60, minute: at % 60),
    );
    if (t != null) words.time = t.hour * 60 + t.minute;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ListenableBuilder(
      listenable: words,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          TextField(
            key: const Key('event-title'),
            controller: words.title,
            autofocus: autofocus,
            maxLength: 40,
            onTapOutside: unfocusOutside,
            decoration: InputDecoration(labelText: S.eventTitle.t),
            onSubmitted: (_) => onSubmit(),
          ),
          if (timed)
            Row(
              spacing: 8,
              children: [
                Icon(Icons.schedule, size: 18, color: c.muted),
                TextButton(
                  key: const Key('event-time'),
                  onPressed: () => _pickTime(context),
                  child: Text(
                    words.time == null
                        ? S.allDay.t
                        : eventTimeLabel(words.time!),
                  ),
                ),
                if (words.time != null)
                  IconButton(
                    key: const Key('event-all-day'),
                    tooltip: S.allDay.t,
                    onPressed: () => words.time = null,
                    icon: const Icon(Icons.close, size: 16),
                  ),
              ],
            ),
          if (canRest)
            Row(
              spacing: 8,
              children: [
                Icon(Icons.beach_access_outlined, size: 18, color: c.muted),
                Expanded(child: Text(S.daysOff.t)),
                Switch(
                  key: const Key('event-rest'),
                  value: words.rest,
                  onChanged: (v) => words.rest = v,
                ),
              ],
            ),
          TextField(
            key: const Key('event-note'),
            controller: words.note,
            minLines: 2,
            maxLines: 4,
            onTapOutside: unfocusOutside,
            decoration: InputDecoration(labelText: S.eventNote.t),
          ),
        ],
      ),
    );
  }
}
