import 'package:flutter/material.dart';

import '../../core/size_class.dart';
import '../../models/progress.dart';
import '../card_pick.dart';
import '../date_span.dart';
import '../due_button.dart';
import '../event_editor.dart';
import '../form_parts.dart';
import '../format.dart';
import '../frame.dart';
import '../plan_actions.dart';
import '../text/strings.dart';
import '../theme.dart';
import '../widgets.dart';
import 'register_view.dart';

/// What the ＋ screen makes.
enum AddKind { work, event, dayOff }

/// ＋: everything new starts here (docs/redesign) — work (the register
/// form), an event, days off. Each form keeps what was typed while
/// another is in sight.
class AddView extends StatefulWidget {
  const AddView({
    super.key,
    required this.now,
    required this.layout,
    required this.act,
    this.onEditPresets,
  });

  final DateTime now;
  final ScreenLayout layout;
  final PlanActions act;
  final VoidCallback? onEditPresets;

  @override
  State<AddView> createState() => _AddViewState();
}

class _AddViewState extends State<AddView> {
  AddKind _kind = AddKind.work;

  /// The forms seen so far: one is built when it is first opened.
  late final _seen = {_kind};

  @override
  Widget build(BuildContext context) {
    final host = context.dependOnInheritedWidgetOfExactType<PillHost>();
    return ColoredBox(
      color: AppColors.of(context).panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SegmentGroup(
                children: [
                  for (final (k, w) in [
                    (AddKind.work, S.workNoun),
                    (AddKind.event, S.eventNoun),
                    (AddKind.dayOff, S.daysOff),
                  ])
                    SegmentButton(
                      key: Key('add-${k.name}'),
                      label: w.t,
                      selected: _kind == k,
                      onTap: () => setState(() => _seen.add(_kind = k)),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _kind.index,
              sizing: StackFit.expand,
              children: [
                for (final k in AddKind.values)
                  // The pill floats in the form in sight.
                  PillHost(
                    pill: k == _kind ? host?.pill : null,
                    child: switch (k) {
                      _ when !_seen.contains(k) => const SizedBox.shrink(),
                      AddKind.work => RegisterView(
                        now: widget.now,
                        layout: widget.layout,
                        act: widget.act,
                        onEditPresets: widget.onEditPresets,
                      ),
                      _ => _EventForm(
                        key: ValueKey(k),
                        now: widget.now,
                        act: widget.act,
                        rest: k == AddKind.dayOff,
                      ),
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// An event on a card's bar or on the ruler; or, [rest], days off.
class _EventForm extends StatefulWidget {
  const _EventForm({
    super.key,
    required this.now,
    required this.act,
    required this.rest,
  });

  final DateTime now;
  final PlanActions act;
  final bool rest;

  @override
  State<_EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<_EventForm> {
  final _words = EventWords();
  late DateTime _from = startOfDay(widget.now);
  late DateTime _to = _from;
  PartGroup? _card;

  @override
  void initState() {
    super.initState();
    _words.addListener(_typed);
  }

  void _typed() => setState(() {});

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _clear() => setState(() {
    _words.clear();
    _from = _to = startOfDay(widget.now);
    _card = null;
  });

  EventSave? get _made => _words.answer(
    rest: widget.rest,
    orElse: widget.rest ? S.daysOff.t : null,
  );

  void _add() {
    final made = _made;
    if (made == null) return;
    final (from, to, card) = (_from, _to, _card);
    _clear();
    widget.act.addEvent(made, from, to: to, card: card?.key);
  }

  Future<void> _pickCard() async {
    final data = widget.act.data;
    final g = await pickCard(
      context,
      title: S.workNoun.t,
      first: const [],
      groups: data.visible(widget.now),
      now: widget.now,
    );
    if (g != null && mounted) setState(() => _card = g);
  }

  Widget _day(
    String key,
    DateTime at,
    String title,
    ValueChanged<DateTime> to,
  ) => DueButton(
    key: Key(key),
    title: title,
    due: at,
    onPicked: (d) => setState(() => to(startOfDay(d))),
    child: Text(
      formatDate(at),
      style: TextStyle(
        decoration: TextDecoration.underline,
        decorationColor: AppColors.of(context).faint,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final rest = widget.rest;
    final ready = widget.act.data.writable && _made != null;
    return FormScreen(
      foot: FormFoot(
        sum: _made == null
            ? S.writeX.f({'x': S.eventTitle.t})
            : [
                daysText(_from, _to),
                if (_card case final g?) unitLine(g),
              ].join(' · '),
        onDone: ready ? _add : null,
        onReset: _clear,
      ),
      sections: [
        TitledPanel(
          icon: Icons.event_outlined,
          title: S.schedule.t,
          children: [
            if (rest)
              DateSpanPill(
                label: '',
                start: _day('event-from', _from, S.daysOff.t, (d) {
                  _from = d;
                  if (_to.isBefore(d)) _to = d;
                }),
                end: _day('event-to', _to, S.daysOff.t, (d) {
                  _to = d;
                  if (d.isBefore(_from)) _from = d;
                }),
                length: spanLengthText(_from, _to),
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: PillBox(
                  child: _day(
                    'event-from',
                    _from,
                    S.eventNoun.t,
                    (d) => _from = _to = d,
                  ),
                ),
              ),
          ],
        ),
        // Whose bar it stands on; none: the ruler's.
        if (!rest)
          TitledPanel(
            icon: Icons.view_agenda_outlined,
            title: S.workNoun.t,
            children: [
              Row(
                spacing: 8,
                children: [
                  Flexible(
                    child: ChoicePill(
                      key: const Key('event-card'),
                      label: switch (_card) {
                        final g? => unitLine(g),
                        null => '—',
                      },
                      onTap: _pickCard,
                    ),
                  ),
                  if (_card != null)
                    IconButton(
                      key: const Key('event-no-card'),
                      tooltip: S.clear.t,
                      onPressed: () => setState(() => _card = null),
                      icon: Icon(Icons.close, size: 18, color: c.muted),
                    ),
                ],
              ),
            ],
          ),
        TitledPanel(
          icon: rest ? Icons.beach_access_outlined : Icons.event_note_outlined,
          title: rest ? S.daysOff.t : S.eventNoun.t,
          children: [EventFields(words: _words, timed: !rest, onSubmit: _add)],
        ),
      ],
    );
  }
}
