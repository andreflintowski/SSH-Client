import 'package:flutter/material.dart';

String copy(String en, String ru) =>
    WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'ru'
    ? ru
    : en;

ThemeData finish(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final base = dark ? const Color(0xff090a0d) : const Color(0xfff1f2f6);
  final panel = dark ? const Color(0xff141519) : Colors.white;
  final accent = dark ? const Color(0xffe6e9f2) : const Color(0xff22252f);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff6a7083),
        brightness: brightness,
        dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
      ).copyWith(
        surface: panel,
        primary: accent,
        onPrimary: base,
        surfaceContainerHighest: dark
            ? const Color(0xff222328)
            : const Color(0xffe3e5ec),
        outlineVariant: dark
            ? const Color(0xff292b32)
            : const Color(0xffdcdee6),
      );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: base,
    appBarTheme: AppBarTheme(
      backgroundColor: base,
      centerTitle: true,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontWeight: FontWeight.w600,
        fontSize: 19,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: accent,
      foregroundColor: base,
      elevation: 0,
      shape: const CircleBorder(),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
  );
}

class SessionTitle extends StatelessWidget {
  final String name, mode;
  const SessionTitle(this.name, this.mode, {super.key});
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(name, maxLines: 1),
        Text(
          mode,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    ),
  );
}
