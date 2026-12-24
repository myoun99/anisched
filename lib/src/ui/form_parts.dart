import 'package:flutter/material.dart';

import 'fit_text.dart';
import 'frame.dart';
import 'text/strings.dart';
import 'theme.dart';
import 'widgets.dart';

/// A form over a whole screen: its [sections] scrolling clear of the
/// pill, and its foot ([FormFoot]) always in sight.
class FormScreen extends StatelessWidget {
  const FormScreen({
    super.key,
    required this.sections,
    required this.foot,
    this.scrollKey,
    this.physics,
  });

  final List<Widget> sections;
  final Widget foot;
  final Key? scrollKey;
  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.of(context).panel,
    child: Column(
      children: [
        Expanded(
          child: PillArea(
            child: OwnScroll(
              builder: (controller) => Builder(
                // Under the area: it knows the pill's room.
                builder: (context) => Scrollbar(
                  controller: controller,
                  child: SingleChildScrollView(
                    key: scrollKey,
                    controller: controller,
                    physics: physics,
                    padding: EdgeInsets.fromLTRB(
                      12,
                      4,
                      12,
                      20 + PillArea.room(context),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: sections,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        foot,
      ],
    ),
  );
}

/// One card of a form: its icon and title on the left (any tools on the
/// right), then its contents.
class FormSection extends StatelessWidget {
  const FormSection({
    super.key,
    required this.icon,
    required this.title,
    required this.child,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Panel(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 6,
            children: [
              Icon(icon, size: 16, color: c.muted),
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: c.muted,
                ),
              ),
              if (trailing case final t?) Expanded(child: t),
            ],
          ),
          child,
        ],
      ),
    );
  }
}

/// A form's foot, fixed above the tabs (and the keyboard): starting over
/// on the left, quiet; what would be made in a line, or what is still to
/// choose; the one main button.
class FormFoot extends StatelessWidget {
  const FormFoot({
    super.key,
    required this.sum,
    required this.onDone,
    required this.onReset,
  });

  final String sum;

  /// Null: not ready.
  final VoidCallback? onDone;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      key: const Key('register-actions'),
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 14, 6),
        child: Row(
          spacing: 6,
          children: [
            IconButton(
              key: const Key('register-reset'),
              tooltip: S.resetForm.t,
              onPressed: onReset,
              icon: Icon(Icons.restart_alt, size: 20, color: c.muted),
            ),
            Expanded(
              child: FitText(
                sum,
                key: const Key('register-sum'),
                style: TextStyle(color: onDone == null ? c.muted : null),
              ),
            ),
            FilledButton(
              key: const Key('register'),
              onPressed: onDone,
              child: Text(S.register.t),
            ),
          ],
        ),
      ),
    );
  }
}
