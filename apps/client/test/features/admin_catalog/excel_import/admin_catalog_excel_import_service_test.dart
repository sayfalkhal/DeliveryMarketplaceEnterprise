import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/excel_import/admin_catalog_excel_import_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'sends raw XLSX bytes to preview and commit and parses response',
    () async {
      final captured = <(String, String, String?, List<int>)>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sub = server.listen((request) async {
        final body = await request
            .fold<BytesBuilder>(
              BytesBuilder(copy: false),
              (builder, bytes) => builder..add(bytes),
            )
            .then((builder) => builder.takeBytes());
        captured.add((
          request.method,
          request.uri.path,
          request.headers.contentType?.mimeType,
          body,
        ));
        request.response.headers.contentType = ContentType.json;
        if (request.uri.path.endsWith('/preview')) {
          request.response.write(
            jsonEncode({
              'totalRows': 2,
              'validRows': 1,
              'rows': [
                {
                  'rowNumber': 2,
                  'barcode': '0000123',
                  'nameAr': 'منتج',
                  'nameEn': 'Product',
                  'categoryId': 7,
                  'branchId': 8,
                  'internalCode': null,
                  'description': null,
                  'subcategoryId': null,
                  'prices': [
                    {
                      'currency': 'USD',
                      'originalMinor': 115,
                      'discountedMinor': null,
                    },
                    {
                      'currency': 'LBP',
                      'originalMinor': 100000,
                      'discountedMinor': null,
                    },
                  ],
                },
              ],
              'errors': [],
            }),
          );
        } else {
          request.response.statusCode = HttpStatus.created;
          request.response.write(
            jsonEncode({
              'createdProducts': 1,
              'createdBranchItems': 2,
              'importReference': 'xlsx:${List.filled(64, 'a').join()}',
            }),
          );
        }
        await request.response.close();
      });
      final http = HttpClient();
      final service = AdminCatalogExcelImportService(
        ApiClient(
          baseUri: Uri(
            scheme: 'http',
            host: server.address.address,
            port: server.port,
          ),
          tokenStore: _TokenStore(),
          httpClient: http,
        ),
      );
      final fixture = Uint8List.fromList([0x50, 0x4b, 0x03, 0x04, 1, 2, 3]);
      try {
        final preview = await service.preview(fixture);
        expect(preview.totalRows, 2);
        expect(preview.rows.single.barcode, '0000123');
        expect(preview.rows.single.prices.map((price) => price.originalMinor), [
          115,
          100000,
        ]);
        final result = await service.commit(fixture);
        expect(result.createdProducts, 1);
        expect(result.createdBranchItems, 2);
        expect(result.importReference, startsWith('xlsx:'));
        expect(captured.map((entry) => entry.$2), [
          '/api/admin/catalog/excel-import/preview',
          '/api/admin/catalog/excel-import/commit',
        ]);
        for (final request in captured) {
          expect(request.$1, 'POST');
          expect(request.$3, catalogExcelContentType);
          expect(request.$4, fixture);
        }
      } finally {
        http.close(force: true);
        await sub.cancel();
        await server.close(force: true);
      }
    },
  );

  test('rejects empty and oversized files before HTTP', () async {
    var requests = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final sub = server.listen((request) async {
      requests++;
      await request.response.close();
    });
    final http = HttpClient();
    final service = AdminCatalogExcelImportService(
      ApiClient(
        baseUri: Uri(
          scheme: 'http',
          host: server.address.address,
          port: server.port,
        ),
        tokenStore: _TokenStore(),
        httpClient: http,
      ),
    );
    try {
      await expectLater(
        service.preview(Uint8List(0)),
        throwsA(isA<ApiProtocolException>()),
      );
      await expectLater(
        service.commit(Uint8List(catalogExcelMaximumBytes + 1)),
        throwsA(isA<ApiProtocolException>()),
      );
      expect(requests, 0);
    } finally {
      http.close(force: true);
      await sub.cancel();
      await server.close(force: true);
    }
  });

  test(
    'propagates a failed commit and succeeds when the caller retries',
    () async {
      var attempts = 0;
      final receivedBodies = <List<int>>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sub = server.listen((request) async {
        final body = await request
            .fold<BytesBuilder>(
              BytesBuilder(copy: false),
              (builder, chunk) => builder..add(chunk),
            )
            .then((builder) => builder.takeBytes());
        receivedBodies.add(body);
        attempts++;
        request.response.headers.contentType = ContentType.json;
        if (attempts == 1) {
          request.response.statusCode = HttpStatus.serviceUnavailable;
          request.response.write('{"error":"unavailable"}');
        } else {
          request.response.statusCode = HttpStatus.created;
          request.response.write(
            jsonEncode({
              'createdProducts': 1,
              'createdBranchItems': 1,
              'importReference': 'xlsx:${List.filled(64, 'c').join()}',
            }),
          );
        }
        await request.response.close();
      });
      final http = HttpClient();
      final service = AdminCatalogExcelImportService(
        ApiClient(
          baseUri: Uri(
            scheme: 'http',
            host: server.address.address,
            port: server.port,
          ),
          tokenStore: _TokenStore(),
          httpClient: http,
        ),
      );
      try {
        final bytes = Uint8List.fromList([0x50, 0x4b, 3, 4, 9]);
        await expectLater(
          service.commit(bytes),
          throwsA(isA<ApiClientException>()),
        );
        final result = await service.commit(bytes);
        expect(result.createdProducts, 1);
        expect(attempts, 2);
        expect(receivedBodies, [bytes, bytes]);
      } finally {
        http.close(force: true);
        await sub.cancel();
        await server.close(force: true);
      }
    },
  );
}

final class _TokenStore implements SessionTokenStore {
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-test-only-token',
    sessionId: 39,
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
    principalKind: SessionPrincipalKind.employee,
  );
  @override
  Future<void> clear() async {}
  @override
  Future<void> write(StoredSessionToken session) async {}
}
