import 'package:flutter/material.dart';

import '../game.dart';
import '../theme.dart';

class ResultsScreen extends StatelessWidget {
  final int? score;
  final String? headline;
  final List<int>? localScores;
  final String? localWinnerText;
  final int correctCount;
  final int bestStreak;
  final int roundsPlayed;
  final int accuracy;
  final List<RoundLog> log;
  final void Function(BuildContext)? onPlayAgain;

  const ResultsScreen({
    super.key,
    this.score,
    this.headline,
    this.localScores,
    this.localWinnerText,
    required this.correctCount,
    required this.bestStreak,
    required this.roundsPlayed,
    required this.accuracy,
    required this.log,
    this.onPlayAgain,
  });

  ResultsScreen.solo(
      {super.key, required SoloGame game, this.onPlayAgain})
      : score = game.score,
        headline = null,
        localScores = null,
        localWinnerText = null,
        correctCount = game.correctCount,
        bestStreak = game.bestStreak,
        roundsPlayed = game.roundsPlayed,
        accuracy = game.accuracy,
        log = game.log;

  ResultsScreen.local(
      {super.key, required LocalGame game, this.onPlayAgain})
      : score = null,
        headline = null,
        localScores = List.of(game.scores),
        localWinnerText = game.winnerText,
        correctCount = game.correctCount,
        bestStreak = 0,
        roundsPlayed = game.roundsPlayed,
        accuracy = game.roundsPlayed > 0
            ? ((game.correctCount / game.roundsPlayed) * 100).round()
            : 0,
        log = game.log;

  Widget _stat(String label, String value, {Border? border}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(border: border),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: TextStyle(fontSize: 10, color: Tone.faded())),
          Text(value,
              style: const TextStyle(
                  fontWeight: FontWeight.w800, fontSize: 20)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Kicker('Full time'),
                  const SizedBox(height: 8),
                  if (localScores != null) ...[
                    Text(localWinnerText!,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 24)),
                    const SizedBox(height: 16),
                    Container(
                      decoration:
                          BoxDecoration(border: Border.all(color: Tone.line())),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                    border: Border(
                                        right:
                                            BorderSide(color: Tone.line()))),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text('PLAYER 1',
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: Tone.faded())),
                                    Text('${localScores![0]}',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 30)),
                                  ],
                                ),
                              ),
                            ),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text('PLAYER 2',
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: Tone.faded())),
                                    Text('${localScores![1]}',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 30)),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ] else ...[
                    if (headline != null) ...[
                      Text(headline!,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 24)),
                      const SizedBox(height: 8),
                    ],
                    Text('$score',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 56,
                            height: 1)),
                    const SizedBox(height: 16),
                  ],
                  const Rule(),
                  const SizedBox(height: 16),
                  Container(
                    decoration:
                        BoxDecoration(border: Border.all(color: Tone.line())),
                    child: Column(
                      children: [
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _stat('CORRECT', '$correctCount',
                                    border: Border(
                                        right: BorderSide(color: Tone.line()),
                                        bottom:
                                            BorderSide(color: Tone.line()))),
                              ),
                              Expanded(
                                child: _stat('BEST STREAK', '$bestStreak',
                                    border: Border(
                                        bottom:
                                            BorderSide(color: Tone.line()))),
                              ),
                            ],
                          ),
                        ),
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _stat('ROUNDS', '$roundsPlayed',
                                    border: Border(
                                        right:
                                            BorderSide(color: Tone.line()))),
                              ),
                              Expanded(
                                  child: _stat('ACCURACY', '$accuracy%')),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const SectionLabel('Players you named'),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final row in log.reversed)
                          Container(
                            padding:
                                const EdgeInsets.symmetric(vertical: 9),
                            decoration: BoxDecoration(
                              border: Border(
                                  bottom:
                                      BorderSide(color: Tone.line(0.15))),
                            ),
                            child: Row(
                              mainAxisAlignment:
                                  MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Text(row.pair,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Tone.faded(0.75))),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  '${row.answer} ${row.correct ? '✓' : '✗'}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: row.correct
                                        ? Tone.accentDeep
                                        : Tone.badgeText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (onPlayAgain != null) ...[
                    BlockButton('Play again',
                        onPressed: () => onPlayAgain!(context)),
                    const SizedBox(height: 10),
                  ],
                  BlockButton('Back to home',
                      outlined: true,
                      onPressed: () =>
                          Navigator.popUntil(context, (r) => r.isFirst)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
