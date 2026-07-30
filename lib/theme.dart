import 'package:flutter/material.dart';

/// App-wide theme selection. Initialized from the system brightness in
/// main(); toggled from the login/home screens.
final themeDark = ValueNotifier<bool>(false);

/// Design tokens from the "Football Quiz App" Claude Design mockup
/// (modernist/brutalist: Archivo, sharp corners, hairline borders), with a
/// derived dark variant. `dark` is kept in sync with [themeDark] by the
/// app root before each rebuild.
abstract final class Tone {
  static bool dark = false;

  static Color get bg =>
      dark ? const Color(0xFF171514) : const Color(0xFFF3F2F2);
  static Color get text =>
      dark ? const Color(0xFFF3F2F2) : const Color(0xFF201E1D);
  static Color get accent => const Color(0xFFEC3013);
  static Color get accentWash =>
      dark ? const Color(0xFF3A140C) : const Color(0xFFFFF2EF);
  static Color get accentDeep =>
      dark ? const Color(0xFFFFB3A3) : const Color(0xFF7C1405);
  static Color get inputBg =>
      dark ? const Color(0xFF262322) : const Color(0xFFEAE9E9);
  static Color get badgeBg =>
      dark ? const Color(0xFF35312F) : const Color(0xFFD7D3D3);
  static Color get badgeText =>
      dark ? const Color(0xFFB0AAA7) : const Color(0xFF605D5D);
  static Color get gray =>
      dark ? const Color(0xFFC9C4C1) : const Color(0xFF444141);
  static Color get onAccent => const Color(0xFFF3F2F2);

  static Color line([double opacity = 0.4]) => text.withValues(alpha: opacity);
  static Color faded([double opacity = 0.6]) => text.withValues(alpha: opacity);
}

ThemeData buildTheme(bool dark) {
  final text = dark ? const Color(0xFFF3F2F2) : const Color(0xFF201E1D);
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.zero,
    borderSide: BorderSide(color: text.withValues(alpha: 0.4)),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    fontFamily: 'Archivo',
    scaffoldBackgroundColor:
        dark ? const Color(0xFF171514) : const Color(0xFFF3F2F2),
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFFEC3013),
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: const Color(0xFFEC3013),
      surface: dark ? const Color(0xFF171514) : const Color(0xFFF3F2F2),
      onSurface: text,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xFF262322) : const Color(0xFFEAE9E9),
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: text),
      ),
      hintStyle: TextStyle(color: text.withValues(alpha: 0.45)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
    ),
  );
}

/// Flat square button that flips between light and dark mode.
/// [onToggled] lets the host screen setState so its custom-colored
/// widgets repaint immediately.
class ThemeToggle extends StatelessWidget {
  final VoidCallback? onToggled;

  const ThemeToggle({super.key, this.onToggled});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        themeDark.value = !themeDark.value;
        onToggled?.call();
      },
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(border: Border.all(color: Tone.line())),
        alignment: Alignment.center,
        child: Icon(
          Tone.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          size: 18,
          color: Tone.text,
        ),
      ),
    );
  }
}

/// Small uppercase red label, e.g. "FOOTBALL QUIZ", "PLAYED FOR BOTH".
class Kicker extends StatelessWidget {
  final String text;
  final Color? color;

  const Kicker(this.text, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 10,
        letterSpacing: 1.4,
        color: color ?? Tone.accent,
        fontWeight: FontWeight.w400,
      ),
    );
  }
}

/// Uppercase gray section label, e.g. "CHOOSE MODE".
class SectionLabel extends StatelessWidget {
  final String text;

  const SectionLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 11,
        letterSpacing: 1.1,
        color: Tone.faded(),
      ),
    );
  }
}

/// The 2px horizontal rule used between sections.
class Rule extends StatelessWidget {
  const Rule({super.key});

  @override
  Widget build(BuildContext context) =>
      Container(height: 2, color: Tone.line());
}

/// Full-width flat button, left-aligned label, e.g. "KICK OFF →".
class BlockButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool outlined;

  const BlockButton(this.label,
      {super.key, required this.onPressed, this.outlined = false});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: outlined
            ? BoxDecoration(border: Border.all(color: Tone.line()))
            : BoxDecoration(color: Tone.accent),
        child: Text(
          label.toUpperCase(),
          style: TextStyle(
            color: outlined ? Tone.text : Tone.onAccent,
            fontWeight: FontWeight.w800,
            fontSize: 14,
            letterSpacing: 0.3,
          ),
        ),
      ),
    );
  }
}
