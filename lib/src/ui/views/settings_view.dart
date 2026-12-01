import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../undo.dart';

import '../../models/holidays.dart';

import '../../models/catalogue.dart';
import '../../models/progress.dart';
import '../../services/catalogue_reader.dart';
import '../../services/catalogue_store.dart';
import '../../services/settings_store.dart';
import '../../models/number_style.dart';
import '../pick_field.dart';
import '../stage_sets.dart';
import '../../services/device_settings.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import '../text/strings.dart';
import '../fit_text.dart';
import '../cut_add_tools.dart';

/// The user's settings: rest weekdays, days off, parallel lanes, when a
/// day starts, per-second rounding, usual speeds and this month's pay.
/// Segmented rows share their width evenly.
class SettingsView extends StatefulWidget {
  const SettingsView({
    super.key,
    required this.now,
    this.store,
    this.reader,
    this.paces = const {},
    this.refresh = 0,
    this.onChanged,
    this.roles = const [],
    this.onUndo,
  });

  /// The roles (담당), edited under 「공정」.
  final List<RoleRow> roles;

  /// The app's undo, offered after a role or a preset is deleted.
  final VoidCallback? onUndo;

  final DateTime now;

  /// Reads and writes the settings; null shows defaults, read-only.
  final CatalogueStore? store;

  /// For this month's totals.
  final CatalogueReader? reader;

  /// Usual speeds by stage name.
  final Map<String, StagePace> paces;

  /// Bumped by the shell after writes elsewhere; reloads the totals.
  final int refresh;

  /// Called after a setting is written, so the views reload.
  final VoidCallback? onChanged;

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  MonthlyTotals _totals = const {};

  /// The stage presets (a work's stage list), read with the totals.
  List<PresetRow> _presets = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_loadTotals());
  }

  @override
  void didUpdateWidget(SettingsView old) {
    super.didUpdateWidget(old);
    if (old.refresh != widget.refresh) unawaited(_loadTotals());
  }

  Future<void> _loadTotals() async {
    final r = widget.reader;
    if (r == null) return;
    final (t, presets) = await (
      r.monthlyTotals(widget.now.year, widget.now.month),
      r.presets(),
    ).wait;
    if (mounted) {
      setState(() {
        _totals = t;
        _presets = presets;
      });
    }
  }

  void _set(void Function(CatalogueStore s) write) {
    final s = widget.store;
    if (s == null) return;
    write(s);
    setState(() {});
    widget.onChanged?.call();
    // The presets are this view's own read.
    unawaited(_loadTotals());
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = widget.store?.settings;
    final rest = s?.restWeekdays ?? {DateTime.saturday, DateTime.sunday};
    final dayStart = s?.dayStartMinutes ?? 0;
    final goal = s?.dailyGoalMinutes;
    final rounding = s?.secondsRounding ?? SecondsRounding.nearest;
    final weekdays = weekdayNames();
    final display = _Group(
      icon: Icons.palette_outlined,
      title: S.display.t,
      children: [
        ValueListenableBuilder<ThemeMode>(
          valueListenable: themeModeSetting,
          builder: (context, mode, _) => _FillRow(
            children: [
              for (final (m, icon, l) in [
                (
                  ThemeMode.system,
                  Icons.brightness_auto_outlined,
                  S.themeSystem.t,
                ),
                (ThemeMode.light, Icons.light_mode_outlined, S.themeLight.t),
                (ThemeMode.dark, Icons.dark_mode_outlined, S.themeDark.t),
              ])
                SegmentButton(
                  key: Key('theme-${m.name}'),
                  icon: icon,
                  label: l,
                  selected: mode == m,
                  onTap: () => themeModeSetting.value = m,
                ),
            ],
          ),
        ),
        ValueListenableBuilder<LanguageChoice>(
          valueListenable: languageSetting,
          builder: (context, choice, _) => _Field(
            icon: Icons.translate,
            label: S.language.t,
            child: _FillRow(
              children: [
                for (final l in LanguageChoice.values)
                  SegmentButton(
                    key: Key('lang-${l.name}'),
                    compact: true,
                    icon: l == LanguageChoice.device
                        ? Icons.smartphone_outlined
                        : null,
                    tooltip: l == LanguageChoice.device ? S.langDevice.t : null,
                    label: _langLabel(l),
                    selected: choice == l,
                    onTap: () => languageSetting.value = l,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    final restDays = _Group(
      icon: Icons.event_busy_outlined,
      title: S.daysOff.t,
      children: [
        _Field(
          icon: Icons.repeat,
          label: S.restWeekdays.t,
          child: _FillRow(
            children: [
              for (var d = 1; d <= 7; d++)
                SegmentButton(
                  key: Key('rest-$d'),
                  compact: true,
                  label: weekdays[d - 1],
                  selected: rest.contains(d),
                  onTap: () => _set(
                    (st) => st.settings.restWeekdays = rest.contains(d)
                        ? (rest.toSet()..remove(d))
                        : (rest.toSet()..add(d)),
                  ),
                ),
            ],
          ),
        ),
        // Public holidays: which country's, shown on the charts, and
        // whether they are days off.
        _Field(
          icon: Icons.flag_outlined,
          label: S.holidays.t,
          child: _FillRow(
            children: [
              for (final h in HolidayCountry.values)
                SegmentButton(
                  key: Key('holiday-${h.code}'),
                  compact: true,
                  label: h == HolidayCountry.none ? '—' : h.code,
                  tooltip: switch (h) {
                    HolidayCountry.none => S.countryNone.t,
                    HolidayCountry.japan => S.countryJapan.t,
                    HolidayCountry.korea => S.countryKorea.t,
                    HolidayCountry.france => S.countryFrance.t,
                    HolidayCountry.china => S.countryChina.t,
                  },
                  selected: widget.store?.settings.holidayCountry == h,
                  onTap: () => _set((st) => st.settings.holidayCountry = h),
                ),
            ],
          ),
        ),
        _Line(
          children: [
            Icon(Icons.visibility_outlined, size: 18, color: c.muted),
            Expanded(child: Text(S.showHolidays.t)),
            Switch(
              key: const Key('holiday-show'),
              value: widget.store?.settings.showHolidays ?? true,
              onChanged: widget.store == null
                  ? null
                  : (v) => _set((st) => st.settings.showHolidays = v),
            ),
          ],
        ),
        _Line(
          children: [
            Icon(Icons.beach_access_outlined, size: 18, color: c.muted),
            Expanded(child: Text(S.restOnHolidays.t)),
            Switch(
              key: const Key('holiday-rest'),
              value: widget.store?.settings.restOnHolidays ?? false,
              onChanged: widget.store == null
                  ? null
                  : (v) => _set((st) => st.settings.restOnHolidays = v),
            ),
          ],
        ),
      ],
    );
    final workLines = _Group(
      icon: Icons.view_timeline_outlined,
      title: S.myPlan.t,
      children: [
        // Lanes are added and named in the work tab's header now.
        _Field(
          icon: Icons.wb_twilight_outlined,
          label: S.dayStart.t,
          child: _FillRow(
            children: [
              for (final m in const [0, 240, 360])
                SegmentButton(
                  label: '${m ~/ 60}:00',
                  selected: dayStart == m,
                  onTap: () => _set((st) => st.settings.dayStartMinutes = m),
                ),
            ],
          ),
        ),
        // A day's goal (유저 2026-11-30): a line on the work-time card;
        // none draws none. A few usual lengths, then half an hour at a
        // time either way.
        _Field(
          icon: Icons.flag_outlined,
          label: goal == null
              ? S.dailyGoal.t
              : '${S.dailyGoal.t}  ${formatWorked(Duration(minutes: goal))}',
          child: _FillRow(
            children: [
              SegmentButton(
                key: const Key('goal-none'),
                label: '—',
                selected: goal == null,
                onTap: () => _set((st) => st.settings.dailyGoalMinutes = null),
              ),
              for (final h in const [4, 6, 8, 10])
                SegmentButton(
                  key: Key('goal-$h'),
                  label: '$h',
                  selected: goal == h * 60,
                  onTap: () =>
                      _set((st) => st.settings.dailyGoalMinutes = h * 60),
                ),
              for (final (key, icon, step) in const [
                ('goal-less', Icons.remove, -30),
                ('goal-more', Icons.add, 30),
              ])
                SegmentButton(
                  key: Key(key),
                  label: '',
                  icon: icon,
                  selected: false,
                  onTap: () => _set((st) {
                    final next = (goal ?? 0) + step;
                    st.settings.dailyGoalMinutes = next < 30
                        ? null
                        : (next > 1440 ? 1440 : next);
                  }),
                ),
            ],
          ),
        ),
        _Line(
          children: [
            Icon(Icons.timer_outlined, size: 18, color: c.muted),
            Expanded(child: Text(S.timerAuto.t)),
            Switch(
              key: const Key('timer-auto-start'),
              value: widget.store?.settings.timerAutoStart ?? false,
              onChanged: widget.store == null
                  ? null
                  : (v) => _set((st) => st.settings.timerAutoStart = v),
            ),
          ],
        ),
        if (widget.paces.isNotEmpty)
          _Field(
            icon: Icons.speed_outlined,
            label: S.usualPace.t,
            child: Column(
              spacing: 6,
              children: [
                for (final p in widget.paces.values)
                  _Line(
                    children: [
                      Expanded(
                        child: FitText(
                          stageText(p.stageName),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text.rich(
                        TextSpan(
                          text: '${_one(p.overall.perDay)} · ${S.recent.t} ',
                          style: TextStyle(color: c.muted),
                          children: [
                            TextSpan(
                              text: _one(p.recent.perDay),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: DefaultTextStyle.of(context).style.color,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
    final notation = _notation(context);
    final pay = _Group(
      icon: Icons.payments_outlined,
      title: S.rate.t,
      children: [
        _Field(
          icon: Icons.exposure_outlined,
          label: S.rounding.t,
          child: _FillRow(
            children: [
              for (final (r, l) in [
                (SecondsRounding.nearest, S.rNearest.t),
                (SecondsRounding.up, S.rUp.t),
                (SecondsRounding.down, S.rDown.t),
                (SecondsRounding.exact, S.rExact.t),
              ])
                SegmentButton(
                  label: l,
                  selected: rounding == r,
                  onTap: () => _set((st) => st.settings.secondsRounding = r),
                ),
            ],
          ),
        ),
        _Field(
          icon: Icons.task_alt,
          label: S.monthHanded.t,
          child: Column(
            spacing: 6,
            children: [
              for (final e in _totals.entries)
                _Line(
                  children: [
                    Text(
                      formatMoney(e.key, e.value.total),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (e.value.unpriced > 0)
                      Flexible(
                        child: FitText(
                          S.unpriced.f({'n': e.value.unpriced}),
                          style: TextStyle(color: c.muted),
                        ),
                      ),
                  ],
                ),
              if (_totals.isEmpty)
                _Line(
                  children: [Text('—', style: TextStyle(color: c.muted))],
                ),
            ],
          ),
        ),
      ],
    );
    // The app's keys (undo, redo, the file menu): this device's,
    // editable; on a device with no keyboard the group shows and does no
    // harm.
    final keys = _Group(
      icon: Icons.keyboard_outlined,
      title: S.shortcuts.t,
      children: [
        for (final (action, label) in [
          (ShortcutAction.undo, S.undo.t),
          (ShortcutAction.redo, S.redo.t),
          (ShortcutAction.fileNew, S.fileNew.t),
          (ShortcutAction.fileOpen, S.fileOpen.t),
          (ShortcutAction.fileSave, S.fileSave.t),
          (ShortcutAction.fileSaveAs, S.fileSaveAs.t),
        ])
          _ShortcutRow(action: action, label: label),
      ],
    );
    // 공정 (유저 2026-12-01): the stages I take on, a role each — edited
    // with the one device the presets use ([StageSets]).
    final stages = _Group(
      icon: Icons.account_tree_outlined,
      title: S.stage.t,
      children: [
        StageSets(
          key: const Key('stage-presets'),
          id: 'presets',
          title: S.presetLists.t,
          sets: [
            for (final p in _presets)
              (
                id: p.id,
                name: presetText(p.name, p.seedKey),
                stages: p.stages,
                isDefault: p.isDefault,
              ),
          ],
          writes: widget.store == null
              ? null
              : StageSetWrites(
                  create: (name) => _set((s) => s.createPreset(name, const [])),
                  rename: (id, name) => _set((s) => s.renamePreset(id, name)),
                  setStages: (id, stages) =>
                      _set((s) => s.setPresetStages(id, stages)),
                  delete: (id) => _set((s) => s.deletePreset(id)),
                  makeDefault: (id) => _set((s) => s.setDefaultPreset(id)),
                  onUndo: widget.onUndo,
                ),
        ),
        StageSets(
          key: const Key('stage-roles'),
          id: 'roles',
          title: S.myStages.t,
          sets: [
            for (final r in widget.roles)
              (id: r.id, name: roleText(r), stages: r.stages, isDefault: false),
          ],
          writes: widget.store == null
              ? null
              : StageSetWrites(
                  create: (name) => _set((s) => s.createRole(name, const [])),
                  rename: (id, name) => _set((s) => s.renameRole(id, name)),
                  setStages: (id, stages) =>
                      _set((s) => s.setRoleStages(id, stages)),
                  delete: (id) => _set((s) => s.deleteRole(id)),
                  reorder: (ids) => _set((s) => s.reorderRoles(ids)),
                  onUndo: widget.onUndo,
                ),
        ),
      ],
    );
    final groups = [display, restDays, workLines, stages, notation, pay, keys];
    return ColoredBox(
      color: c.panel,
      child: OwnScroll(
        builder: (controller) => Scrollbar(
          controller: controller,
          child: LayoutBuilder(
            builder: (context, box) {
              const gap = 16.0;
              // One column on every screen (유저 2026-11-29).
              final colWidth = (box.maxWidth - 36).clamp(0.0, 560.0);
              Widget column(List<Widget> gs) => SizedBox(
                width: colWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: gap,
                  children: gs,
                ),
              );
              return SingleChildScrollView(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: column(groups),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// 표기: how cut and episode numbers are written, one style each for
  /// the whole document, with a one-line preview.
  Widget _notation(BuildContext context) {
    final c = AppColors.of(context);
    final st = widget.store?.settings;
    final cut = st?.cutStyle ?? defaultCutStyle;
    final ep = st?.episodeStyle ?? defaultEpisodeStyle;
    Widget row(
      String key,
      String label,
      IconData icon,
      NumberStyle style,
      String usual,
      void Function(SettingsStore s, NumberStyle v) save,
    ) {
      final custom = style.prefix != usual && style.prefix.isNotEmpty;
      return _Field(
        icon: icon,
        label: label,
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              flex: 3,
              child: _FillRow(
                children: [
                  SegmentButton(
                    key: Key('$key-prefix-usual'),
                    label: usual,
                    selected: style.prefix == usual,
                    onTap: () => _set(
                      (s) => save(s.settings, (
                        prefix: usual,
                        digits: style.digits,
                      )),
                    ),
                  ),
                  SegmentButton(
                    key: Key('$key-prefix-none'),
                    label: S.prefixNone.t,
                    selected: style.prefix.isEmpty,
                    onTap: () => _set(
                      (s) =>
                          save(s.settings, (prefix: '', digits: style.digits)),
                    ),
                  ),
                  SegmentButton(
                    key: Key('$key-prefix-custom'),
                    icon: Icons.edit_outlined,
                    label: custom ? style.prefix : '',
                    tooltip: S.prefixCustom.t,
                    selected: custom,
                    onTap: () async {
                      final p = await askName(
                        context,
                        title: '$label · ${S.prefixCustom.t}',
                        initial: custom ? style.prefix : '',
                      );
                      if (p == null) return;
                      _set(
                        (s) => save(s.settings, (
                          prefix: p.trim(),
                          digits: style.digits,
                        )),
                      );
                    },
                  ),
                ],
              ),
            ),
            DigitsField(
              key: Key('$key-digits'),
              fieldKey: Key('$key-digits-field'),
              value: style.digits,
              onSave: (d) => _set(
                (s) => save(s.settings, (prefix: style.prefix, digits: d)),
              ),
            ),
          ],
        ),
      );
    }

    // Numbers v20 could not make values of (two of one episode came to
    // the same value): a small warning, its count in the tooltip — to
    // tidy up later; no list here.
    final clashes = st?.numberClashes.length ?? 0;
    return _Group(
      icon: Icons.tag,
      title: S.notation.t,
      trailing: clashes == 0
          ? null
          : Tooltip(
              key: const Key('number-clashes'),
              message: S.numberClashes.f({'n': clashes}),
              child: Icon(
                Icons.warning_amber_rounded,
                size: 18,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
      children: [
        row(
          'cut',
          S.cutNotation.t,
          Icons.movie_outlined,
          cut,
          'C',
          (s, v) => s.cutStyle = v,
        ),
        row(
          'episode',
          S.episodeNotation.t,
          Icons.tv_outlined,
          ep,
          '#',
          (s, v) => s.episodeStyle = v,
        ),
        Text(
          '${formatCutNumber(1, cut)} · ${formatEpisodeNumber(7, ep)}',
          key: const Key('notation-preview'),
          style: TextStyle(color: c.muted),
        ),
      ],
    );
  }

  static String _langLabel(LanguageChoice l) => switch (l) {
    LanguageChoice.device => '',
    LanguageChoice.en => 'EN',
    LanguageChoice.ja => '日本',
    LanguageChoice.ko => '한국',
    LanguageChoice.fr => 'FR',
    LanguageChoice.zhHans => '中文',
  };

  static String _one(double? v) => v == null
      ? '—'
      : (v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1));
}

/// A settings card: an icon and a title, then its rows.
class _Group extends StatelessWidget {
  const _Group({
    required this.icon,
    required this.title,
    required this.children,
    this.trailing,
  });

  /// After the title (a warning).
  final Widget? trailing;
  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Panel(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 8,
            children: [
              Icon(icon, size: 20, color: accent),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              ?trailing,
            ],
          ),
          ...children,
        ],
      ),
    );
  }
}

/// One action's keys: what they are now; a tap waits for the next key
/// combination and keeps it (Esc cancels); ↺ goes back to the default.
class _ShortcutRow extends StatefulWidget {
  const _ShortcutRow({required this.action, required this.label});

  final String action;
  final String label;

  @override
  State<_ShortcutRow> createState() => _ShortcutRowState();
}

class _ShortcutRowState extends State<_ShortcutRow> {
  bool _waiting = false;
  final _focus = FocusNode();

  @override
  void dispose() {
    _wait(false);
    _focus.dispose();
    super.dispose();
  }

  /// Waiting for keys or not; [keyChooser] tells the app's keys.
  void _wait(bool on) {
    _waiting = on;
    if (on) {
      keyChooser = _focus;
    } else if (keyChooser == _focus) {
      keyChooser = null;
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (!_waiting || e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      setState(() => _wait(false));
      return KeyEventResult.handled;
    }
    final keys = keysOf(e.logicalKey);
    if (keys == null) return KeyEventResult.handled; // a modifier: wait on
    saveShortcut(widget.action, [keys]);
    setState(() => _wait(false));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ValueListenableBuilder<Map<String, List<String>>>(
      valueListenable: shortcutKeys,
      builder: (context, all, _) => Row(
        spacing: 8,
        children: [
          Expanded(child: Text(widget.label)),
          Flexible(
            flex: 2,
            child: Focus(
              focusNode: _focus,
              onKeyEvent: _onKey,
              child: OutlinedButton(
                key: Key('keys-${widget.action}'),
                onPressed: () {
                  setState(() => _wait(true));
                  _focus.requestFocus();
                },
                child: Text(
                  _waiting
                      ? S.pressKeys.t
                      : (all[widget.action] ?? const []).join(' / '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _waiting ? c.muted : null),
                ),
              ),
            ),
          ),
          _IconAction(
            icon: Icons.restart_alt,
            tooltip: S.keysDefault.t,
            onTap: () => saveShortcut(widget.action, null),
          ),
        ],
      ),
    );
  }
}

/// A small icon and label above a control.
class _Field extends StatelessWidget {
  const _Field({required this.icon, required this.label, required this.child});

  final IconData icon;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 5,
      children: [
        Row(
          spacing: 6,
          children: [
            Icon(icon, size: 15, color: c.muted),
            Expanded(
              child: FitText(
                label,
                style: TextStyle(fontSize: 12, color: c.muted),
              ),
            ),
          ],
        ),
        child,
      ],
    );
  }
}

/// An icon button with a tooltip, sized for a [_Line].
class _IconAction extends StatelessWidget {
  const _IconAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onTap,
    icon: Icon(icon, size: 18),
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints.tightFor(width: 32, height: 32),
    padding: EdgeInsets.zero,
  );
}

/// Segment buttons sharing the row's width evenly.
class _FillRow extends StatelessWidget {
  const _FillRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: 36,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) VerticalDivider(width: 1, color: c.line),
                Expanded(child: children[i]),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One boxed line in a section.
class _Line extends StatelessWidget {
  const _Line({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.panel,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(spacing: 12, children: children),
      ),
    );
  }
}

/// How many digits a number is written with, typed into a pill like the
/// register's cut fields (1–6); anything else goes back to [value] when
/// the field is left.
class DigitsField extends StatefulWidget {
  const DigitsField({
    super.key,
    required this.fieldKey,
    required this.value,
    required this.onSave,
  });

  final Key fieldKey;
  final int value;
  final ValueChanged<int> onSave;

  static const lowest = 1;
  static const highest = 6;

  @override
  State<DigitsField> createState() => _DigitsFieldState();
}

class _DigitsFieldState extends State<DigitsField> {
  late final _text = TextEditingController(text: '${widget.value}');
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(DigitsField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _text.text != '${widget.value}') {
      _text.text = '${widget.value}';
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    final n = int.tryParse(_text.text.trim());
    if (n == null || n < DigitsField.lowest || n > DigitsField.highest) {
      _text.text = '${widget.value}';
      return;
    }
    if (n != widget.value) widget.onSave(n);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return CutToolPill(
      icon: Icons.pin_outlined,
      children: [
        PillField(
          fieldKey: widget.fieldKey,
          controller: _text,
          focus: _focus,
          width: 20,
          maxLength: 1,
          onSubmit: _commit,
        ),
        Padding(
          padding: const EdgeInsets.only(right: 10),
          child: Text(
            S.digitsN.f({'n': ''}).trim(),
            style: TextStyle(color: c.muted),
          ),
        ),
      ],
    );
  }
}
