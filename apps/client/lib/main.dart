import 'dart:io';

import 'package:delivery_marketplace_client/config/environment.dart';
import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/auth/auth_screen.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_catalog_screen.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_catalog_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_service.dart';
import 'package:delivery_marketplace_client/features/customer_orders/customer_order_history_screen.dart';
import 'package:delivery_marketplace_client/features/customer_orders/customer_order_history_service.dart';
import 'package:delivery_marketplace_client/features/customer_orders/customer_order_execution_service.dart';
import 'package:delivery_marketplace_client/features/purchase_change_approval/purchase_change_approval_service.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/feature_copy.dart';
import 'package:delivery_marketplace_client/features/auth/auth_service.dart';
import 'package:delivery_marketplace_client/features/authorizations/admin_shell.dart';
import 'package:delivery_marketplace_client/features/customer_addresses/customer_addresses_screen.dart';
import 'package:delivery_marketplace_client/features/customer_addresses/customer_addresses_service.dart';
import 'package:delivery_marketplace_client/features/customer_addresses/customer_location_provider.dart';
import 'package:delivery_marketplace_client/features/customer_nearby/customer_nearby_screen.dart';
import 'package:delivery_marketplace_client/features/customer_nearby/customer_nearby_service.dart';
import 'package:delivery_marketplace_client/features/sessions/secure_session_token_store.dart';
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
    this.tokenStore,
    this.httpClient,
  });

  final EnvironmentConfig? environmentConfig;
  final Locale? locale;
  final SessionTokenStore? tokenStore;
  final HttpClient? httpClient;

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
      home: _ApplicationShell(
        environmentConfig: environmentConfig ?? EnvironmentConfig.current,
        tokenStore: tokenStore,
        httpClient: httpClient,
      ),
    );
  }
}

final class _ApplicationShell extends StatefulWidget {
  const _ApplicationShell({
    required this.environmentConfig,
    this.tokenStore,
    this.httpClient,
  });

  final EnvironmentConfig environmentConfig;
  final SessionTokenStore? tokenStore;
  final HttpClient? httpClient;

  @override
  State<_ApplicationShell> createState() => _ApplicationShellState();
}

final class _ApplicationShellState extends State<_ApplicationShell> {
  late final SessionTokenStore _tokenStore;
  late final ApiClient _apiClient;
  late final AuthService _authService;
  late final Future<StoredSessionToken?> _initialSession;
  StoredSessionToken? _session;
  bool _initialReadComplete = false;

  @override
  void initState() {
    super.initState();
    _tokenStore = widget.tokenStore ?? SecureSessionTokenStore();
    _apiClient = ApiClient(
      baseUri: widget.environmentConfig.apiBaseUrl,
      tokenStore: _tokenStore,
      httpClient: widget.httpClient,
    );
    _authService = AuthService(apiClient: _apiClient, tokenStore: _tokenStore);
    _initialSession = _readInitialSession();
  }

  Future<StoredSessionToken?> _readInitialSession() async {
    try {
      final stored = await _tokenStore.read();
      if (stored == null || !stored.expiresAt.isAfter(DateTime.now().toUtc())) {
        await _tokenStore.clear();
        return null;
      }
      return stored;
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _apiClient.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<StoredSessionToken?>(
    future: _initialSession,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (!_initialReadComplete) {
        _session = snapshot.data;
        _initialReadComplete = true;
      }
      if (_session != null) {
        if (_session!.principalKind == SessionPrincipalKind.employee) {
          return AdminShell(
            key: const ValueKey('employee-admin-shell'),
            apiClient: _apiClient,
            tokenStore: _tokenStore,
            onSignedOut: (_) => setState(() => _session = null),
          );
        }
        return _CustomerShell(
          apiClient: _apiClient,
          tokenStore: _tokenStore,
          onSignedOut: (_) => setState(() => _session = null),
        );
      }
      return AuthScreen(
        key: const ValueKey('auth-screen'),
        authService: _authService,
        onAuthenticated: (session) => setState(() => _session = session),
      );
    },
  );
}

final class _CustomerShell extends StatefulWidget {
  const _CustomerShell({
    required this.apiClient,
    required this.tokenStore,
    required this.onSignedOut,
  });

  final ApiClient apiClient;
  final SessionTokenStore tokenStore;
  final ValueChanged<StoredSessionToken> onSignedOut;

  @override
  State<_CustomerShell> createState() => _CustomerShellState();
}

final class _CustomerShellState extends State<_CustomerShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          CustomerCatalogScreen(
            key: const ValueKey('active-customer-catalog-screen'),
            service: CustomerCatalogService(widget.apiClient),
            addressesService: CustomerAddressesService(widget.apiClient),
            tokenStore: widget.tokenStore,
            onSignedOut: widget.onSignedOut,
          ),
          CustomerAddressesScreen(
            key: const ValueKey('active-customer-addresses-screen'),
            service: CustomerAddressesService(widget.apiClient),
            locationProvider: const GeolocatorCustomerLocationProvider(),
          ),
          CustomerNearbyScreen(
            key: const ValueKey('active-customer-nearby-screen'),
            service: CustomerNearbyService(widget.apiClient),
          ),
          CustomerOrderHistoryScreen(
            key: const ValueKey('active-customer-order-history-screen'),
            service: CustomerOrderHistoryService(widget.apiClient),
            cartService: CustomerCartService(widget.apiClient),
            executionService: CustomerOrderExecutionService(widget.apiClient),
            purchaseChangeApprovalService: PurchaseChangeApprovalService(
              widget.apiClient,
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        key: const Key('customer-home-navigation'),
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) =>
            setState(() => _selectedIndex = index),
        destinations: [
          NavigationDestination(
            key: const Key('customer-navigation-catalog'),
            icon: const Icon(Icons.storefront_outlined),
            selectedIcon: const Icon(Icons.storefront),
            label: l10n.customerCatalogTitle,
          ),
          NavigationDestination(
            key: const Key('customer-navigation-addresses'),
            icon: const Icon(Icons.location_on_outlined),
            selectedIcon: const Icon(Icons.location_on),
            label: l10n.customerAddressesNavigation,
          ),
          NavigationDestination(
            key: const Key('customer-navigation-nearby'),
            icon: const Icon(Icons.near_me_outlined),
            selectedIcon: const Icon(Icons.near_me),
            label: l10n.customerNearbyTitle,
          ),
          NavigationDestination(
            key: const Key('customer-navigation-order-history'),
            icon: const Icon(Icons.receipt_long_outlined),
            selectedIcon: const Icon(Icons.receipt_long),
            label: featureCopy(context, 'Orders', 'الطلبات'),
          ),
        ],
      ),
    );
  }
}
