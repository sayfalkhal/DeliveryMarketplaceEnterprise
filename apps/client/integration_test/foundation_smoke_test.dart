import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:delivery_marketplace_client/main.dart';
import 'package:delivery_marketplace_client/theme/app_theme.dart';
import 'package:delivery_marketplace_client/theme/design_tokens.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('foundation shell renders its English title and themes', (
    tester,
  ) async {
    await tester.pumpWidget(const DeliveryMarketplaceApp(locale: Locale('en')));
    await tester.pumpAndSettle();

    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.text('Delivery Marketplace'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.supportedLocales, contains(const Locale('en')));
    expect(app.localizationsDelegates, contains(AppLocalizations.delegate));
    expect(app.theme, same(AppTheme.lightTheme));
    expect(app.darkTheme, same(AppTheme.darkTheme));
    expect(
      app.theme!.colorScheme.primary,
      DesignTokens.lightColorScheme.primary,
    );
    expect(
      app.darkTheme!.colorScheme.primary,
      DesignTokens.darkColorScheme.primary,
    );
    expect(
      app.theme!.textTheme.bodyLarge!.fontSize,
      DesignTokens.textTheme.bodyLarge!.fontSize,
    );
  });
}
