import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';
import 'home_screen.dart';

class LoginScreen extends StatefulWidget {
  final PlayerDatabase db;

  const LoginScreen({super.key, required this.db});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _go(String name) {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => HomeScreen(db: widget.db, playerName: name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const headline = TextStyle(
      fontWeight: FontWeight.w800,
      fontSize: 38,
      height: 1.05,
      letterSpacing: -0.8,
    );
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
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Kicker('Football Quiz'),
                      ThemeToggle(onToggled: () => setState(() {})),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text('TWO CLUBS.', style: headline),
                  Text('ONE NAME.',
                      style: headline.copyWith(color: Tone.accent)),
                  const SizedBox(height: 20),
                  const Rule(),
                  const SizedBox(height: 20),
                  Text(
                    'Two clubs appear on screen. Type any player who has '
                    'turned out for both. Miss three and it\'s full time.',
                    style: TextStyle(
                        fontSize: 14, height: 1.5, color: Tone.faded(0.8)),
                  ),
                  const SizedBox(height: 28),
                  Text('YOUR NAME',
                      style: TextStyle(fontSize: 12, color: Tone.faded(0.7))),
                  const SizedBox(height: 5),
                  TextField(
                    controller: _nameController,
                    style: const TextStyle(fontSize: 15),
                    decoration: const InputDecoration(hintText: 'e.g. Sam'),
                    onSubmitted: (v) =>
                        _go(v.trim().isEmpty ? 'Player' : v.trim()),
                  ),
                  const Spacer(),
                  BlockButton(
                    'Kick off →',
                    onPressed: () {
                      final name = _nameController.text.trim();
                      _go(name.isEmpty ? 'Player' : name);
                    },
                  ),
                  const SizedBox(height: 14),
                  GestureDetector(
                    onTap: () => _go('Guest'),
                    child: Text(
                      'Continue as guest',
                      style: TextStyle(
                        fontSize: 13,
                        color: Tone.accent,
                        decoration: TextDecoration.underline,
                        decorationColor: Tone.accent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
