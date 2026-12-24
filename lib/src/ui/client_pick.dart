import 'package:flutter/material.dart';

import 'catalogue_lists.dart';
import 'color_pick.dart';
import 'pick_field.dart';
import 'text/strings.dart';

/// The client picker with its colour swatch beside it: pick a registered
/// client, make one with 「+ 새로 만들기」, colour the picked one. One
/// widget for the register screen and the edit dialog.
class ClientPick extends StatelessWidget {
  const ClientPick({
    super.key,
    required this.picked,
    required this.lists,
    required this.onPicked,
    this.onChanged,
    this.width = 220,
  });

  final PickOption<int>? picked;
  final CatalogueLists lists;
  final ValueChanged<PickOption<int>> onPicked;

  /// A client renamed in the list, or deleted (null).
  final void Function(int id, String? name)? onChanged;
  final double width;

  @override
  Widget build(BuildContext context) {
    final act = lists.act;
    final list = lists.clients(after: onChanged);
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        PickField<int>(
          key: const Key('pick-client'),
          current: picked?.value,
          label: S.client.t,
          width: width,
          value: picked?.title,
          search: list.search,
          tools: list.tools,
          onPicked: onPicked,
          onCreate: act.when(
            (String name) async =>
                (value: act.createClient(name), title: name, note: null),
          ),
        ),
        if (picked case final cl? when act.data.writable)
          ColorPickButton(
            menuKey: const Key('client-color'),
            color: lists.swatch(cl.value),
            tooltip: S.client.t,
            onPicked: (col) => lists.colorClient(cl.value, col),
          ),
      ],
    );
  }
}
