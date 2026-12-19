import 'package:delivery_marketplace_client/config/environment.dart';
import 'package:delivery_marketplace_client/theme/app_theme.dart';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

void main() {
  runApp(DeliveryMarketplaceApp(environmentConfig: EnvironmentConfig.current));
}

class DeliveryMarketplaceApp extends StatelessWidget {
  const DeliveryMarketplaceApp({super.key, this.environmentConfig});

  final EnvironmentConfig? environmentConfig;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Delivery Marketplace',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      home: const Scaffold(body: SizedBox.shrink()),
    );
  }
}
