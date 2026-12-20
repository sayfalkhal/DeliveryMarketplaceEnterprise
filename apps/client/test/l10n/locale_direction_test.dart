// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:delivery_marketplace_client/main.dart';
import 'package:delivery_marketplace_client/theme/app_theme.dart';

void main() {
  testWidgets('switching English to Arabic updates text and direction', (
    tester,
  ) async {
    await tester.pumpWidget(const DeliveryMarketplaceApp(locale: Locale('en')));
    await tester.pumpAndSettle();

    expect(find.text('Delivery Marketplace'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('Delivery Marketplace'))),
      TextDirection.ltr,
    );
    _expectLocalizationWiring(tester, 'Delivery Marketplace');

    await tester.pumpWidget(const DeliveryMarketplaceApp(locale: Locale('ar')));
    await tester.pumpAndSettle();

    expect(find.text('سوق التوصيل'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('سوق التوصيل'))),
      TextDirection.rtl,
    );
    _expectLocalizationWiring(tester, 'سوق التوصيل');
  });
}

void _expectLocalizationWiring(WidgetTester tester, String localizedTitle) {
  final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
  expect(app.supportedLocales, contains(const Locale('en')));
  expect(app.supportedLocales, contains(const Locale('ar')));
  expect(app.localizationsDelegates, contains(AppLocalizations.delegate));
  expect(app.onGenerateTitle, isNotNull);
  expect(
    app.onGenerateTitle!(tester.element(find.text(localizedTitle))),
    localizedTitle,
  );
  expect(app.theme, same(AppTheme.lightTheme));
  expect(app.darkTheme, same(AppTheme.darkTheme));
}
