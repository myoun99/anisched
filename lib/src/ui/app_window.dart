import 'package:flutter/material.dart';

import 'instant.dart';
import 'text/strings.dart';
import 'theme.dart';

/// The app's one window: a [title] and ✕, then [builder]'s contents,
/// scrolling when they are long. Up from the bottom where the screen
/// stands, in the middle where it lies (the ratio alone decides); never
/// taller than the screen, never over its safe edges. Opens at once.
/// [pinned] stays under the title; [list] in place of [builder] is a
/// scroll view of its own (long lists).
Future<T?> showAppWindow<T>(
  BuildContext context, {
  required String title,
  WidgetBuilder? builder,
  WidgetBuilder? pinned,
  WidgetBuilder? list,
  Key? key,
}) => showInstantDialog<T>(
  context: context,
  builder: (context) => AppWindow(
    key: key,
    title: title,
    pinned: pinned == null ? null : Builder(builder: pinned),
    list: list != null,
    child: Builder(builder: (list ?? builder)!),
  ),
);

class AppWindow extends StatelessWidget {
  const AppWindow({
    super.key,
    required this.title,
    required this.child,
    this.pinned,
    this.list = false,
  });

  final String title;

  /// Stays under the title while the rest scrolls.
  final Widget? pinned;
  final Widget child;

  /// [child] is a scroll view of its own (a long list, built as it shows).
  final bool list;

  /// As wide as reading wants on a lying screen.
  static const _wide = 520.0;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final media = MediaQuery.of(context);
    final standing = media.size.height >= media.size.width;
    const round = Radius.circular(18);
    return Padding(
      // Over the keyboard, clear of a notch.
      padding: EdgeInsets.fromLTRB(
        standing ? 0 : 16 + media.padding.left,
        media.padding.top + (standing ? 48 : 12),
        standing ? 0 : 16 + media.padding.right,
        media.viewInsets.bottom + (standing ? 0 : 12),
      ),
      child: Align(
        alignment: standing ? Alignment.bottomCenter : Alignment.center,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: standing ? double.infinity : _wide,
          ),
          child: Material(
            key: const Key('app-window'),
            color: c.panel,
            clipBehavior: Clip.antiAlias,
            borderRadius: standing
                ? const BorderRadius.vertical(top: round)
                : const BorderRadius.all(round),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 8, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          key: const Key('window-title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        key: const Key('window-close'),
                        tooltip: S.close.t,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close, size: 22),
                      ),
                    ],
                  ),
                ),
                if (pinned case final p?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                    child: p,
                  ),
                Flexible(
                  child: list
                      ? child
                      : SingleChildScrollView(
                          padding: EdgeInsets.fromLTRB(
                            18,
                            4,
                            18,
                            18 + (standing ? media.padding.bottom : 0),
                          ),
                          child: child,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
