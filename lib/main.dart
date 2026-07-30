import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';

import 'data_loader.dart';
import 'models.dart';
import 'screens/login_screen.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  themeDark.value =
      PlatformDispatcher.instance.platformBrightness == Brightness.dark;
  runApp(const FootballQuizApp());
}

class FootballQuizApp extends StatelessWidget {
  const FootballQuizApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: themeDark,
      builder: (context, dark, _) {
        Tone.dark = dark;
        return MaterialApp(
          title: 'Football Quiz',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(dark),
          home: const _Loader(),
        );
      },
    );
  }
}

class _Loader extends StatelessWidget {
  const _Loader();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PlayerDatabase>(
      future: loadDatabase(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(child: Text('Failed to load data: ${snapshot.error}')),
          );
        }
        if (!snapshot.hasData) {
          return Scaffold(
            body: Center(
              child: CircularProgressIndicator(color: Tone.accent),
            ),
          );
        }
        return LoginScreen(db: snapshot.data!);
      },
    );
  }
}
