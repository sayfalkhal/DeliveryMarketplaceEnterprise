import 'package:delivery_marketplace_client/config/environment.dart';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

void main() {
  runApp(
    DeliveryMarketplaceApp(environmentConfig: EnvironmentConfig.current),
  );
}

class DeliveryMarketplaceApp extends StatelessWidget {
  const DeliveryMarketplaceApp({super.key, this.environmentConfig});

  final EnvironmentConfig? environmentConfig;

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Delivery Marketplace',
      home: Scaffold(body: SizedBox.shrink()),
    );
  }
}
