import 'package:flutter/material.dart';

/// Popups and dialogs open and close at once, with no transition (the
/// user found the default animations slow). Every menu, picker and dialog
/// in the app goes through these.
const AnimationStyle instant = AnimationStyle.noAnimation;

/// [showDialog] without the fade.
Future<T?> showInstantDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) =>
    showDialog<T>(context: context, animationStyle: instant, builder: builder);

/// [showDatePicker] without the fade.
Future<DateTime?> showInstantDatePicker({
  required BuildContext context,
  required DateTime firstDate,
  required DateTime lastDate,
  DateTime? initialDate,
  String? title,
}) => showInstantDialog<DateTime>(
  context: context,
  builder: (_) => DatePickerDialog(
    firstDate: firstDate,
    lastDate: lastDate,
    initialDate: initialDate,
    helpText: title,
  ),
);

/// Every text field ends editing when the user taps anywhere outside it
/// (the value is already kept by its onChanged); pass to `onTapOutside`.
void unfocusOutside(PointerDownEvent _) =>
    FocusManager.instance.primaryFocus?.unfocus();

/// The app's one drop-down menu: it opens at once (no fade) and says
/// nothing on hover unless given a [tooltip] — written once here, so no
/// menu forgets either.
class AppMenu<T> extends StatelessWidget {
  const AppMenu({
    super.key,
    required this.itemBuilder,
    required this.onSelected,
    required this.child,
    this.tooltip = '',
    this.menuPadding,
    this.constraints,
  });

  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T> onSelected;
  final Widget child;
  final String tooltip;
  final EdgeInsetsGeometry? menuPadding;
  final BoxConstraints? constraints;

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    tooltip: tooltip,
    popUpAnimationStyle: instant,
    menuPadding: menuPadding,
    constraints: constraints,
    onSelected: onSelected,
    itemBuilder: itemBuilder,
    child: child,
  );
}

/// The same menu opened by hand at [position].
Future<T?> showAppMenu<T>({
  required BuildContext context,
  required RelativeRect position,
  required List<PopupMenuEntry<T>> items,
}) => showMenu<T>(
  context: context,
  popUpAnimationStyle: instant,
  position: position,
  items: items,
);
