// Football Quiz multiplayer server.
//
// Server-authoritative rooms over plain WebSockets: clients create or join
// a room by code, both receive the same club pair, answer privately within
// the timer, and the server validates and scores. Design rules: 3 lives
// each, +10 + 2 x streak per correct answer; the match ends when either
// player runs out of lives. Run from the project root:
//
//     dart server/server.dart [port]
//
// Room lifecycle:
//  * every socket gets ping/pong keepalive so dead connections are noticed
//    instead of lingering, and proxies don't reap idle ones;
//  * a room waiting for an opponent expires after [lobbyTtl];
//  * a dropped player keeps their seat for [reconnectGrace] and can resume
//    with the seat token issued on create/join. The round deadline keeps
//    running while they are away, so dropping out cannot stall the match.
//
// lib/models.dart and lib/game.dart must stay free of Flutter imports so
// this compiles with the plain Dart SDK.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:football_quiz/game.dart';
import 'package:football_quiz/models.dart';

const answerGrace = Duration(seconds: 1);
const nextRoundDelay = Duration(milliseconds: 2500);
const lobbyTtl = Duration(milliseconds: lobbyTtlMs);
const reconnectGrace = Duration(milliseconds: reconnectGraceMs);
const keepalive = Duration(seconds: 30);

late PlayerDatabase db;

/// The dataset is served to clients so player careers can be refreshed
/// without rebuilding the app. Held gzipped in memory (~0.8 MB).
late List<int> datasetRaw;
late List<int> datasetGzip;
late String datasetVersion;

final rooms = <String, Room>{};
final rng = Random();
final secureRng = Random.secure();

/// FNV-1a over the dataset bytes: a content-derived version, so a checkout
/// or redeploy that does not change the data does not change the version.
String contentVersion(List<int> bytes) {
  var h = 0x811c9dc5;
  for (final b in bytes) {
    h ^= b;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

String newToken() => List.generate(
    16, (_) => secureRng.nextInt(16).toRadixString(16)).join();

void main(List<String> args) async {
  final port = args.isNotEmpty ? int.parse(args[0]) : 8790;
  datasetRaw = File('assets/data/players.json').readAsBytesSync();
  db = PlayerDatabase.parse(utf8.decode(datasetRaw));
  datasetGzip = gzip.encode(datasetRaw);
  datasetVersion = contentVersion(datasetRaw);
  stdout.writeln('dataset $datasetVersion: ${db.players.length} players, '
      '${db.clubsById.length} clubs '
      '(${(datasetGzip.length / 1e6).toStringAsFixed(1)} MB gzipped)');

  final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
  stdout.writeln('football-quiz server listening on port $port');
  await for (final request in server) {
    if (WebSocketTransformer.isUpgradeRequest(request)) {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.pingInterval = keepalive;
      Session(socket);
    } else {
      handleHttp(request);
    }
  }
}

/// Static endpoints alongside the WebSocket: the app downloads its player
/// data from here, so refreshing the data does not need an app release.
/// CORS is open because the web build is served from a different origin.
void handleHttp(HttpRequest request) {
  final res = request.response;
  res.headers
    ..set('Access-Control-Allow-Origin', '*')
    ..set('Access-Control-Allow-Headers', 'if-none-match')
    ..set('Access-Control-Expose-Headers', 'etag');

  if (request.method == 'OPTIONS') {
    res
      ..statusCode = HttpStatus.noContent
      ..close();
    return;
  }

  switch (request.uri.path) {
    case '/players.json':
      _servePlayers(request, res);
    case '/version':
      res
        ..headers.contentType = ContentType.json
        ..headers.set('Cache-Control', 'no-cache')
        ..write(jsonEncode({
          'version': datasetVersion,
          'players': db.players.length,
          'clubs': db.clubsById.length,
        }))
        ..close();
    case '/':
      res
        ..write('football-quiz server (dataset $datasetVersion)')
        ..close();
    default:
      res
        ..statusCode = HttpStatus.notFound
        ..write('not found')
        ..close();
  }
}

void _servePlayers(HttpRequest request, HttpResponse res) {
  final etag = '"$datasetVersion"';
  res.headers.set('ETag', etag);
  // Revalidate every hour; unchanged data then costs a 304, not 3.7 MB.
  res.headers.set('Cache-Control', 'public, max-age=3600');

  if (request.headers.value('if-none-match') == etag) {
    res
      ..statusCode = HttpStatus.notModified
      ..close();
    return;
  }

  final acceptsGzip = (request.headers.value('accept-encoding') ?? '')
      .toLowerCase()
      .contains('gzip');
  stdout.writeln('served players.json ($datasetVersion) to '
      '${request.connectionInfo?.remoteAddress.address ?? "?"}');
  res.headers.contentType = ContentType.json;
  if (acceptsGzip) {
    res.headers.set('Content-Encoding', 'gzip');
    res.add(datasetGzip);
  } else {
    res.add(datasetRaw);
  }
  res.close();
}

class Session {
  final WebSocket socket;
  Room? room;
  int seat = -1;
  String name = 'Player';

  Session(this.socket) {
    socket.listen(_onMessage,
        onDone: _onDisconnect, onError: (_) => _onDisconnect());
  }

  void send(Map<String, dynamic> msg) {
    if (socket.readyState == WebSocket.open) socket.add(jsonEncode(msg));
  }

  void _onMessage(dynamic data) {
    final Map<String, dynamic> msg;
    try {
      msg = jsonDecode(data as String) as Map<String, dynamic>;
    } catch (_) {
      send({'type': 'error', 'message': 'invalid message'});
      return;
    }
    switch (msg['type']) {
      case 'create':
        _create(msg);
      case 'join':
        _join(msg);
      case 'rejoin':
        _rejoin(msg);
      case 'answer':
        room?.onAnswer(seat, msg['playerId'] as String?);
      default:
        send({'type': 'error', 'message': 'unknown message type'});
    }
  }

  void _create(Map<String, dynamic> msg) {
    if (room != null) return;
    name = (msg['name'] as String?)?.trim() ?? 'Player 1';
    final r = Room(
      difficulty: Difficulty.fromName(msg['difficulty'] as String?),
      country: msg['country'] as String?,
    );
    rooms[r.code] = r;
    room = r;
    seat = 0;
    r.attach(0, this);
    r.startLobbyTimer();
    send({
      'type': 'created',
      'code': r.code,
      'seat': 0,
      'token': r.tokens[0],
      'expiresAt': r.lobbyExpiresAt!.millisecondsSinceEpoch,
      'dataVersion': datasetVersion,
    });
    stdout.writeln('room ${r.code} created '
        '(${r.difficulty.name}, ${r.country ?? "all countries"})');
  }

  void _join(Map<String, dynamic> msg) {
    if (room != null) return;
    final code = (msg['code'] as String? ?? '').trim().toUpperCase();
    final r = rooms[code];
    if (r == null) {
      send({'type': 'error', 'message': 'Room $code not found'});
      return;
    }
    if (r.tokens[1] != null) {
      send({'type': 'error', 'message': 'Room $code is full'});
      return;
    }
    if (r.sessions[0] == null) {
      send({
        'type': 'error',
        'message': 'The host lost connection - try again in a moment',
      });
      return;
    }
    name = (msg['name'] as String?)?.trim() ?? 'Player 2';
    room = r;
    seat = 1;
    r.cancelLobbyTimer();
    r.attach(1, this);
    send({
      'type': 'joined',
      'code': code,
      'seat': 1,
      'token': r.tokens[1],
      'dataVersion': datasetVersion,
    });
    stdout.writeln('room $code: $name joined, starting');
    r.startRound();
  }

  /// Resume a seat after a dropped connection, proving ownership with the
  /// token issued at create/join.
  void _rejoin(Map<String, dynamic> msg) {
    if (room != null) return;
    final code = (msg['code'] as String? ?? '').trim().toUpperCase();
    final token = msg['token'] as String? ?? '';
    final r = rooms[code];
    if (r == null || r.matchOver) {
      send({'type': 'rejoinFailed', 'message': 'That match has ended'});
      return;
    }
    final wanted = r.tokens.indexOf(token);
    if (token.isEmpty || wanted < 0) {
      send({'type': 'rejoinFailed', 'message': 'Unknown seat'});
      return;
    }
    if (r.sessions[wanted] != null) {
      send({'type': 'rejoinFailed', 'message': 'That seat is already active'});
      return;
    }
    room = r;
    seat = wanted;
    name = r.names[wanted];
    r.reattach(wanted, this);
    stdout.writeln('room $code: seat $wanted reconnected');
  }

  void _onDisconnect() {
    room?.detach(seat);
  }
}

class Room {
  final String code;
  final Difficulty difficulty;
  final String? country;
  late final List<Club> pool;

  final sessions = <Session?>[null, null];
  final tokens = <String?>[null, null];
  final seatNames = <String>['Player 1', 'Player 2'];
  final scores = [0, 0];
  final lives = [startingLives, startingLives];
  final streaks = [0, 0];

  ClubPair? pair;
  int round = 0;
  bool roundActive = false;
  bool matchOver = false;
  bool closed = false;
  DateTime? lobbyExpiresAt;
  int _endsAt = 0;

  /// Per-seat attempt for the current round: unset, or (player, ok).
  final List<({Player player, bool ok})?> attempts = [null, null];
  final List<bool> answered = [false, false];

  Timer? _deadline;
  Timer? _nextRound;
  Timer? _lobbyTimer;
  final _graceTimers = <Timer?>[null, null];

  Room({required this.difficulty, required this.country}) : code = _newCode() {
    pool = buildClubPool(db, difficulty, country);
  }

  static String _newCode() {
    while (true) {
      final code = String.fromCharCodes(
          List.generate(4, (_) => 65 + rng.nextInt(26)));
      if (!rooms.containsKey(code)) return code;
    }
  }

  List<String> get names => seatNames;

  void broadcast(Map<String, dynamic> msg) {
    for (final s in sessions) {
      s?.send(msg);
    }
  }

  void attach(int seat, Session session) {
    sessions[seat] = session;
    tokens[seat] ??= newToken();
    seatNames[seat] = session.name;
  }

  void startLobbyTimer() {
    lobbyExpiresAt = DateTime.now().add(lobbyTtl);
    _lobbyTimer?.cancel();
    _lobbyTimer = Timer(lobbyTtl, () {
      if (round > 0) return;
      broadcast({'type': 'lobbyExpired'});
      close('lobby expired');
    });
  }

  void cancelLobbyTimer() {
    _lobbyTimer?.cancel();
    _lobbyTimer = null;
    lobbyExpiresAt = null;
  }

  /// A socket went away. Hold the seat briefly so a network blip or a
  /// sleeping phone does not end the match.
  void detach(int seat) {
    if (closed || seat < 0 || sessions[seat] == null) return;
    sessions[seat] = null;
    if (matchOver) {
      if (sessions.every((s) => s == null)) close('match finished');
      return;
    }
    sessions[1 - seat]?.send({
      'type': 'opponentDropped',
      'graceMs': reconnectGrace.inMilliseconds,
    });
    _graceTimers[seat]?.cancel();
    _graceTimers[seat] = Timer(reconnectGrace, () {
      if (sessions[seat] != null) return;
      sessions[1 - seat]?.send({'type': 'matchAbandoned'});
      close('seat $seat did not return');
    });
    stdout.writeln('room $code: seat $seat dropped, holding the seat');
  }

  void reattach(int seat, Session session) {
    _graceTimers[seat]?.cancel();
    _graceTimers[seat] = null;
    sessions[seat] = session;
    session.send(stateSnapshot(seat));
    sessions[1 - seat]?.send({'type': 'opponentBack'});
  }

  /// Everything a reconnecting client needs to redraw the live match.
  Map<String, dynamic> stateSnapshot(int seat) => {
        'type': 'state',
        'round': round,
        'clubA': pair?.a.name ?? '',
        'clubB': pair?.b.name ?? '',
        'endsAt': _endsAt,
        'scores': scores,
        'lives': lives,
        'names': names,
        'answered': answered[seat],
        'opponentAnswered': answered[1 - seat],
        'waiting': round == 0,
        'expiresAt': lobbyExpiresAt?.millisecondsSinceEpoch,
      };

  void startRound() {
    if (matchOver) return;
    round++;
    roundActive = true;
    attempts[0] = null;
    attempts[1] = null;
    answered[0] = false;
    answered[1] = false;
    pair = db.randomPair(rng,
        pool: pool, minCommon: difficulty.minCommonPlayers);
    _endsAt = DateTime.now()
        .add(const Duration(seconds: turnSeconds))
        .millisecondsSinceEpoch;
    broadcast({
      'type': 'start',
      'round': round,
      'clubA': pair!.a.name,
      'clubB': pair!.b.name,
      'endsAt': _endsAt,
      'scores': scores,
      'lives': lives,
      'names': names,
    });
    _deadline?.cancel();
    _deadline = Timer(const Duration(seconds: turnSeconds) + answerGrace,
        _resolveRound);
  }

  void onAnswer(int seat, String? playerId) {
    if (!roundActive || seat < 0 || answered[seat]) return;
    final player = playerId == null ? null : db.playersById[playerId];
    answered[seat] = true;
    if (player != null) {
      attempts[seat] =
          (player: player, ok: player.playedForBoth(pair!.a, pair!.b));
    }
    sessions[1 - seat]?.send({'type': 'opponentDone'});
    if (answered[0] && answered[1]) _resolveRound();
  }

  void _resolveRound() {
    if (!roundActive) return;
    roundActive = false;
    _deadline?.cancel();

    var anyFailed = false;
    for (var seat = 0; seat < 2; seat++) {
      final ok = attempts[seat]?.ok ?? false;
      if (ok) {
        scores[seat] += 10 + streaks[seat] * 2;
        streaks[seat]++;
      } else {
        lives[seat] = max(0, lives[seat] - 1);
        streaks[seat] = 0;
        anyFailed = true;
      }
    }
    matchOver = lives[0] <= 0 || lives[1] <= 0;

    Player? reveal;
    if (anyFailed) {
      for (final p in db.commonPlayers(pair!.a, pair!.b)) {
        final given = attempts.any((a) => a != null && a.player.id == p.id);
        if (given) continue;
        if (reveal == null || p.popularity > reveal.popularity) reveal = p;
      }
    }
    broadcast({
      'type': 'result',
      'answers': [
        for (final a in attempts)
          {'name': a?.player.name, 'ok': a?.ok ?? false},
      ],
      'reveal': reveal?.name,
      'scores': scores,
      'lives': lives,
      'gameOver': matchOver,
    });
    if (!matchOver) {
      _nextRound?.cancel();
      _nextRound = Timer(nextRoundDelay, () {
        // A seat may be mid-reconnect; the round starts anyway so the
        // match cannot be stalled by dropping out.
        if (tokens[0] != null && tokens[1] != null) startRound();
      });
    }
  }

  void close(String reason) {
    if (closed) return;
    closed = true;
    _deadline?.cancel();
    _nextRound?.cancel();
    _lobbyTimer?.cancel();
    for (final t in _graceTimers) {
      t?.cancel();
    }
    for (final s in sessions) {
      s?.socket.close();
    }
    rooms.remove(code);
    stdout.writeln('room $code closed ($reason)');
  }
}
