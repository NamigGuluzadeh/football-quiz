import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import 'models.dart';
import 'server_config.dart';

const _fetchTimeout = Duration(seconds: 8);

/// Version of the dataset in use: the server's content hash, or null when
/// the bundled copy was used. Compared against the version the multiplayer
/// server reports so stale clients can be told to reload.
String? loadedDataVersion;

/// True when the player data came from the bundled asset because the server
/// could not be reached.
bool usingBundledData = false;

/// Loads player data, preferring the server so careers can be refreshed
/// without shipping a new build, and falling back to the bundled copy so
/// the solo and pass-and-play modes work even when the server is down.
Future<PlayerDatabase> loadDatabase() async {
  try {
    final res = await http
        .get(Uri.parse('${httpBaseUrl()}/players.json'))
        .timeout(_fetchTimeout);
    if (res.statusCode == 200 && res.body.isNotEmpty) {
      loadedDataVersion = res.headers['etag']?.replaceAll('"', '');
      usingBundledData = false;
      return compute(PlayerDatabase.parse, res.body);
    }
    debugPrint('players.json returned ${res.statusCode}; using bundled data');
  } catch (e) {
    debugPrint('could not fetch players.json ($e); using bundled data');
  }

  loadedDataVersion = null;
  usingBundledData = true;
  return loadBundledDatabase();
}

/// The copy shipped with the build. Used as the offline fallback, and by
/// tests so they do not depend on a running server.
Future<PlayerDatabase> loadBundledDatabase() async {
  final raw = await rootBundle.loadString('assets/data/players.json');
  return compute(PlayerDatabase.parse, raw);
}
