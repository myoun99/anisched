import 'dart:async';

import 'package:flutter/material.dart';

import 'app_window.dart';
import 'catalogue_lists.dart';
import 'fit_text.dart';
import 'instant.dart';
import 'pick_field.dart';
import 'plan_actions.dart';
import 'text/strings.dart';
import 'theme.dart';
import 'widgets.dart';

/// 「회사와 작품」: every client and title there is, renamed, coloured and
/// deleted; a client opens its titles, a title its episodes, an episode
/// its parts, and a title's ⚙ its stages.
Future<void> showNamesWindow(BuildContext context, PlanActions act) =>
    showAppWindow<void>(
      context,
      key: const Key('names-window'),
      title: S.companiesWorks.t,
      list: (_) => _Names(act: act),
    );

/// One list on the way down, and what it is of.
sealed class _Page {
  const _Page(this.title);

  final String title;
}

class _Works extends _Page {
  const _Works(super.title, this.client);

  final int client;
}

class _Episodes extends _Page {
  const _Episodes(super.title, this.work);

  final int work;
}

class _Parts extends _Page {
  const _Parts(super.title, this.episode);

  final int episode;
}

class _Names extends StatefulWidget {
  const _Names({required this.act});

  final PlanActions act;

  @override
  State<_Names> createState() => _NamesState();
}

class _NamesState extends State<_Names> {
  late final _lists = CatalogueLists(
    widget.act,
    changed: () {
      if (mounted) setState(() {});
    },
  );
  final _query = TextEditingController();
  bool _clients = false;
  final _way = <_Page>[];

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _down(_Page p) => setState(() {
    _query.clear();
    _way.add(p);
  });

  Widget _list() {
    void toEpisodes(PickOption<int> o) => _down(_Episodes(o.title, o.value));
    switch (_way.lastOrNull) {
      case null when _clients:
        return _Lines(
          key: const ValueKey('clients'),
          list: _lists.clients(),
          query: _query.text,
          onOpen: (o) => _down(_Works(o.title, o.value)),
        );
      case null:
        return _Lines(
          key: const ValueKey('works'),
          list: _lists.works(context),
          query: _query.text,
          onOpen: toEpisodes,
        );
      case final _Works p:
        return _Lines(
          key: ValueKey('client-${p.client}'),
          list: _lists.works(context, of: p.client),
          query: _query.text,
          onOpen: toEpisodes,
        );
      case final _Episodes p:
        return _Lines(
          key: ValueKey('work-${p.work}'),
          list: _lists.episodes(p.work),
          query: _query.text,
          onOpen: (o) => _down(_Parts(o.title, o.value)),
        );
      case final _Parts p:
        return _Lines(
          key: ValueKey('episode-${p.episode}'),
          list: _lists.parts(p.episode),
          query: _query.text,
          onOpen: null,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: _way.isEmpty
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentGroup(
                    children: [
                      for (final (on, w) in [
                        (false, S.title),
                        (true, S.client),
                      ])
                        SegmentButton(
                          key: Key(on ? 'names-clients' : 'names-works'),
                          label: w.t,
                          selected: _clients == on,
                          onTap: () => setState(() => _clients = on),
                        ),
                    ],
                  ),
                )
              : Row(
                  spacing: 4,
                  children: [
                    IconButton(
                      key: const Key('names-back'),
                      tooltip: S.back.t,
                      onPressed: () => setState(() {
                        _query.clear();
                        _way.removeLast();
                      }),
                      icon: const Icon(Icons.arrow_back, size: 20),
                    ),
                    Expanded(
                      child: FitText(
                        [for (final p in _way) p.title].join(' › '),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: TextField(
            key: const Key('names-search'),
            controller: _query,
            onTapOutside: unfocusOutside,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search, size: 18, color: c.muted),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        Flexible(child: _list()),
      ],
    );
  }
}

/// The lines of one list, read again for other words and after a change.
class _Lines<T> extends StatefulWidget {
  const _Lines({
    super.key,
    required this.list,
    required this.query,
    required this.onOpen,
  });

  final CatalogueList<T> list;
  final String query;
  final ValueChanged<PickOption<T>>? onOpen;

  @override
  State<_Lines<T>> createState() => _LinesState<T>();
}

class _LinesState<T> extends State<_Lines<T>> {
  List<PickOption<T>> _options = const [];
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(_Lines<T> old) {
    super.didUpdateWidget(old);
    unawaited(_load());
  }

  Future<void> _load() async {
    final n = ++_asked;
    final o = await widget.list.search(widget.query.trim());
    if (mounted && n == _asked) setState(() => _options = o);
  }

  @override
  Widget build(BuildContext context) {
    final foot = 12 + MediaQuery.paddingOf(context).bottom;
    final tools = widget.list.tools;
    return ListView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.only(bottom: foot),
      itemExtent: 46,
      itemCount: _options.length,
      itemBuilder: (context, i) {
        final o = _options[i];
        if (tools == null) return ListTile(title: FitText(o.title));
        return PresetLine<T>(
          key: ValueKey(o.value),
          option: o,
          tools: tools,
          onPick: () => widget.onOpen?.call(o),
          onChanged: _load,
        );
      },
    );
  }
}
