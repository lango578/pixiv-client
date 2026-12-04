import 'package:flutter/material.dart';

/// 仿 Pixiv 官方手机版视觉：蓝白主色、圆角卡片、轻量阴影。
class AppTheme {
  static const primary = Color(0xFF0096FA);
  static const primaryDark = Color(0xFF0079CC);
  static const background = Color(0xFFFFFFFF);
  static const scaffold = Color(0xFFF7F8FA);
  static const text = Color(0xFF1F2329);
  static const subtext = Color(0xFF8A94A6);
  static const divider = Color(0xFFEEF0F3);

  static ThemeData light() => ThemeData(
        useMaterial3: true,
        primaryColor: primary,
        colorScheme: ColorScheme.fromSeed(
          seedColor: primary,
          primary: primary,
          secondary: primaryDark,
          surface: background,
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: scaffold,
        fontFamily: 'System',
        appBarTheme: const AppBarTheme(
          backgroundColor: background,
          foregroundColor: text,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          titleTextStyle: TextStyle(
            color: text,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
          iconTheme: IconThemeData(color: text),
        ),
        bottomNavigationBarTheme: const BottomNavigationBarThemeData(
          backgroundColor: background,
          selectedItemColor: primary,
          unselectedItemColor: subtext,
          type: BottomNavigationBarType.fixed,
          elevation: 8,
          selectedLabelStyle: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          unselectedLabelStyle: TextStyle(fontSize: 11),
        ),
        cardTheme: CardThemeData(
          color: background,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: primary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(22)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          ),
        ),
        dividerTheme: const DividerThemeData(color: divider, thickness: 1),
      );
}
