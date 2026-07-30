import 'dart:async';

import 'package:flutter/material.dart';

import '../game.dart';
import '../models.dart';
import '../theme.dart';
import 'results_screen.dart';
import 'widgets.dart';

/// Solo Rush and Pass & Play share this screen; only the score header and
/// turn handling differ.
class QuizScreen extends StatefulWidget {
  final PlayerDatabase db;
  final bool local;
  final Difficulty difficulty;
  final String? country;

  const QuizScreen({
    super.key,
    required this.db,
    required this.local,
    required this.difficulty,
    this.country,
  });

  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> {
  SoloGame? solo;
  LocalGame? local;

  final _controller = TextEditingController();
  final _focusNode = FocusNode();

  Timer? _ticker;
  double _msLeft = turnSeconds * 1000;
  List<Player> _suggestions = const [];
  String? _error;
  FeedbackKind? _feedback;
  String? _reveal;
  Timer? _feedbackTimer;

  bool get isLocal => widget.local;
  ClubPair get pair => isLocal ? local!.pair : solo!.pair;
  int get roundsPlayed => isLocal ? local!.roundsPlayed : solo!.roundsPlayed;
  bool get isGameOver => isLocal ? local!.gameOver : solo!.gameOver;

  @override
  void initState() {
    super.initState();
    _newGame();
  }

  void _newGame() {
    if (isLocal) {
      local = LocalGame(widget.db,
          difficulty: widget.difficulty, country: widget.country);
    } else {
      solo = SoloGame(widget.db,
          difficulty: widget.difficulty, country: widget.country);
    }
    _controller.clear();
    _suggestions = const [];
    _error = null;
    _feedback = null;
    _startTimer();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _feedbackTimer?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _startTimer() {
    _ticker?.cancel();
    _msLeft = turnSeconds * 1000;
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_feedback != null) return;
      setState(() => _msLeft -= 100);
      if (_msLeft <= 0) {
        _ticker?.cancel();
        final oldPair = pair;
        isLocal ? local!.timeout() : solo!.timeout();
        _showFeedback(FeedbackKind.timeout, oldPair);
      }
    });
  }

  void _onChanged(String query) {
    setState(() {
      _suggestions = widget.db.search(query, limit: 5);
      _error = null;
    });
  }

  void _onSubmitted(String text) {
    final exact = widget.db.exactMatches(text);
    if (exact.length == 1) {
      _pick(exact.single);
    } else if (exact.length > 1) {
      setState(() => _error = 'Two players share that name - tap the one '
          'you mean (check birth date).');
      _focusNode.requestFocus();
    } else {
      setState(() => _error = 'Type the exact name or tap a suggestion.');
      _focusNode.requestFocus();
    }
  }

  void _pick(Player player) {
    if (_feedback != null) return;
    final oldPair = pair;
    final result =
        isLocal ? local!.submit(player) : solo!.submit(player);
    switch (result) {
      case AnswerResult.alreadyUsed:
        setState(() => _error = '${player.name} was already used!');
      case AnswerResult.correct:
        _showFeedback(FeedbackKind.correct, oldPair);
      case AnswerResult.wrongPlayer:
        _showFeedback(FeedbackKind.miss, oldPair);
    }
  }

  void _showFeedback(FeedbackKind kind, ClubPair oldPair) {
    _controller.clear();
    setState(() {
      _suggestions = const [];
      _error = null;
      _feedback = kind;
      _reveal = kind == FeedbackKind.correct
          ? null
          : (isLocal ? local! .revealAnswer(oldPair) : solo!.revealAnswer(oldPair))
              ?.name;
    });
    _feedbackTimer = Timer(const Duration(milliseconds: 1200), _proceed);
  }

  void _proceed() {
    if (!mounted) return;
    if (isGameOver) {
      _ticker?.cancel();
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => isLocal
              ? ResultsScreen.local(game: local!, onPlayAgain: _again)
              : ResultsScreen.solo(game: solo!, onPlayAgain: _again),
        ),
      );
      return;
    }
    setState(() => _feedback = null);
    _startTimer();
    _focusNode.requestFocus();
  }

  void _again(BuildContext resultsContext) {
    Navigator.pushReplacement(
      resultsContext,
      MaterialPageRoute(
        builder: (_) => QuizScreen(
          db: widget.db,
          local: widget.local,
          difficulty: widget.difficulty,
          country: widget.country,
        ),
      ),
    );
  }

  Widget _scoreHeader() {
    if (isLocal) {
      final g = local!;
      Widget box(int seat) {
        final active = g.activePlayer == seat && !g.gameOver;
        return Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: active ? Tone.accentWash : null,
              border: Border(
                bottom: BorderSide(
                    color: active ? Tone.accent : Colors.transparent,
                    width: 2),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('PLAYER ${seat + 1}',
                    style:
                        const TextStyle(fontSize: 10, letterSpacing: 0.8)),
                Text('${g.scores[seat]}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 20)),
              ],
            ),
          ),
        );
      }

      return Row(children: [box(0), const SizedBox(width: 12), box(1)]);
    }
    final g = solo!;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text('SCORE ', style: TextStyle(fontSize: 10, color: Tone.faded())),
        Text('${g.score}',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
        const SizedBox(width: 16),
        if (g.streak > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            color: Tone.accentWash,
            child: Text('STREAK ×${g.streak}',
                style:
                    TextStyle(fontSize: 11, color: Tone.accentDeep)),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: Text('← QUIT',
                            style: TextStyle(
                                color: Tone.accent,
                                fontWeight: FontWeight.w800,
                                fontSize: 11,
                                letterSpacing: 0.5)),
                      ),
                      Text('ROUND ${roundsPlayed + 1}',
                          style:
                              TextStyle(fontSize: 11, color: Tone.faded())),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: _scoreHeader(),
                ),
                if (!isLocal)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: LifePips(lives: solo!.lives),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child:
                      TimerBar(fraction: _msLeft / (turnSeconds * 1000)),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ClubPairCard(
                            clubA: pair.a.name, clubB: pair.b.name),
                        const SizedBox(height: 18),
                        AnswerField(
                          controller: _controller,
                          focusNode: _focusNode,
                          db: widget.db,
                          suggestions: _suggestions,
                          enabled: _feedback == null,
                          errorText: _error,
                          onChanged: _onChanged,
                          onSubmitted: _onSubmitted,
                          onPick: _pick,
                        ),
                        if (_feedback != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: FeedbackBanner(
                                kind: _feedback!, reveal: _reveal),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
