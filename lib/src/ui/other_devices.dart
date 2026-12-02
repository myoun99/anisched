import 'dart:async';

import 'package:flutter/material.dart';

import '../models/document.dart';
import '../services/catalogue_reader.dart';
import 'format.dart';
import 'text/strings.dart';
import 'theme.dart';

/// A device as people know it: its own name where that means something,
/// else its platform (a phone's host name is 「localhost」).
String deviceText(DeviceRow d) {
  final name = d.name.trim();
  final platform = switch (d.platform) {
    'ios' => 'iOS',
    'android' => 'Android',
    'macos' => 'Mac',
    'windows' => 'Windows',
    'linux' => 'Linux',
    final p => p,
  };
  return name.isEmpty || name == 'localhost' ? platform : name;
}

/// The device's platform as an icon.
IconData deviceIcon(String platform) => switch (platform) {
  'ios' || 'android' => Icons.smartphone,
  'macos' || 'windows' || 'linux' => Icons.laptop,
  _ => Icons.devices_other,
};

/// The other devices the document is edited on (유저 2026-12-02), shown
/// small beside its name: the latest one's icon; hovered or pressed,
/// each as 「iPad · 5분 전」. Nothing when this is the only device.
class OtherDevices extends StatefulWidget {
  const OtherDevices({
    super.key,
    required this.reader,
    required this.self,
    required this.now,
    this.refresh = 0,
  });

  final CatalogueReader reader;

  /// This device's id: left out.
  final String self;
  final DateTime Function() now;

  /// Bumped when the document is read again.
  final int refresh;

  @override
  State<OtherDevices> createState() => _OtherDevicesState();
}

class _OtherDevicesState extends State<OtherDevices> {
  List<DeviceRow> _others = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  @override
  void didUpdateWidget(OtherDevices old) {
    super.didUpdateWidget(old);
    if (old.refresh != widget.refresh) unawaited(_read());
  }

  Future<void> _read() async {
    final all = await widget.reader.devices();
    if (!mounted) return;
    setState(
      () => _others = [
        for (final d in all)
          if (d.id != widget.self) d,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final others = _others;
    if (others.isEmpty) return const SizedBox.shrink();
    final now = widget.now();
    final lines = [
      for (final d in others)
        '${deviceText(d)} · ${agoText(d.editedAt ?? d.savedAt, now)}',
    ];
    return Tooltip(
      key: const Key('other-devices'),
      message: '${S.otherDevices.t}\n${lines.join('\n')}',
      triggerMode: TooltipTriggerMode.tap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Icon(
          deviceIcon(others.first.platform),
          size: 16,
          color: AppColors.of(context).muted,
        ),
      ),
    );
  }
}
