// End-to-end smoke test for the multiplayer server. Covers the match rules
// (streak scoring, lives, game over) and the room lifecycle (seat tokens,
// drop/reconnect, rejoin rejection). Run with the server up:
//
//     dart --enable-asserts tool/mp_smoke_test.dart
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:football_quiz/game.dart';
import 'package:football_quiz/models.dart';

const url = 'ws://localhost:8790';

/// Buffers every message so nothing is lost between awaits.
class Client {
  final WebSocket socket;
  final _queue = <Map<String, dynamic>>[];

  Client(this.socket) {
    socket.listen((raw) =>
        _queue.add(jsonDecode(raw as String) as Map<String, dynamic>));
  }

  static Future<Client> connect() async => Client(await WebSocket.connect(url));

  void send(Map<String, dynamic> msg) => socket.add(jsonEncode(msg));

  Future<Map<String, dynamic>> next(String type,
      {Duration timeout = const Duration(seconds: 30)}) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final i = _queue.indexWhere((m) => m['type'] == type);
      if (i >= 0) return _queue.removeAt(i);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    throw StateError(
        'timed out waiting for "$type"; saw ${_queue.map((m) => m['type']).toList()}');
  }

  bool has(String type) => _queue.any((m) => m['type'] == type);
}

late PlayerDatabase db;

/// The correct answers and one guaranteed-wrong player for a club pair.
({List<Player> commons, Player wrong}) forPair(String a, String b) {
  final ca = db.clubsById.values.firstWhere((c) => c.name == a);
  final cb = db.clubsById.values.firstWhere((c) => c.name == b);
  assert(ca.country == 'England' && cb.country == 'England',
      'country filter violated: ${ca.country}/${cb.country}');
  final commons = db.commonPlayers(ca, cb);
  assert(commons.length >= 8, 'famous pair with only ${commons.length} commons');
  return (
    commons: commons,
    wrong: db.players.firstWhere((p) => !p.playedForBoth(ca, cb)),
  );
}

void main() async {
  db = PlayerDatabase.parse(
      File('assets/data/players.json').readAsStringSync());

  final a = await Client.connect();
  final b = await Client.connect();

  // ---------------------------------------------------------------- lobby
  a.send({
    'type': 'create',
    'difficulty': 'famous',
    'country': 'England',
    'name': 'Namiq',
  });
  final created = await a.next('created');
  final code = created['code'] as String;
  final tokenA = created['token'] as String;
  final expiresAt = created['expiresAt'] as int;
  assert(tokenA.length == 16, 'expected a seat token, got "$tokenA"');
  final ttl = expiresAt - DateTime.now().millisecondsSinceEpoch;
  assert(ttl > lobbyTtlMs - 5000 && ttl <= lobbyTtlMs,
      'lobby ttl looks wrong: ${ttl}ms');
  print('room $code created, token issued, expires in ${ttl ~/ 1000}s');

  b.send({'type': 'join', 'code': code, 'name': 'Rival'});
  final joined = await b.next('joined');
  final tokenB = joined['token'] as String;
  assert(tokenB.isNotEmpty && tokenB != tokenA, 'seats must differ');

  // -------------------------------------------------------------- round 1
  var start = await a.next('start');
  assert((start['names'] as List).cast<String>().join(',') == 'Namiq,Rival',
      'names wrong: ${start['names']}');
  var round = forPair(start['clubA'] as String, start['clubB'] as String);
  a.send({'type': 'answer', 'playerId': round.commons.first.id});
  b.send({'type': 'answer', 'playerId': round.wrong.id});

  var result = await a.next('result');
  assert((result['scores'] as List).cast<int>()[0] == 10, 'score: ${result['scores']}');
  assert((result['lives'] as List).cast<int>()[1] == startingLives - 1);
  assert(result['reveal'] != null, 'reveal missing on failed round');
  assert(result['gameOver'] == false);
  print('round 1 ok: scores=${result['scores']} lives=${result['lives']}');

  // ------------------------------------------------- drop and reconnect
  await b.socket.close();
  final dropped = await a.next('opponentDropped');
  assert(dropped['graceMs'] == reconnectGraceMs,
      'grace window not advertised: ${dropped['graceMs']}');
  print('seat 1 dropped; host notified with ${dropped['graceMs']}ms grace');

  final b2 = await Client.connect();
  b2.send({'type': 'rejoin', 'code': code, 'token': tokenB});
  final state = await b2.next('state');
  assert((state['scores'] as List).cast<int>()[0] == 10,
      'state lost the score: ${state['scores']}');
  assert((state['lives'] as List).cast<int>()[1] == startingLives - 1,
      'state lost lives: ${state['lives']}');
  assert(state['round'] as int >= 1);
  assert(state['waiting'] == false);
  await a.next('opponentBack');
  print('seat 1 resumed at round ${state['round']} with state intact');

  // A stale or wrong token must not take over a seat.
  final intruder = await Client.connect();
  intruder.send({'type': 'rejoin', 'code': code, 'token': 'deadbeefdeadbeef'});
  final refused = await intruder.next('rejoinFailed');
  print('bad token refused: ${refused['message']}');
  intruder.send({'type': 'rejoin', 'code': code, 'token': tokenB});
  final taken = await intruder.next('rejoinFailed');
  assert((taken['message'] as String).contains('already active'),
      'an active seat must not be hijacked: ${taken['message']}');
  print('active seat protected: ${taken['message']}');
  await intruder.socket.close();

  // A second joiner must be turned away.
  final third = await Client.connect();
  third.send({'type': 'join', 'code': code, 'name': 'Gatecrasher'});
  final full = await third.next('error');
  assert((full['message'] as String).contains('full'), full['message'] as String);
  print('third player rejected: ${full['message']}');
  await third.socket.close();

  // ------------------------------------------- play out the remaining lives
  while (true) {
    start = await b2.next('start');
    round = forPair(start['clubA'] as String, start['clubB'] as String);
    a.send({'type': 'answer', 'playerId': round.commons.first.id});
    b2.send({'type': 'answer', 'playerId': round.wrong.id});
    result = await a.next('result');
    if (result['gameOver'] as bool) {
      final lives = (result['lives'] as List).cast<int>();
      final scores = (result['scores'] as List).cast<int>();
      assert(lives[1] == 0, 'game over with lives left: $lives');
      assert(scores[0] == 36, 'streak scoring wrong: $scores');
      print('game over: scores=$scores lives=$lives');
      break;
    }
  }

  // Rejoining a finished match is refused rather than resurrecting it.
  final late = await Client.connect();
  late.send({'type': 'rejoin', 'code': code, 'token': tokenA});
  final ended = await late.next('rejoinFailed');
  assert((ended['message'] as String).contains('ended'),
      ended['message'] as String);
  print('rejoin after full time refused: ${ended['message']}');
  await late.socket.close();

  await a.socket.close();
  await b2.socket.close();
  print('ALL MULTIPLAYER CHECKS PASSED');
  exit(0);
}
