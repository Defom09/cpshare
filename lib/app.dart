import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'services/share_controller.dart';

class CpShareApp extends StatelessWidget {
  const CpShareApp({super.key, required this.controller});

  final ShareController controller;

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.fromSeed(
      seedColor: const Color(0xFF85E0C3),
      brightness: Brightness.dark,
      surface: const Color(0xFF10151D),
      primary: const Color(0xFF85E0C3),
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: colors.outlineVariant),
    );
    return MaterialApp(
      title: 'CP Share',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: colors,
        brightness: Brightness.dark,
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF0B1017),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0B1017),
          surfaceTintColor: Colors.transparent,
          centerTitle: false,
          titleTextStyle: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: colors.surface,
          border: border,
          enabledBorder: border,
          contentPadding: const EdgeInsets.all(20),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Color(0xFF10151D),
          height: 76,
        ),
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
        ),
        dividerTheme: DividerThemeData(
          color: colors.outlineVariant.withValues(alpha: .4),
        ),
      ),
      home: HomeScreen(controller: controller),
    );
  }
}
