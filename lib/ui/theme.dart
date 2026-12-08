import 'package:flutter/material.dart';

import '../domain/analysis.dart';

/// Built for a driver at a fuel stop or a storekeeper at a cold-room door:
/// gloves, glare, one hand. Large type, large targets, colour that also has a
/// word next to it.
class AppTheme {
  AppTheme._();

  /// The one brand colour: cold-chain blue.
  static const Color accent = Color(0xFF0369A1);

  static const Color okInk = Color(0xFF15803D);
  static const Color warnInk = Color(0xFFB45309);
  static const Color badInk = Color(0xFFB42318);

  static const double tapTarget = 56;

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
    );
    final base = ThemeData(colorScheme: scheme, useMaterial3: true);
    return base.copyWith(
      textTheme: base.textTheme.copyWith(
        headlineMedium: base.textTheme.headlineMedium?.copyWith(
          fontSize: 34,
          fontWeight: FontWeight.w700,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: 17),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: 16),
        labelLarge: base.textTheme.labelLarge?.copyWith(fontSize: 17),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(tapTarget),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(tapTarget),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    );
  }

  static Color verdictInk(Verdict v) => switch (v) {
    Verdict.withinLimits => okInk,
    Verdict.review || Verdict.noReadings => warnInk,
    Verdict.excursion || Verdict.tampered => badInk,
  };
}
