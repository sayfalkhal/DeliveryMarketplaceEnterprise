// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delivery_marketplace_client/main.dart';
import 'package:delivery_marketplace_client/theme/app_theme.dart';
import 'package:delivery_marketplace_client/theme/design_tokens.dart';

void main() {
  group('DesignTokens spacing', () {
    test('exposes the ordered spacing scale in logical pixels', () {
      expect(
        <double>[
          DesignTokens.spacingXs,
          DesignTokens.spacingSm,
          DesignTokens.spacingMd,
          DesignTokens.spacingLg,
          DesignTokens.spacingXl,
          DesignTokens.spacing2Xl,
          DesignTokens.spacing3Xl,
          DesignTokens.spacing4Xl,
        ],
        <double>[4, 8, 12, 16, 24, 32, 48, 64],
      );
    });
  });

  group('DesignTokens typography', () {
    test('provides readable Material text roles without fixed colors', () {
      final textTheme = DesignTokens.textTheme;

      expect(textTheme.displayMedium?.fontSize, 45);
      expect(textTheme.headlineLarge?.fontSize, 32);
      expect(textTheme.headlineMedium?.fontSize, 28);
      expect(textTheme.titleLarge?.fontSize, 22);
      expect(textTheme.titleMedium?.fontSize, 16);
      expect(textTheme.bodyLarge?.fontSize, 16);
      expect(textTheme.bodyMedium?.fontSize, 14);
      expect(textTheme.bodySmall?.fontSize, 12);
      expect(textTheme.labelLarge?.fontSize, 14);

      expect(textTheme.bodyLarge?.height, 1.5);
      expect(textTheme.bodyMedium?.height, 1.43);
      expect(textTheme.bodyLarge?.color, isNull);
      expect(textTheme.bodyMedium?.color, isNull);
    });
  });

  group('AppTheme', () {
    test('connects Material 3 themes to the matching design tokens', () {
      final lightTheme = AppTheme.lightTheme;
      final darkTheme = AppTheme.darkTheme;

      // ignore: deprecated_member_use
      expect(lightTheme.useMaterial3, isTrue);
      // ignore: deprecated_member_use
      expect(darkTheme.useMaterial3, isTrue);
      expect(lightTheme.brightness, Brightness.light);
      expect(darkTheme.brightness, Brightness.dark);
      expect(lightTheme.colorScheme, DesignTokens.lightColorScheme);
      expect(darkTheme.colorScheme, DesignTokens.darkColorScheme);

      _expectTokenTextStyle(
        'light bodyLarge',
        lightTheme.textTheme.bodyLarge,
        DesignTokens.textTheme.bodyLarge,
      );
      _expectTokenTextStyle(
        'light titleLarge',
        lightTheme.textTheme.titleLarge,
        DesignTokens.textTheme.titleLarge,
      );
      _expectTokenTextStyle(
        'dark bodyLarge',
        darkTheme.textTheme.bodyLarge,
        DesignTokens.textTheme.bodyLarge,
      );
      _expectTokenTextStyle(
        'dark titleLarge',
        darkTheme.textTheme.titleLarge,
        DesignTokens.textTheme.titleLarge,
      );

      final lightBodyColor = lightTheme.textTheme.bodyLarge?.color;
      final darkBodyColor = darkTheme.textTheme.bodyLarge?.color;
      expect(lightBodyColor, isNotNull);
      expect(darkBodyColor, isNotNull);
      expect(lightBodyColor, isNot(darkBodyColor));
    });

    testWidgets('DeliveryMarketplaceApp installs both themes', (tester) async {
      await tester.pumpWidget(const DeliveryMarketplaceApp());

      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.theme, same(AppTheme.lightTheme));
      expect(app.darkTheme, same(AppTheme.darkTheme));
      expect(app.themeMode, ThemeMode.system);
    });
  });

  group('DesignTokens color contrast', () {
    test('core text colors meet WCAG AA in both theme schemes', () {
      _expectTextContrast('light', DesignTokens.lightColorScheme);
      _expectTextContrast('dark', DesignTokens.darkColorScheme);
    });
  });
}

void _expectTokenTextStyle(String role, TextStyle? resolved, TextStyle? token) {
  expect(resolved, isNotNull, reason: '$role should be present in ThemeData.');
  expect(token, isNotNull, reason: '$role should have a design token.');
  final resolvedStyle = resolved!;
  final tokenStyle = token!;
  expect(
    resolvedStyle.fontSize,
    tokenStyle.fontSize,
    reason: '$role font size',
  );
  expect(
    resolvedStyle.fontWeight,
    tokenStyle.fontWeight,
    reason: '$role font weight',
  );
  expect(resolvedStyle.height, tokenStyle.height, reason: '$role line height');
  expect(
    resolvedStyle.letterSpacing,
    tokenStyle.letterSpacing,
    reason: '$role letter spacing',
  );
}

void _expectTextContrast(String name, ColorScheme scheme) {
  final pairs = <(String, Color, Color)>[
    ('surface', scheme.onSurface, scheme.surface),
    ('primary', scheme.onPrimary, scheme.primary),
    ('secondary', scheme.onSecondary, scheme.secondary),
    ('error', scheme.onError, scheme.error),
  ];

  for (final (role, foreground, background) in pairs) {
    expect(
      _contrastRatio(foreground, background),
      greaterThanOrEqualTo(4.5),
      reason: '$name $role text must meet WCAG AA contrast for normal text.',
    );
  }
}

double _contrastRatio(Color first, Color second) {
  final firstLuminance = first.computeLuminance();
  final secondLuminance = second.computeLuminance();
  final lighter = firstLuminance > secondLuminance
      ? firstLuminance
      : secondLuminance;
  final darker = firstLuminance > secondLuminance
      ? secondLuminance
      : firstLuminance;
  return (lighter + 0.05) / (darker + 0.05);
}
