// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'design_tokens.dart';

abstract final class AppTheme {
  static final ThemeData lightTheme = ThemeData(
    useMaterial3: true,
    colorScheme: DesignTokens.lightColorScheme,
    textTheme: DesignTokens.textTheme,
  );

  static final ThemeData darkTheme = ThemeData(
    useMaterial3: true,
    colorScheme: DesignTokens.darkColorScheme,
    textTheme: DesignTokens.textTheme,
  );
}
