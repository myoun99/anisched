import 'package:flutter/material.dart';

import '../controllers/unit_actions.dart';
import '../models/number_style.dart';
import 'format.dart';
import 'catalogue_lists.dart';
import 'client_pick.dart';
import 'instant.dart';
import 'pick_field.dart';
import 'plan_actions.dart';
import 'text/strings.dart';
import 'theme.dart';
import 'widgets.dart';

/// Edits a picked bundle (one work · episode · part), shaped like the
/// event dialog: the client (picked or made, coloured — the register
/// screen's picker), the work's title, the episode's number and
/// subtitle, the part's name when it has one. Null when cancelled.
Future<BundleEdit?> editBundle(
  BuildContext context, {
  required BundleEdit initial,
  required String? clientName,
  required PlanActions act,
}) => showInstantDialog<BundleEdit>(
  context: context,
  builder: (_) =>
      _BundleEditor(initial: initial, clientName: clientName, act: act),
);

class _BundleEditor extends StatefulWidget {
  const _BundleEditor({
    required this.initial,
    required this.clientName,
    required this.act,
  });

  final BundleEdit initial;
  final String? clientName;
  final PlanActions act;

  @override
  State<_BundleEditor> createState() => _BundleEditorState();
}

class _BundleEditorState extends State<_BundleEditor> {
  late PickOption<int>? _client = switch (widget.initial.clientId) {
    final id? => (value: id, title: widget.clientName ?? '', note: null),
    null => null,
  };
  late final _lists = CatalogueLists(
    widget.act,
    changed: () => setState(() {}),
  );
  late final _work = TextEditingController(text: widget.initial.workTitle);
  // The value alone (7), the notation (#) outside the field.
  late final _number = TextEditingController(
    text: parseEpisodeInput(widget.initial.episodeNumber, episodeStyle.value),
  );
  late final _subtitle = TextEditingController(
    text: widget.initial.episodeTitle ?? '',
  );
  late final _part = TextEditingController(
    text: widget.initial.partLabel ?? '',
  );

  @override
  void dispose() {
    for (final c in [_work, _number, _subtitle, _part]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _ready =>
      _work.text.trim().isNotEmpty &&
      _number.text.trim().isNotEmpty &&
      (widget.initial.partLabel == null || _part.text.trim().isNotEmpty);

  void _save() {
    if (!_ready) return;
    final sub = _subtitle.text.trim();
    Navigator.of(context).pop<BundleEdit>((
      clientId: _client?.value,
      workTitle: _work.text.trim(),
      episodeNumber: _number.text.trim(),
      episodeTitle: sub.isEmpty ? null : sub,
      partLabel: widget.initial.partLabel == null ? null : _part.text.trim(),
    ));
  }

  Widget _field(
    String key,
    TextEditingController c,
    String label, {
    String? prefix,
  }) => TextField(
    key: Key(key),
    controller: c,
    decoration: InputDecoration(
      labelText: label,
      prefixText: prefix,
      prefixStyle: TextStyle(color: AppColors.of(context).faint),
    ),
    onChanged: (_) => setState(() {}),
    onSubmitted: (_) => _save(),
  );

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return AlertDialog(
      key: const Key('bundle-editor'),
      scrollable: true,
      title: DialogTitle(Icons.edit_outlined, S.edit.t),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            ClientPick(
              picked: _client,
              lists: _lists,
              width: 200,
              onPicked: (x) => setState(() => _client = x),
              onChanged: (id, name) {
                if (_client?.value != id) return;
                _client = name == null
                    ? null
                    : (value: id, title: name, note: null);
              },
            ),
            _field('edit-work', _work, S.title.t),
            Text(
              S.editWorkWide.t,
              style: TextStyle(fontSize: 11, color: c.muted),
            ),
            Row(
              spacing: 10,
              children: [
                SizedBox(
                  width: 90,
                  child: _field(
                    'edit-episode',
                    _number,
                    S.episode.t,
                    prefix: episodeStyle.value.prefix,
                  ),
                ),
                Expanded(
                  child: _field('edit-subtitle', _subtitle, S.subtitle.t),
                ),
              ],
            ),
            if (widget.initial.partLabel != null)
              _field('edit-part', _part, S.part.t),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(S.cancel.t),
        ),
        FilledButton(
          key: const Key('edit-ok'),
          onPressed: _ready ? _save : null,
          child: Text(S.ok.t),
        ),
      ],
    );
  }
}
