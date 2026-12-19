import 'package:delivery_marketplace_client/config/environment.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:delivery_marketplace_client/theme/app_theme.dart';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

void main() {
  runApp(DeliveryMarketplaceApp(environmentConfig: EnvironmentConfig.current));
}

class DeliveryMarketplaceApp extends StatelessWidget {
  const DeliveryMarketplaceApp({
    super.key,
    this.environmentConfig,
    this.locale,
  });

  final EnvironmentConfig? environmentConfig;
  final Locale? locale;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Delivery Marketplace',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(child: Text(AppLocalizations.of(context)!.appTitle)),
        ),
      ),
    );
  }
}
