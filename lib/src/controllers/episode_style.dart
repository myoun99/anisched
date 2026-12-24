import 'package:flutter/foundation.dart';

import '../models/number_style.dart';

/// The document's episode style (#·2 by default), kept current by the
/// `CatalogueController`; the views' words read it.
final episodeStyle = ValueNotifier<NumberStyle>(defaultEpisodeStyle);
