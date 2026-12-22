import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/variants/admin_catalog_variants_panel.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders and updates size/color/flavor variants through CRUD', (
    tester,
  ) async {
    final variants = <int, Map<String, Object?>>{
      1: _variant(1, 42, 'size', 'كبير', 'Large'),
      2: _variant(2, 42, 'color', 'أزرق', 'Blue'),
      3: _variant(3, 42, 'flavor', 'تفاح', 'Apple'),
    };
    final requests = <(String, String, Map<String, dynamic>?)>[];
    final http = _FakeHttpClient((method, uri, headers, bytes) {
      final body = bytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      requests.add((method, uri.path, body));
      if (method == 'GET') {
        return _reply(
          HttpStatus.ok,
          jsonEncode({'variants': variants.values.toList()}),
        );
      }
      if (method == 'POST') {
        final saved = _variant(
          4,
          42,
          body?['variantType'] as String,
          body?['nameAr'] as String,
          body?['nameEn'] as String,
        );
        variants[4] = saved;
        return _reply(HttpStatus.created, jsonEncode({'variant': saved}));
      }
      if (method == 'PUT') {
        final id = int.parse(uri.path.split('/').last);
        final saved = _variant(
          id,
          42,
          body?['variantType'] as String,
          body?['nameAr'] as String,
          body?['nameEn'] as String,
        );
        variants[id] = saved;
        return _reply(HttpStatus.ok, jsonEncode({'variant': saved}));
      }
      if (method == 'DELETE') {
        variants.remove(int.parse(uri.path.split('/').last));
        return _reply(HttpStatus.ok, '{"deleted":true}');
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
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminCatalogVariantsPanel(
                apiClient: api,
                productId: 42,
                canView: true,
                canAdd: true,
                canEdit: true,
                canDelete: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.catalogVariantSize), findsOneWidget);
      expect(find.text('Large'), findsOneWidget);
      expect(find.text('Blue'), findsOneWidget);
      expect(find.text('Apple'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('admin-catalog-variant-create-42')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('admin-catalog-variant-kind')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.catalogVariantFlavor).last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('admin-catalog-variant-name-ar')),
        'مانجو',
      );
      await tester.enterText(
        find.byKey(const Key('admin-catalog-variant-name-en')),
        'Mango',
      );
      await tester.tap(find.byKey(const Key('admin-catalog-variant-save')));
      await tester.pumpAndSettle();
      expect(find.text('Mango'), findsOneWidget);
      expect(requests[1].$3, {
        'variantType': 'flavor',
        'nameAr': 'مانجو',
        'nameEn': 'Mango',
      });

      await tester.tap(find.byKey(const Key('admin-catalog-variant-edit-1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('admin-catalog-variant-name-en')),
        'Small',
      );
      await tester.tap(find.byKey(const Key('admin-catalog-variant-save')));
      await tester.pumpAndSettle();
      expect(find.text('Small'), findsOneWidget);

      await tester.tap(find.byKey(const Key('admin-catalog-variant-delete-4')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, l10n.catalogDeleteVariant),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mango'), findsNothing);
      expect(requests.map((item) => item.$1), ['GET', 'POST', 'PUT', 'DELETE']);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets('shows loading and recoverable error states', (tester) async {
    var calls = 0;
    final firstResponse = Completer<_Reply>();
    final http = _FakeHttpClient((method, uri, headers, bytes) {
      calls++;
      if (calls == 1) {
        return firstResponse.future;
      }
      return _reply(HttpStatus.ok, '{"variants":[]}');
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
          home: Scaffold(
            body: AdminCatalogVariantsPanel(
              apiClient: api,
              productId: 42,
              canView: true,
              canAdd: false,
              canEdit: false,
              canDelete: false,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      firstResponse.complete(
        _reply(HttpStatus.serviceUnavailable, '{"error":"unavailable"}'),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.catalogVariantLoadFailed), findsOneWidget);
      await tester.tap(find.byTooltip(l10n.catalogRetry));
      await tester.pumpAndSettle();
      expect(find.text(l10n.catalogVariantEmpty), findsOneWidget);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });
}

Map<String, Object?> _variant(
  int variantId,
  int productId,
  String variantType,
  String nameAr,
  String nameEn,
) => {
  'variantId': variantId,
  'productId': productId,
  'variantType': variantType,
  'nameAr': nameAr,
  'nameEn': nameEn,
};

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
    token: 'fixture-t035-variant-token',
    sessionId: 35,
    expiresAt: DateTime.now().toUtc().add(const Duration(days: 3650)),
    principalKind: SessionPrincipalKind.employee,
  );
  @override
  Future<void> write(StoredSessionToken session) async {}
}
