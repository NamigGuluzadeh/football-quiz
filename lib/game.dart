// Pure Dart - shared by the app and the multiplayer server.
import 'dart:math';

import 'models.dart';

const turnSeconds = 20;
const startingLives = 3;

/// Room lifecycle, shared by the app and the server so they cannot drift:
/// how long an unclaimed room code stays valid, and how long a dropped
/// player keeps their seat.
const lobbyTtlMs = 10 * 60 * 1000;
const reconnectGraceMs = 45 * 1000;

enum Difficulty {
  famous('Famous', 50, 8),
  mixed('Mixed', 0, 3),
  obscure('Obscure', 0, 2);

  const Difficulty(this.label, this.topClubCount, this.minCommonPlayers);

  final String label;

  /// >0 restricts the pool to the N most famous clubs.
  final int topClubCount;
  final int minCommonPlayers;

  static Difficulty fromName(String? name) => Difficulty.values
      .firstWhere((d) => d.name == name, orElse: () => Difficulty.mixed);
}

/// Country filters offered on the home screen, one per imported league.
const countryOptions = [
  'England',
  'Spain',
  'Italy',
  'Germany',
  'France',
  'Netherlands',
  'Turkey',
];

/// The clubs a game draws its pairs from. Famous and Obscure are exact
/// complements: whatever Famous includes, Obscure excludes.
List<Club> buildClubPool(PlayerDatabase db, Difficulty diff, String? country) {
  var pool = switch (diff) {
    Difficulty.famous => db.topClubs(Difficulty.famous.topClubCount),
    Difficulty.mixed => db.clubsById.values.toList(),
    Difficulty.obscure => () {
        final famous = db
            .topClubs(Difficulty.famous.topClubCount)
            .map((c) => c.id)
            .toSet();
        return db.clubsById.values
            .where((c) => !famous.contains(c.id))
            .toList();
      }(),
  };
  if (country != null) {
    pool = pool.where((c) => c.country == country).toList();
  }
  return pool;
}

enum AnswerResult { correct, wrongPlayer, alreadyUsed }

/// One row of the "players you named" log on the results screen.
class RoundLog {
  final String pair;
  final String answer;
  final bool correct;

  const RoundLog(
      {required this.pair, required this.answer, required this.correct});
}

/// Solo Rush: endless rounds, 3 lives. Correct answers score
/// 10 + 2 x current streak; a miss or timeout costs a life and the streak.
class SoloGame {
  final PlayerDatabase db;
  final Difficulty difficulty;
  final String? country;
  final Random _rng;
  late final List<Club> _pool;

  late ClubPair pair;
  final Set<String> usedPlayerIds = {};
  final List<RoundLog> log = [];

  int score = 0;
  int streak = 0;
  int bestStreak = 0;
  int lives = startingLives;
  int roundsPlayed = 0;
  int correctCount = 0;

  SoloGame(this.db,
      {this.difficulty = Difficulty.mixed, this.country, Random? rng})
      : _rng = rng ?? Random() {
    _pool = buildClubPool(db, difficulty, country);
    pair = _nextPair();
  }

  bool get gameOver => lives <= 0;
  int get accuracy =>
      roundsPlayed > 0 ? ((correctCount / roundsPlayed) * 100).round() : 0;

  ClubPair _nextPair() =>
      db.randomPair(_rng, pool: _pool, minCommon: difficulty.minCommonPlayers);

  String get _pairLabel => '${pair.a.name} × ${pair.b.name}';

  AnswerResult submit(Player player) {
    assert(!gameOver);
    if (usedPlayerIds.contains(player.id)) return AnswerResult.alreadyUsed;
    roundsPlayed++;
    if (player.playedForBoth(pair.a, pair.b)) {
      usedPlayerIds.add(player.id);
      log.add(RoundLog(pair: _pairLabel, answer: player.name, correct: true));
      score += 10 + streak * 2;
      streak++;
      if (streak > bestStreak) bestStreak = streak;
      correctCount++;
      pair = _nextPair();
      return AnswerResult.correct;
    }
    log.add(RoundLog(pair: _pairLabel, answer: player.name, correct: false));
    _miss();
    return AnswerResult.wrongPlayer;
  }

  void timeout() {
    assert(!gameOver);
    roundsPlayed++;
    log.add(RoundLog(pair: _pairLabel, answer: 'No answer', correct: false));
    _miss();
  }

  void _miss() {
    lives--;
    streak = 0;
    if (!gameOver) pair = _nextPair();
  }

  /// The most famous correct answer for the current pair - shown after a
  /// miss so the player learns what they could have said.
  Player? revealAnswer(ClubPair p) {
    Player? best;
    for (final player in db.commonPlayers(p.a, p.b)) {
      if (usedPlayerIds.contains(player.id)) continue;
      if (best == null || player.popularity > best.popularity) best = player;
    }
    return best;
  }
}

/// Pass & Play: two players, one phone, alternating turns. Each has 3
/// lives, +10 per correct answer; a player out of lives is skipped. When
/// both are out, the higher score wins.
class LocalGame {
  final PlayerDatabase db;
  final Difficulty difficulty;
  final String? country;
  final Random _rng;
  late final List<Club> _pool;

  late ClubPair pair;
  final Set<String> usedPlayerIds = {};
  final List<RoundLog> log = [];

  final scores = [0, 0];
  final lives = [startingLives, startingLives];
  int activePlayer = 0;
  int roundsPlayed = 0;
  int correctCount = 0;

  LocalGame(this.db,
      {this.difficulty = Difficulty.mixed, this.country, Random? rng})
      : _rng = rng ?? Random() {
    _pool = buildClubPool(db, difficulty, country);
    pair = _nextPair();
  }

  bool get gameOver => lives[0] <= 0 && lives[1] <= 0;
  String get winnerText => scores[0] == scores[1]
      ? "IT'S A DRAW"
      : (scores[0] > scores[1] ? 'PLAYER 1 WINS' : 'PLAYER 2 WINS');

  ClubPair _nextPair() =>
      db.randomPair(_rng, pool: _pool, minCommon: difficulty.minCommonPlayers);

  String get _pairLabel => '${pair.a.name} × ${pair.b.name}';

  AnswerResult submit(Player player) {
    assert(!gameOver);
    if (usedPlayerIds.contains(player.id)) return AnswerResult.alreadyUsed;
    roundsPlayed++;
    if (player.playedForBoth(pair.a, pair.b)) {
      usedPlayerIds.add(player.id);
      log.add(RoundLog(
          pair: _pairLabel,
          answer: 'P${activePlayer + 1}: ${player.name}',
          correct: true));
      scores[activePlayer] += 10;
      correctCount++;
      _advance();
      return AnswerResult.correct;
    }
    log.add(RoundLog(
        pair: _pairLabel,
        answer: 'P${activePlayer + 1}: ${player.name}',
        correct: false));
    lives[activePlayer]--;
    _advance();
    return AnswerResult.wrongPlayer;
  }

  void timeout() {
    assert(!gameOver);
    roundsPlayed++;
    log.add(RoundLog(
        pair: _pairLabel, answer: 'P${activePlayer + 1}: no answer',
        correct: false));
    lives[activePlayer]--;
    _advance();
  }

  void _advance() {
    if (gameOver) return;
    final other = 1 - activePlayer;
    if (lives[other] > 0) activePlayer = other;
    pair = _nextPair();
  }

  Player? revealAnswer(ClubPair p) {
    Player? best;
    for (final player in db.commonPlayers(p.a, p.b)) {
      if (usedPlayerIds.contains(player.id)) continue;
      if (best == null || player.popularity > best.popularity) best = player;
    }
    return best;
  }
}
