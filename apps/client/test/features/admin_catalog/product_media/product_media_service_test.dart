import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/product_media/product_media_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'uploads, reads, orders, deletes, and changes product visibility',
    () async {
      final requests = <(String, String, List<int>, Map<String, dynamic>?)>[];
      final stored = <int, Map<String, Object?>>{};
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final subscription = server.listen((request) async {
        final bytes = await request
            .fold<BytesBuilder>(
              BytesBuilder(copy: false),
              (builder, chunk) => builder..add(chunk),
            )
            .then((builder) => builder.takeBytes());
        Map<String, dynamic>? body;
        if (request.headers.contentType?.mimeType == 'application/json' &&
            bytes.isNotEmpty) {
          body = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
        }
        requests.add((request.method, request.uri.path, bytes, body));
        final response = request.response;
        final path = request.uri.path;
        response.headers.contentType = ContentType.json;
        if (request.method == 'GET' &&
            path == '/api/admin/catalog/products/42/media') {
          response.write(jsonEncode({'media': stored.values.toList()}));
        } else if (request.method == 'POST' &&
            path == '/api/admin/catalog/products/42/media') {
          final item = _media(
            7,
            42,
            0,
            stored.isEmpty,
            'image/png',
            bytes.length,
          );
          stored[7] = item;
          response.statusCode = HttpStatus.created;
          response.write(jsonEncode({'media': item}));
        } else if (request.method == 'GET' && path.endsWith('/media/7')) {
          response.headers.contentType = ContentType('image', 'png');
          response.add(const [1, 2, 3, 4]);
        } else if (request.method == 'PUT' && path.endsWith('/media/7')) {
          final item = _media(
            7,
            42,
            body?['position'] as int,
            body?['isPrimary'] as bool,
            'image/png',
            4,
          );
          stored[7] = item;
          response.write(jsonEncode({'media': item}));
        } else if (request.method == 'DELETE' && path.endsWith('/media/7')) {
          stored.remove(7);
          response.write('{"deleted":true}');
        } else if (request.method == 'PATCH' && path.endsWith('/visibility')) {
          response.write(
            jsonEncode({'productId': 42, 'isVisible': body?['isVisible']}),
          );
        } else {
          response.statusCode = HttpStatus.notFound;
          response.write('{"error":"not_found"}');
        }
        await response.close();
      });
      final http = HttpClient();
      final api = ApiClient(
        baseUri: Uri(
          scheme: 'http',
          host: server.address.address,
          port: server.port,
        ),
        tokenStore: _TokenStore(),
        httpClient: http,
      );
      final service = ProductMediaService(api);
      try {
        const source = <int>[0x89, 0x50, 0x4e, 0x47, 1, 2, 3, 4];
        final created = await service.upload(
          42,
          Uint8List.fromList(source),
          'image/png',
        );
        expect(created.mediaId, 7);
        expect(created.isPrimary, isTrue);
        expect(requests[0].$3, source);

        final listed = await service.list(42);
        expect(listed.single.mediaId, 7);
        expect(listed.single.position, 0);
        final read = await service.get(42, 7);
        expect(read, orderedEquals([1, 2, 3, 4]));

        final updated = await service.update(
          productId: 42,
          mediaId: 7,
          position: 2,
          isPrimary: true,
        );
        expect(updated.position, 2);
        expect(requests[3].$4, {'position': 2, 'isPrimary': true});
        expect(await service.setVisible(42, true), isTrue);
        expect(requests[4].$4, {'isVisible': true});
        await service.delete(42, 7);
        expect(await service.list(42), isEmpty);
        expect(requests.map((request) => request.$1), [
          'POST',
          'GET',
          'GET',
          'PUT',
          'PATCH',
          'DELETE',
          'GET',
        ]);
      } finally {
        api.close(force: true);
        http.close(force: true);
        await subscription.cancel();
        await server.close(force: true);
      }
    },
  );
}

Map<String, Object?> _media(
  int mediaId,
  int productId,
  int position,
  bool isPrimary,
  String contentType,
  int sizeBytes,
) => {
  'mediaId': mediaId,
  'productId': productId,
  'position': position,
  'isPrimary': isPrimary,
  'contentType': contentType,
  'sizeBytes': sizeBytes,
};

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
