// The example document as the site's pictures and films show it, and the
// site's language folders.
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/ui/palette.dart';
import 'package:anisched/src/ui/text/strings.dart';

import 'capture_test.dart' show prepareClients, prepareSpans;

/// The works in their own colours and with their clients, as a user's
/// document reads.
void dressed(CatalogueStore store) {
  // Two events in the screen's language (set before the document is
  // prepared): a recording session and a meeting.
  prepareClients(
    store,
    events: switch (appLang.value) {
      Lang.en => ['Dubbing', 'Meeting'],
      Lang.ja => ['アフレコ', '打ち合わせ'],
      Lang.ko => ['더빙', '회의'],
      Lang.fr => ['Doublage', 'Réunion'],
      Lang.zhHans => ['配音', '会议'],
    },
  );
  final works = store.works();
  store
    ..setWorkColor(works[0].id, colorPresets[7].toARGB32())
    ..setWorkColor(works[1].id, colorPresets[1].toARGB32());
}

/// The work plan with its periods (two rounds on a card) and room for
/// them: lines enough, placed afresh, so at most one bar overflows
/// (「겹치면 넘침」 shown once, not a wall of red rows).
void planned(CatalogueStore store) {
  dressed(store);
  prepareSpans(store);
  store
    ..settings.parallelLanes = 5
    ..clearLanePins();
}

/// The site's language folders, in its order.
const langs = {
  Lang.ja: 'ja',
  Lang.ko: 'ko',
  Lang.en: 'en',
  Lang.fr: 'fr',
  Lang.zhHans: 'zhHans',
};
