import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle;

import 'models.dart';

/// Loads the bundled dataset, parsing off the UI thread (a few MB of JSON).
Future<PlayerDatabase> loadDatabase() async {
  final raw = await rootBundle.loadString('assets/data/players.json');
  return compute(PlayerDatabase.parse, raw);
}
