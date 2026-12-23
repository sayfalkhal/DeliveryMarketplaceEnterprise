import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/product_media/product_media_panel.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _png = <int>[
  0x89,
  0x50,
  0x4e,
  0x47,
  0x0d,
  0x0a,
  0x1a,
  0x0a,
  0x00,
  0x00,
  0x00,
  0x0d,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1f,
  0x15,
  0xc4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0b,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0xda,
  0x63,
  0xf8,
  0x0f,
  0x00,
  0x01,
  0x01,
  0x01,
  0x00,
  0x18,
  0xdd,
  0x8d,
  0xb0,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4e,
  0x44,
  0xae,
  0x42,
  0x60,
  0x82,
];

void main() {
  testWidgets(
    'loads, uploads, orders, promotes primary, deletes, and toggles visibility',
    (tester) async {
      final metadata = <int, Map<String, Object?>>{
        5: _media(5, 42, 0, true, 64),
        6: _media(6, 42, 1, false, 64),
      };
      final requests = <(String, String, List<int>, Map<String, dynamic>?)>[];
      var nextId = 7;
      var visible = false;
      final http = _FakeHttpClient((method, uri, headers, bytes) {
        final body =
            bytes.isEmpty ||
                headers[HttpHeaders.contentTypeHeader] != 'application/json'
            ? null
            : jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
        requests.add((method, uri.path, bytes, body));
        final responsePath = uri.path;
        if (method == 'GET' &&
            responsePath == '/api/admin/catalog/products/42/media') {
          return _reply(
            HttpStatus.ok,
            jsonEncode({'media': _ordered(metadata)}),
          );
        }
        if (method == 'GET' &&
            responsePath.startsWith('/api/admin/catalog/products/42/media/')) {
          return _image(_png);
        }
        if (method == 'POST' &&
            responsePath == '/api/admin/catalog/products/42/media') {
          final item = _media(
            nextId++,
            42,
            metadata.length,
            false,
            bytes.length,
          );
          metadata[item['mediaId'] as int] = item;
          return _reply(HttpStatus.created, jsonEncode({'media': item}));
        }
        if (method == 'PUT' &&
            responsePath.startsWith('/api/admin/catalog/products/42/media/')) {
          final id = int.parse(responsePath.split('/').last);
          final current = metadata[id]!;
          final position = body?['position'] as int;
          final isPrimary = body?['isPrimary'] as bool;
          if (isPrimary) {
            for (final entry in metadata.entries.toList()) {
              metadata[entry.key] = {
                ...entry.value,
                'isPrimary': entry.key == id,
              };
            }
          }
          metadata[id] = {
            ...current,
            'position': position,
            'isPrimary': isPrimary || current['isPrimary'] as bool,
          };
          return _reply(HttpStatus.ok, jsonEncode({'media': metadata[id]}));
        }
        if (method == 'DELETE' &&
            responsePath.startsWith('/api/admin/catalog/products/42/media/')) {
          metadata.remove(int.parse(responsePath.split('/').last));
          final ordered = _ordered(metadata);
          for (var index = 0; index < ordered.length; index++) {
            final row = ordered[index];
            final id = row['mediaId'] as int;
            metadata[id] = {...row, 'position': index, 'isPrimary': index == 0};
          }
          return _reply(HttpStatus.ok, '{"deleted":true}');
        }
        if (method == 'PATCH' && responsePath.endsWith('/visibility')) {
          visible = body?['isVisible'] as bool;
          return _reply(
            HttpStatus.ok,
            jsonEncode({'productId': 42, 'isVisible': visible}),
          );
        }
        return _reply(HttpStatus.notFound, '{"error":"not_found"}');
      });
      final api = ApiClient(
        baseUri: Uri.parse('http://fixture.test/'),
        tokenStore: _TokenStore(),
        httpClient: http,
      );
      final picker = _Picker(
        () async =>
            ProductImageSelection(Uint8List.fromList(_png), 'image/png'),
      );
      final visibilityChanges = <bool>[];
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      try {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: ProductMediaPanel(
                  apiClient: api,
                  productId: 42,
                  isVisible: false,
                  canView: true,
                  canEdit: true,
                  picker: picker,
                  onVisibilityChanged: visibilityChanges.add,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('admin-product-media-5-delete')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('admin-product-media-6-delete')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const Key('admin-product-42-media-upload')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('admin-product-media-7-delete')),
          findsOneWidget,
        );
        expect(requests.any((request) => request.$1 == 'POST'), isTrue);

        await tester.tap(
          find.byKey(const Key('admin-product-media-6-primary')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('admin-product-media-6-primary')),
          findsOneWidget,
        );
        expect(metadata[6]?['isPrimary'], isTrue);

        await tester.tap(find.byKey(const Key('admin-product-media-7-up')));
        await tester.pumpAndSettle();
        expect(
          metadata[7]?['position'],
          lessThan(metadata[6]?['position'] as int),
        );

        await tester.tap(find.byKey(const Key('admin-product-media-5-delete')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('admin-product-media-5-delete')),
          findsNothing,
        );

        await tester.tap(find.byKey(const Key('admin-product-42-visibility')));
        await tester.pumpAndSettle();
        expect(visible, isTrue);
        expect(visibilityChanges, [true]);
        expect(requests.any((request) => request.$1 == 'PATCH'), isTrue);
        expect(l10n.productMediaTitle, isNotEmpty);
      } finally {
        api.close(force: true);
        http.close(force: true);
      }
    },
  );
}

List<Map<String, Object?>> _ordered(Map<int, Map<String, Object?>> media) =>
    media.values.toList()
      ..sort((a, b) => (a['position'] as int).compareTo(b['position'] as int));

Map<String, Object?> _media(
  int id,
  int productId,
  int position,
  bool primary,
  int size,
) => {
  'mediaId': id,
  'productId': productId,
  'position': position,
  'isPrimary': primary,
  'contentType': 'image/png',
  'sizeBytes': size,
};

_Reply _reply(int statusCode, String body) => (
  statusCode: statusCode,
  contentType: 'application/json',
  body: utf8.encode(body),
);

_Reply _image(List<int> bytes) =>
    (statusCode: HttpStatus.ok, contentType: 'image/png', body: bytes);

typedef _Reply = ({int statusCode, String contentType, List<int> body});
typedef _Handler = _Reply Function(String, Uri, Map<String, String>, List<int>);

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
  Future<HttpClientResponse> close() async =>
      _FakeResponse(_handler(method, uri, _headers.values, _bytes.takeBytes()));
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

final class _Picker implements ProductImagePicker {
  const _Picker(this._pick);
  final Future<ProductImageSelection?> Function() _pick;
  @override
  Future<ProductImageSelection?> pickImage() => _pick();
}

final class _TokenStore implements SessionTokenStore {
  @override
  Future<void> clear() async {}
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-t036-product-media-token',
    sessionId: 36,
    expiresAt: DateTime.now().toUtc().add(const Duration(days: 3650)),
    principalKind: SessionPrincipalKind.employee,
  );
  @override
  Future<void> write(StoredSessionToken session) async {}
}
