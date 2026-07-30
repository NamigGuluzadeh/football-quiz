import 'package:flutter/material.dart';

import '../game.dart';
import '../models.dart';
import '../theme.dart';
import 'multiplayer_lobby_screen.dart';
import 'quiz_screen.dart';
import 'widgets.dart';

enum PlayMode {
  solo('01 · SOLO', 'Solo Rush', 'Race the clock. Three lives, endless rounds.'),
  local('02 · LOCAL', 'Pass & Play',
      'Two players, one phone. Take turns, higher score wins.'),
  online('03 · ONLINE', 'Head to Head', 'Race a live opponent to the next name.');

  const PlayMode(this.kicker, this.title, this.body);

  final String kicker;
  final String title;
  final String body;
}

class HomeScreen extends StatefulWidget {
  final PlayerDatabase db;
  final String playerName;

  const HomeScreen({super.key, required this.db, required this.playerName});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  PlayMode _mode = PlayMode.solo;
  Difficulty _difficulty = Difficulty.mixed;
  String? _country;

  void _start() {
    final screen = switch (_mode) {
      PlayMode.online => MultiplayerLobbyScreen(
          db: widget.db,
          difficulty: _difficulty,
          country: _country,
          playerName: widget.playerName,
        ),
      _ => QuizScreen(
          db: widget.db,
          local: _mode == PlayMode.local,
          difficulty: _difficulty,
          country: _country,
        ),
    };
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        color: Tone.text,
                        alignment: Alignment.center,
                        child: Text(
                          initialsOf(widget.playerName),
                          style: TextStyle(
                            color: Tone.onAccent,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('WELCOME BACK',
                              style: TextStyle(
                                  fontSize: 10,
                                  letterSpacing: 0.8,
                                  color: Tone.faded(0.55))),
                          Text(widget.playerName,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 16)),
                        ],
                      ),
                      const Spacer(),
                      ThemeToggle(onToggled: () => setState(() {})),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const Rule(),
                  const SizedBox(height: 18),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SectionLabel('Choose mode'),
                          const SizedBox(height: 10),
                          for (final mode in PlayMode.values)
                            GestureDetector(
                              onTap: () => setState(() => _mode = mode),
                              child: Container(
                                width: double.infinity,
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 14),
                                decoration: BoxDecoration(
                                  color: Tone.inputBg,
                                  border: Border(
                                    bottom: _mode == mode
                                        ? BorderSide(
                                            color: Tone.accent, width: 3)
                                        : BorderSide(color: Tone.line(0.25)),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Kicker(mode.kicker),
                                    const SizedBox(height: 3),
                                    Text(mode.title,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 17)),
                                    const SizedBox(height: 4),
                                    Text(mode.body,
                                        style: TextStyle(
                                            fontSize: 13,
                                            color: Tone.faded(0.75))),
                                  ],
                                ),
                              ),
                            ),
                          const SizedBox(height: 12),
                          const SectionLabel('Difficulty'),
                          const SizedBox(height: 10),
                          _Segments<Difficulty>(
                            values: Difficulty.values,
                            selected: _difficulty,
                            labelOf: (d) => d.label,
                            onSelect: (d) => setState(() => _difficulty = d),
                          ),
                          const SizedBox(height: 22),
                          const SectionLabel('Clubs from'),
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: _Segments<String?>(
                              values: [null, ...countryOptions],
                              selected: _country,
                              labelOf: (c) => c ?? 'ALL',
                              onSelect: (c) => setState(() => _country = c),
                            ),
                          ),
                          const SizedBox(height: 22),
                          const Rule(),
                          const SizedBox(height: 14),
                          Text('3 LIVES · ENDLESS ROUNDS',
                              style: TextStyle(
                                  fontSize: 12, color: Tone.faded())),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  BlockButton('Start match', onPressed: _start),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bordered segmented control, red fill on the selected segment.
class _Segments<T> extends StatelessWidget {
  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelect;

  const _Segments({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(border: Border.all(color: Tone.line())),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < values.length; i++)
            GestureDetector(
              onTap: () => onSelect(values[i]),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: values[i] == selected ? Tone.accent : null,
                  border: i > 0
                      ? Border(left: BorderSide(color: Tone.line()))
                      : null,
                ),
                child: Text(
                  labelOf(values[i]).toUpperCase(),
                  style: TextStyle(
                    fontSize: 12,
                    color:
                        values[i] == selected ? Tone.onAccent : Tone.text,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
