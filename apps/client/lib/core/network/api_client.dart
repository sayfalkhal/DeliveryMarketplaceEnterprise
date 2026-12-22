import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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

  Future<Uint8List> getBytes(String path, {bool authenticated = false}) async {
    final request = await _openRequest(
      'GET',
      path,
      authenticated: authenticated,
      accept: 'image/*',
    );
    final response = await request.close();
    final body = BytesBuilder(copy: false);
    await for (final chunk in response) {
      body.add(chunk);
    }
    final bytes = body.takeBytes();
    if (response.statusCode < HttpStatus.ok ||
        response.statusCode >= HttpStatus.multipleChoices) {
      throw _apiException(response.statusCode, bytes);
    }
    if (response.headers.contentType?.mimeType.startsWith('image/') != true ||
        bytes.isEmpty) {
      throw const ApiProtocolException();
    }
    return bytes;
  }

  Future<Map<String, dynamic>> postBytes(
    String path,
    Uint8List bytes, {
    required String contentType,
    bool authenticated = false,
  }) async {
    final request = await _openRequest(
      'POST',
      path,
      authenticated: authenticated,
      accept: ContentType.json.mimeType,
    );
    request.headers.set(HttpHeaders.contentTypeHeader, contentType);
    request.add(bytes);
    final response = await request.close();
    final responseBody = await utf8.decoder.bind(response).join();
    final decoded = _decodeJsonObject(responseBody);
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

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, Object?>? body,
    required bool authenticated,
  }) async {
    final request = await _openRequest(
      method,
      path,
      authenticated: authenticated,
      accept: ContentType.json.mimeType,
    );
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }

    final response = await request.close();
    final responseBody = await utf8.decoder.bind(response).join();
    final decoded = _decodeJsonObject(responseBody);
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

  Future<HttpClientRequest> _openRequest(
    String method,
    String path, {
    required bool authenticated,
    required String accept,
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
    request.headers.set(HttpHeaders.acceptHeader, accept);
    if (authenticated) {
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${session!.token}',
      );
    }
    return request;
  }

  Map<String, dynamic> _decodeJsonObject(String responseBody) {
    final Object? decoded;
    try {
      decoded = responseBody.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(responseBody);
    } on FormatException {
      throw const ApiProtocolException();
    }
    if (decoded is! Map<String, dynamic>) throw const ApiProtocolException();
    return decoded;
  }

  ApiClientException _apiException(int statusCode, Uint8List responseBody) {
    try {
      final decoded = jsonDecode(utf8.decode(responseBody));
      final code = decoded is Map<String, dynamic> ? decoded['error'] : null;
      throw ApiClientException(
        statusCode: statusCode,
        code: code is String ? code : 'request_failed',
      );
    } on FormatException {
      return ApiClientException(statusCode: statusCode, code: 'request_failed');
    }
  }

  void close({bool force = false}) {
    if (_ownsHttpClient) _httpClient.close(force: force);
  }
}
