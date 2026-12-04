import 'package:flutter/material.dart';

import 'ui/scenario_select_screen.dart';

void main() {
  runApp(const HistoriaApp());
}

class HistoriaApp extends StatelessWidget {
  const HistoriaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Historia',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B111A),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFD97706),
          secondary: Color(0xFF3B82F6),
          surface: Color(0xFF111827),
        ),
      ),
      home: const ScenarioSelectScreen(),
    );
  }
}
