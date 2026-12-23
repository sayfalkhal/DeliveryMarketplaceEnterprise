import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/config/environment.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';

/// Environment-backed connection to the disposable, HTTPS T050 test API.
/// The API and seed helper run outside the Flutter test process. No fake
/// HttpServer or production account data is used here.
final class PricingAdminTestApi {
  PricingAdminTestApi._({
    required this.apiUri,
    required this.caPath,
    required this.fixture,
  });

  final Uri apiUri;
  final String caPath;
  final Map<String, dynamic> fixture;

  static PricingAdminTestApi? fromEnvironment() {
    final rawUrl = Platform.environment['T050_API_URL'];
    final ca = Platform.environment['T050_TLS_CA'];
    final fixturePath = Platform.environment['T050_FIXTURE_FILE'];
    if (rawUrl == null || ca == null || fixturePath == null) return null;
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const FormatException('T050_API_URL must be an HTTPS URL.');
    }
    if (!File(ca).existsSync() || !File(fixturePath).existsSync()) {
      throw const FormatException(
        'T050_TLS_CA and T050_FIXTURE_FILE must point to test fixture files.',
      );
    }
    final decoded = jsonDecode(File(fixturePath).readAsStringSync());
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('T050 fixture must be a JSON object.');
    }
    _requireSession(decoded, 'managerSession', SessionPrincipalKind.employee);
    _requireSession(decoded, 'reviewerSession', SessionPrincipalKind.employee);
    _requireSession(decoded, 'customerSession', SessionPrincipalKind.customer);
    for (final key in const {
      'promotionDraftVersionId',
      'fxDraftVersionId',
      'couponId',
      'couponCode',
      'couponOperationReference',
      'customerPoints',
      'customerEntryReference',
    }) {
      if (decoded[key] == null) {
        throw FormatException('T050 fixture is missing $key.');
      }
    }
    return PricingAdminTestApi._(apiUri: uri, caPath: ca, fixture: decoded);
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
      principalKind: key == 'customerSession'
          ? SessionPrincipalKind.customer
          : SessionPrincipalKind.employee,
    );
  }

  Future<Map<String, dynamic>> getJson(
    HttpClient client,
    String path, {
    required String token,
  }) async {
    final uri = apiUri.resolve(path.startsWith('/') ? path.substring(1) : path);
    final request = await client.getUrl(uri);
    request.headers.set(HttpHeaders.acceptHeader, ContentType.json.mimeType);
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('T050 test API GET returned ${response.statusCode}.');
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('T050 test API response is not an object.');
    }
    return decoded;
  }

  static void _requireSession(
    Map<String, dynamic> fixture,
    String key,
    SessionPrincipalKind expectedKind,
  ) {
    final value = fixture[key];
    if (value is! Map<String, dynamic> ||
        value['token'] is! String ||
        (value['token'] as String).isEmpty ||
        value['sessionId'] is! int ||
        value['expiresAt'] is! String ||
        (key == 'customerSession') !=
            (expectedKind == SessionPrincipalKind.customer)) {
      throw FormatException('T050 fixture has an invalid $key object.');
    }
  }
}

final class PricingAdminMemorySessionStore implements SessionTokenStore {
  PricingAdminMemorySessionStore(this.value);
  StoredSessionToken? value;

  @override
  Future<StoredSessionToken?> read() async => value;

  @override
  Future<void> write(StoredSessionToken session) async => value = session;

  @override
  Future<void> clear() async => value = null;
}
