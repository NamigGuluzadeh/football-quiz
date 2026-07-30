import 'package:flutter_test/flutter_test.dart';
import 'package:football_quiz/data_loader.dart';
import 'package:football_quiz/game.dart';
import 'package:football_quiz/models.dart';

Future<PlayerDatabase> loadDb() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Bundled copy on purpose: tests must not depend on a running server.
  return loadBundledDatabase();
}

void main() {
  test('dataset loads and pairs are solvable at every difficulty', () async {
    final db = await loadDb();
    expect(db.players, isNotEmpty);

    for (final diff in Difficulty.values) {
      final game = SoloGame(db, difficulty: diff);
      expect(db.commonPlayers(game.pair.a, game.pair.b).length,
          greaterThanOrEqualTo(diff.minCommonPlayers), reason: diff.label);
    }
  });

  test('famous pairs share 8+ players; obscure avoids top-50 clubs',
      () async {
    final db = await loadDb();
    for (var i = 0; i < 10; i++) {
      final famous = SoloGame(db, difficulty: Difficulty.famous);
      expect(db.commonPlayers(famous.pair.a, famous.pair.b).length,
          greaterThanOrEqualTo(8));

      final top50 = db.topClubs(50).map((c) => c.id).toSet();
      final obscure = SoloGame(db, difficulty: Difficulty.obscure);
      expect(top50.contains(obscure.pair.a.id), isFalse);
      expect(top50.contains(obscure.pair.b.id), isFalse);
    }
  });

  test('country filter restricts both clubs of the pair', () async {
    final db = await loadDb();
    for (final country in countryOptions) {
      final game =
          SoloGame(db, difficulty: Difficulty.mixed, country: country);
      expect(game.pair.a.country, country, reason: country);
      expect(game.pair.b.country, country, reason: country);
    }
  });

  test('solo: streak scoring, lives, and game over', () async {
    final db = await loadDb();
    final game = SoloGame(db);

    // Two correct answers: 10, then 12 (streak bonus).
    final first = db.commonPlayers(game.pair.a, game.pair.b).first;
    expect(game.submit(first), AnswerResult.correct);
    expect(game.score, 10);
    final second = db
        .commonPlayers(game.pair.a, game.pair.b)
        .firstWhere((p) => !game.usedPlayerIds.contains(p.id));
    expect(game.submit(second), AnswerResult.correct);
    expect(game.score, 22);
    expect(game.streak, 2);
    expect(game.bestStreak, 2);

    // Reuse is rejected without costing anything.
    expect(game.submit(first), AnswerResult.alreadyUsed);

    // Three misses end the run and reset the streak.
    for (var i = 0; i < 3; i++) {
      expect(game.gameOver, isFalse);
      final wrong = db.players
          .firstWhere((p) => !p.playedForBoth(game.pair.a, game.pair.b));
      expect(game.submit(wrong), AnswerResult.wrongPlayer);
    }
    expect(game.gameOver, isTrue);
    expect(game.streak, 0);
    expect(game.lives, 0);
    expect(game.correctCount, 2);
    expect(game.roundsPlayed, 5);
    expect(game.log, hasLength(5));
  });

  test('solo: timeout costs a life and reveal is the most famous answer',
      () async {
    final db = await loadDb();
    final game = SoloGame(db);
    final pair = game.pair;
    game.timeout();
    expect(game.lives, startingLives - 1);

    final reveal = game.revealAnswer(pair);
    expect(reveal, isNotNull);
    expect(reveal!.playedForBoth(pair.a, pair.b), isTrue);
    final commons = db.commonPlayers(pair.a, pair.b);
    expect(reveal.popularity,
        commons.map((p) => p.popularity).reduce((a, b) => a > b ? a : b));
  });

  test('local: turns alternate, skipping a player who is out of lives',
      () async {
    final db = await loadDb();
    final game = LocalGame(db);
    expect(game.activePlayer, 0);

    // P1 answers correctly -> P2's turn, +10.
    final answer = db.commonPlayers(game.pair.a, game.pair.b).first;
    expect(game.submit(answer), AnswerResult.correct);
    expect(game.scores[0], 10);
    expect(game.activePlayer, 1);

    // P2 burns all three lives; turn returns to P1 each time, and once
    // P2 is out, P1 keeps playing consecutive turns.
    for (var i = 0; i < 3; i++) {
      game.activePlayer = 1;
      game.timeout();
    }
    expect(game.lives[1], 0);
    expect(game.gameOver, isFalse);
    expect(game.activePlayer, 0);
    game.timeout();
    expect(game.activePlayer, 0, reason: 'P2 is out, P1 keeps the turn');

    // P1 loses the rest: game over, winner by score.
    game.timeout();
    game.timeout();
    expect(game.gameOver, isTrue);
    expect(game.winnerText, 'PLAYER 1 WINS');
  });

  test('search is diacritic- and case-insensitive, famous first', () async {
    final db = await loadDb();
    expect(foldName('Ángel Di María'), 'angel di maria');
    expect(db.search('cristiano ronaldo').first.name, 'Cristiano Ronaldo');
    expect(db.search('ronaldo').first.name, 'Ronaldo');
  });

  test('ambiguity detection matches duplicate-name reality', () async {
    final db = await loadDb();
    final counts = <String, int>{};
    for (final p in db.players) {
      counts.update(p.foldedName, (n) => n + 1, ifAbsent: () => 1);
    }
    final dupe = counts.entries.where((e) => e.value > 1).firstOrNull;
    expect(dupe, isNotNull);
    expect(db.isAmbiguousName(dupe!.key), isTrue);
    expect(db.exactMatches(dupe.key).length, dupe.value);
  });
}
