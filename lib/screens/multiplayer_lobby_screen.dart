import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../data_loader.dart';
import '../game.dart';
import '../models.dart';
import '../server_config.dart';
import '../theme.dart';
import 'mp_game_screen.dart';

class MultiplayerLobbyScreen extends StatefulWidget {
  final PlayerDatabase db;
  final Difficulty difficulty;
  final String? country;
  final String playerName;

  const MultiplayerLobbyScreen({
    super.key,
    required this.db,
    required this.difficulty,
    this.country,
    required this.playerName,
  });

  @override
  State<MultiplayerLobbyScreen> createState() => _MultiplayerLobbyScreenState();
}

class _MultiplayerLobbyScreenState extends State<MultiplayerLobbyScreen> {
  final _codeController = TextEditingController();

  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Stream<Map<String, dynamic>>? _messages;
  String? _status;
  String? _roomCode;
  String? _token;
  bool _busy = false;
  bool _staleData = false;
  int _seat = 0;

  /// Countdown for an unclaimed room code.
  Timer? _expiryTicker;
  int? _expiresAt;
  Duration _timeLeft = Duration.zero;

  @override
  void dispose() {
    _sub?.cancel();
    _channel?.sink.close();
    _expiryTicker?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  void _startExpiryCountdown(int expiresAt) {
    _expiresAt = expiresAt;
    _expiryTicker?.cancel();
    void tick() {
      final ms = _expiresAt! - DateTime.now().millisecondsSinceEpoch;
      setState(() => _timeLeft =
          Duration(milliseconds: ms.clamp(0, lobbyTtlMs)));
      if (ms <= 0) _expiryTicker?.cancel();
    }

    tick();
    _expiryTicker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  String get _timeLeftLabel {
    final m = _timeLeft.inMinutes;
    final s = _timeLeft.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _connect(Map<String, dynamic> firstMessage) async {
    setState(() {
      _busy = true;
      _status = 'Connecting...';
    });
    try {
      final channel = WebSocketChannel.connect(Uri.parse(serverUrl()));
      await channel.ready;
      _channel = channel;
      final messages = channel.stream
          .map((raw) => jsonDecode(raw as String) as Map<String, dynamic>)
          .asBroadcastStream();
      _sub = messages.listen(_onMessage, onDone: _onClosed, onError: (e) {
        setState(() {
          _busy = false;
          _status = 'Connection error: $e';
        });
      });
      _messages = messages;
      channel.sink.add(jsonEncode(firstMessage));
    } catch (e) {
      setState(() {
        _busy = false;
        _status = 'Could not connect: $e';
      });
    }
  }

  /// The server validates answers against its own copy of the data. If ours
  /// is older, a player it does not know would be scored as wrong.
  void _checkDataVersion(Map<String, dynamic> msg) {
    final server = msg['dataVersion'] as String?;
    if (server == null || loadedDataVersion == null) return;
    if (server != loadedDataVersion) {
      setState(() => _staleData = true);
    }
  }

  void _onMessage(Map<String, dynamic> msg) {
    _checkDataVersion(msg);
    switch (msg['type']) {
      case 'created':
        setState(() {
          _seat = 0;
          _roomCode = msg['code'] as String;
          _token = msg['token'] as String?;
          _status = 'Waiting for an opponent...';
        });
        _startExpiryCountdown(msg['expiresAt'] as int);
      case 'joined':
        setState(() {
          _seat = 1;
          _token = msg['token'] as String?;
          _status = 'Joined! Starting...';
        });
      case 'start':
        final channel = _channel!;
        final messages = _messages!;
        _sub?.cancel();
        _sub = null;
        _channel = null;
        _expiryTicker?.cancel();
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => MpGameScreen(
              db: widget.db,
              channel: channel,
              messages: messages,
              firstStart: msg,
              seat: _seat,
              code: _roomCode ?? _codeController.text.trim().toUpperCase(),
              token: _token ?? '',
            ),
          ),
        );
      case 'lobbyExpired':
        _expiryTicker?.cancel();
        setState(() {
          _busy = false;
          _roomCode = null;
          _status = 'Nobody joined in time - the code expired.';
        });
      case 'error':
        setState(() {
          _busy = false;
          _status = msg['message'] as String? ?? 'Server error';
        });
      case 'opponentDropped':
        setState(() => _status = 'Opponent lost connection...');
      case 'matchAbandoned':
        setState(() {
          _busy = false;
          _roomCode = null;
          _status = 'Opponent left.';
        });
    }
  }

  void _onClosed() {
    if (!mounted || _channel == null) return;
    setState(() {
      _busy = false;
      _status = 'Disconnected from server.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: Text('← BACK',
                            style: TextStyle(
                                color: Tone.accent,
                                fontWeight: FontWeight.w800,
                                fontSize: 11,
                                letterSpacing: 0.5)),
                      ),
                      Text(
                        '${widget.difficulty.label}'
                                '${widget.country == null ? '' : ' · ${widget.country}'}'
                            .toUpperCase(),
                        style: TextStyle(fontSize: 11, color: Tone.faded()),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  const Kicker('03 · Online'),
                  const SizedBox(height: 6),
                  const Text('HEAD TO HEAD',
                      style:
                          TextStyle(fontWeight: FontWeight.w800, fontSize: 28)),
                  const SizedBox(height: 16),
                  const Rule(),
                  const SizedBox(height: 20),
                  if (_staleData) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: Tone.accentWash,
                        border: Border.all(color: Tone.accent),
                      ),
                      child: Text(
                        'PLAYER DATA UPDATED — RELOAD FOR THE LATEST',
                        style: TextStyle(
                            fontSize: 11,
                            letterSpacing: 1.1,
                            color: Tone.accentDeep),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
                  if (_roomCode != null) ...[
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration:
                          BoxDecoration(border: Border.all(color: Tone.line())),
                      child: Column(
                        children: [
                          const SectionLabel('Room code'),
                          Text(
                            _roomCode!,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 44,
                              letterSpacing: 8,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text('Share it with your opponent',
                              style: TextStyle(
                                  fontSize: 13, color: Tone.faded(0.75))),
                          if (_expiresAt != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              _timeLeft == Duration.zero
                                  ? 'EXPIRED'
                                  : 'EXPIRES IN $_timeLeftLabel',
                              style: TextStyle(
                                fontSize: 11,
                                letterSpacing: 1.1,
                                color: _timeLeft.inMinutes < 1
                                    ? Tone.accent
                                    : Tone.faded(0.55),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ] else ...[
                    BlockButton('Create game',
                        onPressed: _busy
                            ? null
                            : () => _connect({
                                  'type': 'create',
                                  'difficulty': widget.difficulty.name,
                                  'country': widget.country,
                                  'name': widget.playerName,
                                })),
                    const SizedBox(height: 24),
                    Text('ROOM CODE',
                        style: TextStyle(fontSize: 12, color: Tone.faded(0.7))),
                    const SizedBox(height: 5),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _codeController,
                            textCapitalization:
                                TextCapitalization.characters,
                            style: const TextStyle(
                                fontSize: 15, letterSpacing: 3),
                            decoration:
                                const InputDecoration(hintText: 'ABCD'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 100,
                          child: BlockButton('Join',
                              onPressed: _busy
                                  ? null
                                  : () => _connect({
                                        'type': 'join',
                                        'code': _codeController.text,
                                        'name': widget.playerName,
                                      })),
                        ),
                      ],
                    ),
                  ],
                  if (_status != null) ...[
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        if (_busy) ...[
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Tone.accent),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Text(_status!,
                              style: TextStyle(
                                  fontSize: 13, color: Tone.faded(0.8))),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
