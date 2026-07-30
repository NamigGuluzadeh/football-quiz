import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../game.dart';
import '../models.dart';
import '../server_config.dart';
import '../theme.dart';
import 'results_screen.dart';
import 'widgets.dart';

/// Reconnect attempts must all fit inside the server's grace window.
const _maxReconnectAttempts = 6;

class MpGameScreen extends StatefulWidget {
  final PlayerDatabase db;
  final WebSocketChannel channel;
  final Stream<Map<String, dynamic>> messages;
  final Map<String, dynamic> firstStart;
  final int seat;

  /// Room code and seat token, used to resume the match after a drop.
  final String code;
  final String token;

  const MpGameScreen({
    super.key,
    required this.db,
    required this.channel,
    required this.messages,
    required this.firstStart,
    required this.seat,
    required this.code,
    required this.token,
  });

  @override
  State<MpGameScreen> createState() => _MpGameScreenState();
}

class _MpGameScreenState extends State<MpGameScreen> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();

  late WebSocketChannel _channel;
  StreamSubscription? _sub;
  Timer? _ticker;

  String _clubA = '';
  String _clubB = '';
  int _round = 0;
  int _endsAt = 0;
  double _fraction = 1;
  List<int> _scores = [0, 0];
  List<int> _lives = [startingLives, startingLives];
  List<String> _names = ['Player 1', 'Player 2'];
  bool _answered = false;
  bool _opponentDone = false;
  List<Player> _suggestions = const [];
  String? _error;
  FeedbackKind? _feedback;
  String? _reveal;

  /// Connection state: our own socket dropped, or theirs did.
  bool _reconnecting = false;
  bool _opponentAway = false;
  bool _matchEnded = false;
  int _attempts = 0;

  // Own-match stats for the results screen.
  final List<RoundLog> _log = [];
  int _correctCount = 0;
  int _streak = 0;
  int _bestStreak = 0;

  int get me => widget.seat;
  int get them => 1 - widget.seat;

  @override
  void initState() {
    super.initState();
    _channel = widget.channel;
    _bind(widget.messages);
    _applyStart(widget.firstStart);
  }

  @override
  void dispose() {
    _matchEnded = true;
    _sub?.cancel();
    _channel.sink.close();
    _ticker?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _bind(Stream<Map<String, dynamic>> messages) {
    _sub?.cancel();
    _sub = messages.listen(
      _onMessage,
      onDone: _onSocketClosed,
      onError: (_) => _onSocketClosed(),
    );
  }

  void _onMessage(Map<String, dynamic> msg) {
    switch (msg['type']) {
      case 'start':
        _applyStart(msg);
      case 'state':
        _applyState(msg);
      case 'opponentDone':
        setState(() => _opponentDone = true);
      case 'result':
        _applyResult(msg);
      case 'opponentDropped':
        setState(() => _opponentAway = true);
      case 'opponentBack':
        setState(() => _opponentAway = false);
      case 'matchAbandoned':
        _endMatch('Your opponent left the game.');
      case 'rejoinFailed':
        _endMatch(msg['message'] as String? ?? 'Could not rejoin the match.');
    }
  }

  // ---------------------------------------------------------------- rounds

  void _applyStart(Map<String, dynamic> msg) {
    _controller.clear();
    setState(() {
      _round = msg['round'] as int;
      _clubA = msg['clubA'] as String;
      _clubB = msg['clubB'] as String;
      _endsAt = msg['endsAt'] as int;
      _scores = (msg['scores'] as List).cast<int>();
      _lives = (msg['lives'] as List).cast<int>();
      _names = (msg['names'] as List).cast<String>();
      _answered = false;
      _opponentDone = false;
      _suggestions = const [];
      _error = null;
      _feedback = null;
    });
    _restartTicker();
    _focusNode.requestFocus();
  }

  /// Snapshot after a successful reconnect: same as a round start, but our
  /// answer for this round may already be locked in.
  void _applyState(Map<String, dynamic> msg) {
    setState(() {
      _reconnecting = false;
      _attempts = 0;
      _round = msg['round'] as int;
      _clubA = msg['clubA'] as String;
      _clubB = msg['clubB'] as String;
      _endsAt = msg['endsAt'] as int;
      _scores = (msg['scores'] as List).cast<int>();
      _lives = (msg['lives'] as List).cast<int>();
      _names = (msg['names'] as List).cast<String>();
      _answered = msg['answered'] as bool? ?? false;
      _opponentDone = msg['opponentAnswered'] as bool? ?? false;
      _suggestions = const [];
      _error = null;
      _feedback = null;
    });
    _restartTicker();
    if (!_answered) _focusNode.requestFocus();
  }

  void _restartTicker() {
    _ticker?.cancel();
    _tick();
    _ticker =
        Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
  }

  void _tick() {
    final leftMs = _endsAt - DateTime.now().millisecondsSinceEpoch;
    setState(() =>
        _fraction = (leftMs / (turnSeconds * 1000)).clamp(0.0, 1.0));
    if (leftMs <= 0) _ticker?.cancel();
  }

  void _applyResult(Map<String, dynamic> msg) {
    _ticker?.cancel();
    final answers = (msg['answers'] as List).cast<Map<String, dynamic>>();
    final mine = answers[me];
    final ok = mine['ok'] as bool;
    final myAnswer = mine['name'] as String? ?? 'No answer';
    _log.add(
        RoundLog(pair: '$_clubA × $_clubB', answer: myAnswer, correct: ok));
    if (ok) {
      _correctCount++;
      _streak++;
      if (_streak > _bestStreak) _bestStreak = _streak;
    } else {
      _streak = 0;
    }
    final gameOver = msg['gameOver'] as bool? ?? false;
    setState(() {
      _scores = (msg['scores'] as List).cast<int>();
      _lives = (msg['lives'] as List).cast<int>();
      _feedback = ok
          ? FeedbackKind.correct
          : (mine['name'] == null ? FeedbackKind.timeout : FeedbackKind.miss);
      _reveal = ok ? null : msg['reveal'] as String?;
    });
    if (gameOver) {
      _matchEnded = true;
      Timer(const Duration(milliseconds: 1500), () {
        if (mounted) _showResults();
      });
    }
    // Otherwise the server's next 'start' clears the feedback.
  }

  // ------------------------------------------------------------ connection

  void _onSocketClosed() {
    if (!mounted || _matchEnded) return;
    setState(() => _reconnecting = true);
    _reconnect();
  }

  Future<void> _reconnect() async {
    while (mounted && !_matchEnded && _reconnecting) {
      _attempts++;
      if (_attempts > _maxReconnectAttempts) {
        _endMatch('Lost connection to the match.');
        return;
      }
      try {
        final channel = WebSocketChannel.connect(Uri.parse(serverUrl()));
        await channel.ready;
        if (!mounted || _matchEnded) {
          channel.sink.close();
          return;
        }
        _channel = channel;
        _bind(channel.stream
            .map((raw) => jsonDecode(raw as String) as Map<String, dynamic>)
            .asBroadcastStream());
        channel.sink.add(jsonEncode({
          'type': 'rejoin',
          'code': widget.code,
          'token': widget.token,
        }));
        // The server answers with 'state' (resumed) or 'rejoinFailed'.
        return;
      } catch (_) {
        await Future<void>.delayed(Duration(seconds: _attempts));
      }
    }
  }

  // ------------------------------------------------------------- answering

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
    if (_answered || _feedback != null || _reconnecting) return;
    _channel.sink
        .add(jsonEncode({'type': 'answer', 'playerId': player.id}));
    setState(() {
      _answered = true;
      _suggestions = const [];
      _controller.text = player.name;
    });
  }

  // --------------------------------------------------------------- ending

  void _showResults() {
    final headline = _scores[me] == _scores[them]
        ? "IT'S A DRAW"
        : (_scores[me] > _scores[them] ? 'YOU WIN' : '${_names[them]} WINS');
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ResultsScreen(
          score: _scores[me],
          headline: headline.toUpperCase(),
          correctCount: _correctCount,
          bestStreak: _bestStreak,
          roundsPlayed: _round,
          accuracy: _round > 0 ? ((_correctCount / _round) * 100).round() : 0,
          log: _log,
        ),
      ),
    );
  }

  void _endMatch(String message) {
    if (!mounted || _matchEnded) return;
    _matchEnded = true;
    _ticker?.cancel();
    setState(() => _reconnecting = false);
    _showResults();
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  // ----------------------------------------------------------------- view

  String? get _connectionNote {
    if (_reconnecting) return 'RECONNECTING…';
    if (_opponentAway) return 'OPPONENT RECONNECTING…';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final note = _connectionNote;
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
                      Text('ROUND $_round',
                          style: TextStyle(fontSize: 11, color: Tone.faded())),
                    ],
                  ),
                ),
                if (note != null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    color: Tone.accentWash,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Tone.accent),
                        ),
                        const SizedBox(width: 10),
                        Text(note,
                            style: TextStyle(
                                fontSize: 11,
                                letterSpacing: 1.1,
                                color: Tone.accentDeep)),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('YOU',
                                style: TextStyle(
                                    fontSize: 10,
                                    letterSpacing: 0.8,
                                    color: Tone.faded())),
                            Text('${_scores[me]}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 20)),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(_names[them].toUpperCase(),
                                style: TextStyle(
                                    fontSize: 10,
                                    letterSpacing: 0.8,
                                    color: Tone.faded())),
                            Text('${_scores[them]}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 20)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      LifePips(lives: _lives[me]),
                      Text(
                        _answered
                            ? (_opponentDone
                                ? 'BOTH LOCKED IN'
                                : 'WAITING FOR RIVAL…')
                            : (_opponentDone ? 'RIVAL ANSWERED' : ''),
                        style: TextStyle(fontSize: 10, color: Tone.faded()),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TimerBar(fraction: _fraction),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ClubPairCard(clubA: _clubA, clubB: _clubB),
                        const SizedBox(height: 18),
                        AnswerField(
                          controller: _controller,
                          focusNode: _focusNode,
                          db: widget.db,
                          suggestions: _suggestions,
                          enabled:
                              !_answered && _feedback == null && !_reconnecting,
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
