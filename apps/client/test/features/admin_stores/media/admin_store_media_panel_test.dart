import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_stores/media/admin_store_media_panel.dart';
import 'package:delivery_marketplace_client/features/admin_stores/media/store_media_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _pngBytes = <int>[
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
  0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
  0x89, 0x00, 0x00, 0x00, 0x0b, 0x49, 0x44, 0x41,
  0x54, 0x78, 0xda, 0x63, 0xf8, 0x0f, 0x00, 0x01,
  0x01, 0x01, 0x00, 0x18, 0xdd, 0x8d, 0xb0, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae,
  0x42, 0x60, 0x82,
];

void main() {
  testWidgets('shows progress during upload and keeps logo/cover independent', (
    tester,
  ) async {
    final storedBytes = <String, Uint8List>{};
    final http = _MediaHttpClient((method, uri, headers, bytes) {
      final kind = uri.path.split('/').last;
      if (method == 'GET') {
        final value = storedBytes[kind];
        return value == null
            ? (statusCode: HttpStatus.notFound, type: 'application/json', body: utf8.encode('{"error":"not_found"}'))
            : (statusCode: HttpStatus.ok, type: 'image/png', body: value);
      }
      if (method == 'POST') {
        storedBytes[kind] = Uint8List.fromList(bytes);
        return (
          statusCode: HttpStatus.ok,
          type: 'application/json',
          body: utf8.encode('{"media":{"contentType":"image/png","sizeBytes":${bytes.length}}}'),
        );
      }
      if (method == 'DELETE') {
        storedBytes.remove(kind);
        return (statusCode: HttpStatus.ok, type: 'application/json', body: utf8.encode('{"deleted":true}'));
      }
      return (statusCode: HttpStatus.forbidden, type: 'application/json', body: utf8.encode('{"error":"forbidden"}'));
    });
    final api = _api(http);
    final pendingPick = Completer<StoreMediaSelection?>();
    final picker = _Picker(() => pendingPick.future);
    try {
      await tester.pumpWidget(_app(api, picker));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin-store-media-logo-empty')), findsOneWidget);
      expect(find.byKey(const Key('admin-store-media-cover-empty')), findsOneWidget);

      await tester.tap(find.byKey(const Key('admin-store-media-logo-upload')));
      await tester.pump();
      expect(find.byKey(const Key('admin-store-media-logo-progress')), findsOneWidget);
      expect(find.byKey(const Key('admin-store-media-cover-progress')), findsNothing);

      pendingPick.complete(
        StoreMediaSelection(
          name: 'fixture.png',
          bytes: Uint8List.fromList(_pngBytes),
          mimeType: 'image/png',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin-store-media-logo-preview')), findsOneWidget);
      expect(find.byKey(const Key('admin-store-media-cover-empty')), findsOneWidget);
      expect(storedBytes.keys, {'logo'});

      await tester.tap(find.byKey(const Key('admin-store-media-logo-delete')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin-store-media-logo-empty')), findsOneWidget);
      expect(find.byKey(const Key('admin-store-media-cover-empty')), findsOneWidget);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });

  testWidgets('shows a localized upload error without blocking the panel', (
    tester,
  ) async {
    final http = _MediaHttpClient((method, uri, headers, bytes) {
      if (method == 'GET') {
        return (statusCode: HttpStatus.notFound, type: 'application/json', body: utf8.encode('{"error":"not_found"}'));
      }
      if (method == 'POST') {
        return (statusCode: HttpStatus.requestEntityTooLarge, type: 'application/json', body: utf8.encode('{"error":"file_too_large"}'));
      }
      return (statusCode: HttpStatus.ok, type: 'application/json', body: utf8.encode('{}'));
    });
    final api = _api(http);
    final picker = _Picker(() async => StoreMediaSelection(
      name: 'fixture.png', bytes: Uint8List.fromList(_pngBytes), mimeType: 'image/png',
    ));
    try {
      await tester.pumpWidget(_app(api, picker));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('admin-store-media-cover-upload')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin-store-media-cover-error')), findsOneWidget);
      expect(find.byKey(const Key('admin-store-media-logo-empty')), findsOneWidget);
      expect(find.byKey(const Key('admin-store-media-cover-progress')), findsNothing);
    } finally {
      api.close(force: true);
      http.close(force: true);
    }
  });
}

ApiClient _api(HttpClient client) => ApiClient(
  baseUri: Uri.parse('http://fixture.test/'),
  tokenStore: _MemoryTokenStore(),
  httpClient: client,
);

Widget _app(ApiClient api, StoreMediaPicker picker) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: AdminStoreMediaPanel(
      storeId: 33,
      service: StoreMediaService(api),
      canEdit: true,
      picker: picker,
    ),
  ),
);

final class _MemoryTokenStore implements SessionTokenStore {
  static final _session = StoredSessionToken(
    token: 'fixture-media-admin-token',
    sessionId: 77,
    expiresAt: DateTime.utc(2099),
    principalKind: SessionPrincipalKind.employee,
  );
  @override
  Future<void> clear() async {}
  @override
  Future<StoredSessionToken?> read() async => _session;
  @override
  Future<void> write(StoredSessionToken token) async {}
}

final class _Picker implements StoreMediaPicker {
  const _Picker(this._pick);
  final Future<StoreMediaSelection?> Function() _pick;
  @override
  Future<StoreMediaSelection?> pickImage() => _pick();
}

typedef _MediaReply = ({int statusCode, String type, List<int> body});
typedef _MediaHandler = _MediaReply Function(String, Uri, Map<String, String>, List<int>);

final class _MediaHttpClient implements HttpClient {
  _MediaHttpClient(this._handler);
  final _MediaHandler _handler;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async => _MediaRequest(method, url, _handler);
  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _MediaRequest implements HttpClientRequest {
  _MediaRequest(this.method, this.uri, this._handler);
  final _MediaHandler _handler;
  final _Headers _headers = _Headers();
  final _bytes = BytesBuilder(copy: false);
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
  Future<HttpClientResponse> close() async {
    final reply = _handler(method, uri, _headers.values, _bytes.takeBytes());
    return _MediaResponse(reply);
  }
  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Headers implements HttpHeaders {
  final values = <String, String>{};
  ContentType? _contentType;
  @override
  ContentType? get contentType => _contentType;
  @override
  set contentType(ContentType? value) {
    _contentType = value;
    if (value != null) values[HttpHeaders.contentTypeHeader] = value.mimeType;
  }
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) => values[name.toLowerCase()] = '$value';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _MediaResponse extends Stream<List<int>> implements HttpClientResponse {
  _MediaResponse(_MediaReply reply)
    : statusCode = reply.statusCode,
      _body = reply.body,
      headers = _Headers()..contentType = ContentType.parse(reply.type);
  final List<int> _body;
  @override
  final int statusCode;
  @override
  final HttpHeaders headers;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {Function? onError, void Function()? onDone, bool? cancelOnError,
  }) => Stream<List<int>>.value(_body).listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
