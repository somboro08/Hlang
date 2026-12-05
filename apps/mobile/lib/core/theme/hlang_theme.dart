import 'package:flutter/material.dart';

abstract final class HlangColors {
  static const blue = Color(0xFF245BDB);
  static const blueDark = Color(0xFF1745B5);
  static const blueSoft = Color(0xFFEAF0FF);
  static const blueTint = Color(0xFFF4F7FF);
  static const ink = Color(0xFF111B32);
  static const secondaryInk = Color(0xFF526078);
  static const muted = Color(0xFF8490A4);
  static const line = Color(0xFFE8ECF3);
  static const canvas = Color(0xFFFFFFFF);
  static const green = Color(0xFF21866A);
  static const greenSoft = Color(0xFFEAF7F2);
  static const amber = Color(0xFFB7791F);
  static const amberSoft = Color(0xFFFFF5E5);
}

abstract final class HlangTheme {
  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(seedColor: HlangColors.blue, brightness: Brightness.light).copyWith(
      primary: HlangColors.blue,
      onPrimary: Colors.white,
      surface: HlangColors.canvas,
      onSurface: HlangColors.ink,
      outline: HlangColors.line,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: HlangColors.canvas,
      fontFamily: 'Roboto',
      textTheme: const TextTheme(
        displayLarge: TextStyle(fontSize: 36, height: 1.12, fontWeight: FontWeight.w800, letterSpacing: -1.3, color: HlangColors.ink),
        headlineLarge: TextStyle(fontSize: 30, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: HlangColors.ink),
        headlineMedium: TextStyle(fontSize: 25, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: -0.5, color: HlangColors.ink),
        titleLarge: TextStyle(fontSize: 19, height: 1.25, fontWeight: FontWeight.w700, color: HlangColors.ink),
        titleMedium: TextStyle(fontSize: 16, height: 1.3, fontWeight: FontWeight.w700, color: HlangColors.ink),
        bodyLarge: TextStyle(fontSize: 16, height: 1.5, fontWeight: FontWeight.w400, color: HlangColors.ink),
        bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: HlangColors.secondaryInk),
        bodySmall: TextStyle(fontSize: 12, height: 1.4, color: HlangColors.muted),
        labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
      appBarTheme: const AppBarTheme(backgroundColor: HlangColors.canvas, foregroundColor: HlangColors.ink, elevation: 0, centerTitle: false, surfaceTintColor: Colors.transparent),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF6F8FC),
        hintStyle: const TextStyle(color: HlangColors.muted, fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: HlangColors.blue, width: 1.4)),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: HlangColors.line)),
        margin: EdgeInsets.zero,
      ),
      dividerColor: HlangColors.line,
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: HlangColors.blueSoft,
        height: 72,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
          fontSize: 11,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? HlangColors.blue : HlangColors.muted,
        )),
      ),
    );
  }
}
