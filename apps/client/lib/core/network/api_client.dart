import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/session/session_token_store.dart';

final class ApiClientException implements Exception {
  const ApiClientException({required this.statusCode, required this.code});

  final int statusCode;
  final String code;

  @override
  String toString() => 'ApiClientException($statusCode, $code)';
}

final class ApiProtocolException implements Exception {
  const ApiProtocolException();
}

final class SessionRequiredException implements Exception {
  const SessionRequiredException();
}

/// Small JSON HTTP client for the backend API. Authenticated requests read the
/// current bearer token from the secure session store at request time.
final class ApiClient {
  ApiClient({
    required this.baseUri,
    required SessionTokenStore tokenStore,
    HttpClient? httpClient,
  }) : _tokenStore = tokenStore,
       _httpClient = httpClient ?? HttpClient(),
       _ownsHttpClient = httpClient == null {
    if (!baseUri.hasScheme ||
        !const {'http', 'https'}.contains(baseUri.scheme) ||
        baseUri.host.isEmpty ||
        baseUri.userInfo.isNotEmpty ||
        baseUri.hasQuery ||
        baseUri.hasFragment) {
      throw ArgumentError.value(baseUri, 'baseUri', 'must be an HTTP(S) URI');
    }
  }

  final Uri baseUri;
  final SessionTokenStore _tokenStore;
  final HttpClient _httpClient;
  final bool _ownsHttpClient;

  Future<Map<String, dynamic>> getJson(
    String path, {
    bool authenticated = false,
  }) => _send('GET', path, authenticated: authenticated);

  Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, Object?> body, {
    bool authenticated = false,
  }) => _send('POST', path, body: body, authenticated: authenticated);

  Future<Map<String, dynamic>> putJson(
    String path,
    Map<String, Object?> body, {
    bool authenticated = false,
  }) => _send('PUT', path, body: body, authenticated: authenticated);

  Future<Map<String, dynamic>> patchJson(
    String path,
    Map<String, Object?> body, {
    bool authenticated = false,
  }) => _send('PATCH', path, body: body, authenticated: authenticated);

  Future<Map<String, dynamic>> deleteJson(
    String path, {
    bool authenticated = false,
  }) => _send('DELETE', path, authenticated: authenticated);

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, Object?>? body,
    required bool authenticated,
  }) async {
    final basePath = baseUri.path.endsWith('/')
        ? baseUri.path
        : '${baseUri.path}/';
    final normalizedBaseUri = baseUri.replace(path: basePath);
    final relativePath = path.startsWith('/') ? path.substring(1) : path;
    final uri = normalizedBaseUri.resolve(relativePath);
    final session = authenticated ? await _tokenStore.read() : null;
    if (authenticated && (session == null || session.token.trim().isEmpty)) {
      throw const SessionRequiredException();
    }
    if (authenticated && !session!.expiresAt.isAfter(DateTime.now().toUtc())) {
      await _tokenStore.clear();
      throw const SessionRequiredException();
    }
    final request = await _httpClient.openUrl(method, uri);
    request.headers.set(HttpHeaders.acceptHeader, ContentType.json.mimeType);
    if (authenticated) {
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${session!.token}',
      );
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }

    final response = await request.close();
    final responseBody = await utf8.decoder.bind(response).join();
    final Object? decoded;
    try {
      decoded = responseBody.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(responseBody);
    } on FormatException {
      throw const ApiProtocolException();
    }
    if (decoded is! Map<String, dynamic>) throw const ApiProtocolException();
    if (response.statusCode < HttpStatus.ok ||
        response.statusCode >= HttpStatus.multipleChoices) {
      final code = decoded['error'];
      throw ApiClientException(
        statusCode: response.statusCode,
        code: code is String ? code : 'request_failed',
      );
    }
    return decoded;
  }

  void close({bool force = false}) {
    if (_ownsHttpClient) _httpClient.close(force: force);
  }
}
