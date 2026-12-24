import 'package:flutter/material.dart';

import 'client_chip.dart';
import 'instant.dart';

import '../controllers/view_filter.dart';
import 'theme.dart';
import 'widgets.dart';
import 'text/strings.dart';

/// The deadline windows' words.
extension DueRangeWords on DueRange {
  S get word => switch (this) {
    DueRange.all => S.fAll,
    DueRange.today => S.today,
    DueRange.late => S.fLate,
    DueRange.within3 => S.fWithin3,
    DueRange.within14 => S.fWithin14,
    DueRange.later => S.fLater,
  };

  String get label => word.t;
}

sealed class _Choice {
  const _Choice();
}

class _Range extends _Choice {
  const _Range(this.range);
  final DueRange range;
}

class _Client extends _Choice {
  const _Client(this.id);
  final int? id;
}

class _Work extends _Choice {
  const _Work(this.id);
  final int? id;
}

class _Done extends _Choice {
  const _Done();
}

class _Archived extends _Choice {
  const _Archived();
}

class _HandedOff extends _Choice {
  const _HandedOff();
}

/// One button for every filter: its face names what is chosen
/// (「전체」 when nothing is), the menu lists 기간 · 회사 · 작품 · 완료.
class FilterButton extends StatelessWidget {
  const FilterButton({
    super.key,
    required this.filter,
    required this.onChanged,
    this.clients = const {},
    this.works = const {},
  });

  final ViewFilter filter;
  final ValueChanged<ViewFilter> onChanged;

  /// Client names by id.
  final Map<int, ClientTag> clients;

  /// Work titles by id.
  final Map<int, String> works;

  String get _label {
    final parts = [
      if (filter.range != DueRange.all) filter.range.label,
      if (filter.clientId != null) clients[filter.clientId]?.name ?? '',
      if (filter.workId != null) works[filter.workId] ?? '',
      if (filter.showDone) S.fWithDone.t,
      if (filter.showHandedOff) S.dropped.t,
      if (filter.showArchived) S.archive.t,
    ];
    return parts.isEmpty ? S.fAll.t : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    // Compact rows: a small check, the label; section names as dim
    // captions. No Material check-row padding.
    final c = AppColors.of(context);
    PopupMenuItem<_Choice> item(
      _Choice v,
      String text,
      bool on, {
      ClientTag? client,
      IconData? icon,
    }) => PopupMenuItem<_Choice>(
      key: icon == null ? null : const Key('filter-archived'),
      value: v,
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        spacing: 6,
        children: [
          SizedBox(
            width: 14,
            child: on ? const Icon(Icons.check, size: 14) : null,
          ),
          if (icon != null) Icon(icon, size: 14, color: c.muted),
          Flexible(
            child: client != null
                ? ColorChip.of(client, fitName: false)
                : Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: on ? FontWeight.w700 : null,
                    ),
                  ),
          ),
        ],
      ),
    );
    PopupMenuItem<_Choice> head(String text) => PopupMenuItem<_Choice>(
      enabled: false,
      height: 22,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      child: Text(text, style: TextStyle(fontSize: 11, color: c.muted)),
    );
    return AppMenu<_Choice>(
      key: const Key('filter-button'),
      menuPadding: const EdgeInsets.symmetric(vertical: 4),
      constraints: const BoxConstraints(minWidth: 150, maxWidth: 220),
      onSelected: (c) => onChanged(switch (c) {
        _Range(:final range) => filter.copyWith(range: range),
        _Client(:final id) => filter.copyWith(clientId: () => id),
        _Work(:final id) => filter.copyWith(workId: () => id),
        _Done() => filter.copyWith(showDone: !filter.showDone),
        _HandedOff() => filter.copyWith(showHandedOff: !filter.showHandedOff),
        _Archived() => filter.copyWith(showArchived: !filter.showArchived),
      }),
      itemBuilder: (_) => [
        head(S.fPeriod.t),
        for (final r in DueRange.values)
          item(_Range(r), r.label, filter.range == r),
        if (clients.isNotEmpty) ...[
          head(S.client.t),
          item(const _Client(null), S.allClients.t, filter.clientId == null),
          for (final e in clients.entries)
            item(
              _Client(e.key),
              e.value.name,
              filter.clientId == e.key,
              client: e.value,
            ),
        ],
        head(S.title.t),
        item(const _Work(null), S.allTitles.t, filter.workId == null),
        for (final e in works.entries)
          item(_Work(e.key), e.value, filter.workId == e.key),
        head(S.stSubmitted.t),
        item(const _Done(), S.showDone.t, filter.showDone),
        item(const _HandedOff(), S.showDropped.t, filter.showHandedOff),
        item(
          const _Archived(),
          S.showArchived.t,
          filter.showArchived,
          icon: Icons.archive_outlined,
        ),
      ],
      child: ToolbarButton(
        label: _label,
        icon: Icons.filter_list,
        selected: !filter.isDefault,
        dropdown: true,
      ),
    );
  }
}
