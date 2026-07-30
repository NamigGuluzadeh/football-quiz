import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';

String initialsOf(String s) {
  final words = s.split(' ').where((w) => w.isNotEmpty).take(2);
  return words.map((w) => w[0]).join().toUpperCase();
}

/// The two-club grid card with initials badges and "PLAYED FOR BOTH".
class ClubPairCard extends StatelessWidget {
  final String clubA;
  final String clubB;

  const ClubPairCard({super.key, required this.clubA, required this.clubB});

  Widget _cell(String name, {Border? border}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 14),
      decoration: BoxDecoration(border: border),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            color: Tone.badgeBg,
            alignment: Alignment.center,
            child: Text(
              initialsOf(name),
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 18,
                color: Tone.badgeText,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            name,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontWeight: FontWeight.w800, fontSize: 13, height: 1.2),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          decoration: BoxDecoration(border: Border.all(color: Tone.line())),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _cell(clubA,
                      border: Border(right: BorderSide(color: Tone.line()))),
                ),
                Expanded(child: _cell(clubB)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        const Kicker('Played for both'),
      ],
    );
  }
}

/// Thin 2px timer: red remaining-time bar on a faint track.
class TimerBar extends StatelessWidget {
  /// 0..1 fraction of time remaining.
  final double fraction;

  const TimerBar({super.key, required this.fraction});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 2,
      color: Tone.line(0.15),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: fraction.clamp(0.0, 1.0),
        child: Container(height: 2, color: Tone.accent),
      ),
    );
  }
}

/// Row of small square life pips: filled = life left, outline = lost.
class LifePips extends StatelessWidget {
  final int lives;
  final int max;

  const LifePips({super.key, required this.lives, this.max = 3});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < max; i++)
          Container(
            width: 14,
            height: 14,
            margin: const EdgeInsets.only(right: 5),
            decoration: i < lives
                ? BoxDecoration(color: Tone.text)
                : BoxDecoration(border: Border.all(color: Tone.line())),
          ),
      ],
    );
  }
}

enum FeedbackKind { correct, miss, timeout }

/// Inline result banner: CORRECT / MISS / TIME UP, optionally with the
/// revealed answer underneath.
class FeedbackBanner extends StatelessWidget {
  final FeedbackKind kind;
  final String? reveal;

  const FeedbackBanner({super.key, required this.kind, this.reveal});

  @override
  Widget build(BuildContext context) {
    final correct = kind == FeedbackKind.correct;
    final text = switch (kind) {
      FeedbackKind.correct => 'CORRECT',
      FeedbackKind.miss => 'MISS',
      FeedbackKind.timeout => 'TIME UP',
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: correct ? Tone.accentWash : Tone.inputBg,
        border: Border.all(
            color: correct ? Tone.accent : Tone.line(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
              color: correct ? Tone.accentDeep : Tone.gray,
            ),
          ),
          if (reveal != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                'ANSWER: $reveal',
                style: TextStyle(fontSize: 12, color: Tone.gray),
              ),
            ),
        ],
      ),
    );
  }
}

/// "YOUR ANSWER" labelled input with the attached suggestion list.
class AnswerField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final String? errorText;
  final List<Player> suggestions;
  final PlayerDatabase db;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final ValueChanged<Player> onPick;

  const AnswerField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.db,
    required this.suggestions,
    required this.onChanged,
    required this.onSubmitted,
    required this.onPick,
    this.enabled = true,
    this.errorText,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('YOUR ANSWER',
            style: TextStyle(fontSize: 12, color: Tone.faded(0.7))),
        const SizedBox(height: 5),
        TextField(
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          autofocus: true,
          textInputAction: TextInputAction.done,
          style: const TextStyle(fontSize: 15),
          decoration: InputDecoration(
            hintText: 'Start typing a name…',
            errorText: errorText,
          ),
          onChanged: onChanged,
          onSubmitted: onSubmitted,
        ),
        if (suggestions.isNotEmpty)
          Container(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: Tone.line()),
                right: BorderSide(color: Tone.line()),
                bottom: BorderSide(color: Tone.line()),
              ),
            ),
            child: Column(
              children: [
                for (final p in suggestions)
                  InkWell(
                    onTap: () => onPick(p),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        border: Border(
                            bottom: BorderSide(color: Tone.line(0.15))),
                      ),
                      child: Text(
                        db.isAmbiguousName(p.name)
                            ? '${p.name}  ·  b. ${p.birthDateLabel}'
                            : p.name,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
