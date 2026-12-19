// ignore: deprecated_member_use
import 'package:flutter/material.dart';

void main() {
  runApp(const DeliveryMarketplaceApp());
}

class DeliveryMarketplaceApp extends StatelessWidget {
  const DeliveryMarketplaceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Delivery Marketplace',
      home: Scaffold(body: SizedBox.shrink()),
    );
  }
}
