import 'package:flutter/material.dart';

ThemeData _theme(Brightness b) => ThemeData(
  colorSchemeSeed: Colors.teal,
  brightness: b,
  useMaterial3: true,
);

final ThemeData lightTheme = _theme(Brightness.light);
final ThemeData darkTheme = _theme(Brightness.dark);
