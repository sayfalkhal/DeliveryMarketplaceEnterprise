import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/config/environment.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';

/// Connection to a disposable, externally started T060 API fixture.
/// The file contains synthetic session tokens and test identifiers only.
final class CustomerJourneyTestApi {
  CustomerJourneyTestApi._({
    required this.apiUri,
    required this.caPath,
    required this.fixture,
  });

  final Uri apiUri;
  final String caPath;
  final Map<String, dynamic> fixture;

  static CustomerJourneyTestApi? fromEnvironment() {
    final rawUrl = Platform.environment['T060_API_BASE_URL'];
    final ca = Platform.environment['T060_TLS_CA'];
    final fixturePath = Platform.environment['T060_FIXTURE_FILE'];
    if (rawUrl == null && ca == null && fixturePath == null) return null;
    if (rawUrl == null || ca == null || fixturePath == null) {
      throw const FormatException(
        'T060 API URL, TLS CA, and fixture file are all required.',
      );
    }
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const FormatException('T060_API_BASE_URL must be an HTTPS URL.');
    }
    if (!File(ca).existsSync() || !File(fixturePath).existsSync()) {
      throw const FormatException('T060 TLS CA and fixture paths must exist.');
    }
    final decoded = jsonDecode(File(fixturePath).readAsStringSync());
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('T060 fixture must be a JSON object.');
    }
    _requireSession(decoded, 'customerSession');
    _requireSession(decoded, 'otherCustomerSession');
    for (final key in const {
      'customerAccountId',
      'otherCustomerAccountId',
      'addressId',
      'otherAddressId',
      'regionKey',
      'addressLabel',
      'addressText',
      'storeIds',
      'branchIds',
      'storeNameAr',
      'storeNameEn',
      'branchAddressAr',
      'branchAddressEn',
      'productId',
      'offerName',
      'promotionVersionId',
      'couponCode',
      'couponDiscountMinor',
      'customLine',
    }) {
      if (decoded[key] == null)
        throw FormatException('T060 fixture is missing $key.');
    }
    if (decoded['storeIds'] is! List ||
        decoded['branchIds'] is! List ||
        decoded['storeNameAr'] is! List ||
        decoded['storeNameEn'] is! List ||
        decoded['branchAddressAr'] is! List ||
        decoded['branchAddressEn'] is! List ||
        (decoded['storeIds'] as List).length < 2 ||
        (decoded['branchIds'] as List).length < 2 ||
        (decoded['storeIds'] as List).length !=
            (decoded['branchIds'] as List).length ||
        (decoded['storeNameAr'] as List).length < 2 ||
        (decoded['storeNameEn'] as List).length < 2 ||
        (decoded['branchAddressAr'] as List).length < 2 ||
        (decoded['branchAddressEn'] as List).length < 2 ||
        (decoded['storeNameAr'] as List).length !=
            (decoded['storeIds'] as List).length ||
        (decoded['storeNameEn'] as List).length !=
            (decoded['storeIds'] as List).length ||
        (decoded['branchAddressAr'] as List).length !=
            (decoded['branchIds'] as List).length ||
        (decoded['branchAddressEn'] as List).length !=
            (decoded['branchIds'] as List).length ||
        (decoded['storeIds'] as List).toSet().length !=
            (decoded['storeIds'] as List).length ||
        (decoded['branchIds'] as List).toSet().length !=
            (decoded['branchIds'] as List).length ||
        (decoded['storeNameAr'] as List).any((name) => name is! String) ||
        (decoded['storeNameEn'] as List).any((name) => name is! String) ||
        (decoded['branchAddressAr'] as List).any((name) => name is! String) ||
        (decoded['branchAddressEn'] as List).any((name) => name is! String) ||
        (decoded['storeNameAr'] as List).toSet().length !=
            (decoded['storeNameAr'] as List).length ||
        (decoded['storeNameEn'] as List).toSet().length !=
            (decoded['storeNameEn'] as List).length ||
        (decoded['branchAddressAr'] as List).toSet().length !=
            (decoded['branchAddressAr'] as List).length ||
        (decoded['branchAddressEn'] as List).toSet().length !=
            (decoded['branchAddressEn'] as List).length ||
        decoded['productId'] is! int ||
        decoded['addressId'] is! int ||
        decoded['otherAddressId'] is! int ||
        decoded['customerAccountId'] is! int ||
        decoded['otherCustomerAccountId'] is! int ||
        decoded['regionKey'] is! String ||
        decoded['addressLabel'] is! String ||
        decoded['addressText'] is! String ||
        decoded['offerName'] is! String ||
        decoded['promotionVersionId'] is! int ||
        decoded['couponCode'] is! String ||
        (decoded['couponCode'] as String).trim().isEmpty ||
        decoded['couponDiscountMinor'] is! String ||
        int.tryParse(decoded['couponDiscountMinor'] as String) == null ||
        int.parse(decoded['couponDiscountMinor'] as String) <= 0 ||
        decoded['customLine'] is! Map<String, dynamic>) {
      throw const FormatException('T060 fixture has invalid journey fields.');
    }
    return CustomerJourneyTestApi._(apiUri: uri, caPath: ca, fixture: decoded);
  }

  EnvironmentConfig get environment => EnvironmentConfig.fromMap({
    EnvironmentConfig.appEnvKey: 'test',
    EnvironmentConfig.apiBaseUrlKey: apiUri.toString(),
  });

  HttpClient createPinnedClient() => HttpClient(
    context: SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificates(caPath),
  );

  StoredSessionToken session(String key) {
    final value = fixture[key] as Map<String, dynamic>;
    return StoredSessionToken(
      token: value['token'] as String,
      sessionId: value['sessionId'] as int,
      expiresAt: DateTime.parse(value['expiresAt'] as String).toUtc(),
      principalKind: SessionPrincipalKind.customer,
    );
  }

  static void _requireSession(Map<String, dynamic> fixture, String key) {
    final value = fixture[key];
    if (value is! Map<String, dynamic> ||
        value['token'] is! String ||
        (value['token'] as String).isEmpty ||
        value['sessionId'] is! int ||
        value['expiresAt'] is! String) {
      throw FormatException('T060 fixture has an invalid $key.');
    }
  }
}

final class CustomerJourneyMemorySessionStore implements SessionTokenStore {
  CustomerJourneyMemorySessionStore(this.value);
  StoredSessionToken? value;

  @override
  Future<StoredSessionToken?> read() async => value;

  @override
  Future<void> write(StoredSessionToken session) async => value = session;

  @override
  Future<void> clear() async => value = null;
}
