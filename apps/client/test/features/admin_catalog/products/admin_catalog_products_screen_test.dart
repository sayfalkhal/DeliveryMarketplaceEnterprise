import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/products/admin_catalog_products_screen.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows loading, retries a failed load, and reports save errors', (
    tester,
  ) async {
    var listRequests = 0;
    final initialResponse = Completer<_Reply>();
    final requests = <(String, String, Map<String, dynamic>?)>[];
    final http = _FakeHttpClient((method, uri, headers, bytes) async {
      final body = bytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      requests.add((method, uri.path, body));
      if (method == 'GET' && uri.path == '/api/admin/catalog/products') {
        listRequests++;
        if (listRequests == 1) return initialResponse.future;
        return _reply(HttpStatus.ok, '{"products":[]}');
      }
      if (method == 'POST' && uri.path == '/api/admin/catalog/products') {
        return _reply(HttpStatus.forbidden, '{"error":"forbidden"}');
      }
      return _reply(HttpStatus.notFound, '{"error":"not_found"}');
    });
    final api = ApiClient(
      baseUri: Uri.parse('http://fixture.test/'),
      tokenStore: _TokenStore(),
      httpClient: http,
    );
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    try {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AdminCatalogProductsScreen(
            apiClient: api,
            canViewProducts: true,
            canAddProduct: true,
            canEditProducts: true,
            canDeleteProducts: true,
            canViewCategories: false,
            canAddCategories: false,
            canEditCategories: false,
            canDeleteCategories: false,
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      initialResponse.complete(
        _reply(HttpStatus.serviceUnavailable, '{"error":"unavailable"}'),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.catalogLoadFailed), findsOneWidget);

      await tester.tap(find.text(l10n.catalogRetry));
      await tester.pumpAndSettle();
      expect(listRequests, 2);
      expect(find.byKey(const Key('admin-catalog-products')), findsOneWidget);
      expect(find.text(l10n.catalogEmpty), findsOneWidget);

      await tester.tap(find.byKey(const Key('admin-catalog-product-create')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('admin-catalog-product-name-ar')),
        'عصير',
      );
      await tester.enterText(
        find.byKey(const Key('admin-catalog-product-name-en')),
        'Juice',
      );
      await tester.enterText(
        find.byKey(const Key('admin-catalog-product-barcode')),
        '001234500067',
      );
      await tester.enterText(
        find.byKey(const Key('admin-catalog-product-internal-code')),
        'JUICE-500',
      );
      await tester.enterText(find.byType(TextFormField).at(5), '10');
      final saveButton = find.byKey(const Key('admin-catalog-product-save'));
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(find.text(l10n.catalogSaveFailed), findsOneWidget);
      expect(
        find.byKey(const Key('admin-catalog-product-form')),
        findsOneWidget,
      );
      expect(requests.last.$3?['barcode'], '001234500067');
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });
}

_Reply _reply(int statusCode, String body) => (
  statusCode: statusCode,
  contentType: 'application/json',
  body: utf8.encode(body),
);

typedef _Reply = ({int statusCode, String contentType, List<int> body});
typedef _Handler = FutureOr<_Reply> Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  List<int> bytes,
);

final class _FakeHttpClient implements HttpClient {
  _FakeHttpClient(this._handler);
  final _Handler _handler;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeRequest(method, url, _handler);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeRequest implements HttpClientRequest {
  _FakeRequest(this.method, this.uri, this._handler);
  final _Handler _handler;
  final _FakeHeaders _headers = _FakeHeaders();
  final BytesBuilder _bytes = BytesBuilder(copy: false);

  @override
  final String method;
  @override
  final Uri uri;
  @override
  HttpHeaders get headers => _headers;
  @override
  void add(List<int> data) => _bytes.add(data);
  @override
  void write(Object? object) => _bytes.add(utf8.encode('$object'));
  @override
  Future<HttpClientResponse> close() async => _FakeResponse(
    await _handler(method, uri, _headers.values, _bytes.takeBytes()),
  );
  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeHeaders implements HttpHeaders {
  final Map<String, String> values = {};
  ContentType? _contentType;
  @override
  ContentType? get contentType => _contentType;
  @override
  set contentType(ContentType? value) {
    _contentType = value;
    if (value != null) values[HttpHeaders.contentTypeHeader] = value.mimeType;
  }

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      values[name.toLowerCase()] = '$value';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _FakeResponse(_Reply reply)
    : statusCode = reply.statusCode,
      _body = reply.body,
      headers = _FakeHeaders()
        ..contentType = ContentType.parse(reply.contentType);
  final List<int> _body;
  @override
  final int statusCode;
  @override
  final HttpHeaders headers;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(_body).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _TokenStore implements SessionTokenStore {
  @override
  Future<void> clear() async {}
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-t034-catalog-token',
    sessionId: 34,
    expiresAt: DateTime.now().toUtc().add(const Duration(days: 3650)),
    principalKind: SessionPrincipalKind.employee,
  );
  @override
  Future<void> write(StoredSessionToken session) async {}
}
