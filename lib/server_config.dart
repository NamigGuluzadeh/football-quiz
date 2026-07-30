const _serverPort = 8790;

/// Build-time override, for native builds and deployed servers:
///
///     flutter run --dart-define=SERVER=ws://192.168.1.20:8790
const _serverOverride = String.fromEnvironment('SERVER');

/// Players never have to think about the server. On web it lives on the
/// same host the app was loaded from, so opening the game from another
/// device via the computer's IP finds it automatically; native builds have
/// no page host to infer from and use the build-time override.
String serverUrl() {
  if (_serverOverride.isNotEmpty) return _serverOverride;
  final host = Uri.base.host;
  return 'ws://${host.isEmpty ? 'localhost' : host}:$_serverPort';
}
