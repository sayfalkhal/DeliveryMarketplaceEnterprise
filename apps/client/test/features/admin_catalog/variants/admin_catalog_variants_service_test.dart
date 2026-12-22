import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/variants/admin_catalog_variants_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'round-trips size, color, and flavor variants for one product',
    () async {
      final requests = <(String, String, Map<String, dynamic>?)>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final subscription = server.listen((request) async {
        final bodyText = await utf8.decoder.bind(request).join();
        final body = bodyText.isEmpty
            ? null
            : jsonDecode(bodyText) as Map<String, dynamic>;
        requests.add((request.method, request.uri.path, body));
        request.response.headers.contentType = ContentType.json;
        switch ('${request.method} ${request.uri.path}') {
          case 'GET /api/admin/catalog/products/42/variants':
            request.response.write(
              jsonEncode({
                'variants': [
                  _variant(70, 42, 'size', 'كبير', 'Large'),
                  _variant(71, 42, 'color', 'أزرق', 'Blue'),
                  _variant(72, 42, 'flavor', 'تفاح', 'Apple'),
                ],
              }),
            );
          case 'POST /api/admin/catalog/products/42/variants':
            request.response.statusCode = HttpStatus.created;
            request.response.write(
              jsonEncode({
                'variant': _variant(
                  73,
                  42,
                  body?['variantType'] as String,
                  body?['nameAr'] as String,
                  body?['nameEn'] as String,
                ),
              }),
            );
          case 'PUT /api/admin/catalog/products/42/variants/70':
            request.response.write(
              jsonEncode({
                'variant': _variant(
                  70,
                  42,
                  body?['variantType'] as String,
                  body?['nameAr'] as String,
                  body?['nameEn'] as String,
                ),
              }),
            );
          case 'DELETE /api/admin/catalog/products/42/variants/70':
            request.response.write('{"deleted":true}');
          case 'POST /api/admin/catalog/products/43/variants':
            request.response.statusCode = HttpStatus.created;
            request.response.write(
              jsonEncode({
                'variant': _variant(74, 42, 'size', 'كبير', 'Large'),
              }),
            );
          default:
            request.response.statusCode = HttpStatus.notFound;
            request.response.write('{"error":"not_found"}');
        }
        await request.response.close();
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
      final service = AdminCatalogVariantsService(api);
      try {
        final variants = await service.listVariants(42);
        expect(variants.map((item) => item.kind), [
          CatalogVariantKind.size,
          CatalogVariantKind.color,
          CatalogVariantKind.flavor,
        ]);
        expect(variants.map((item) => item.localizedName('ar')), [
          'كبير',
          'أزرق',
          'تفاح',
        ]);
        expect(variants.last.localizedName('en'), 'Apple');

        final created = await service.createVariant(
          productId: 42,
          kind: CatalogVariantKind.flavor,
          nameAr: 'مانجو',
          nameEn: 'Mango',
        );
        expect(created.productId, 42);
        expect(created.kind, CatalogVariantKind.flavor);
        expect(requests[1].$3, {
          'variantType': 'flavor',
          'nameAr': 'مانجو',
          'nameEn': 'Mango',
        });

        final updated = await service.updateVariant(
          productId: 42,
          variantId: 70,
          kind: CatalogVariantKind.size,
          nameAr: 'صغير',
          nameEn: 'Small',
        );
        expect(updated.nameEn, 'Small');
        await service.deleteVariant(productId: 42, variantId: 70);

        await expectLater(
          service.createVariant(
            productId: 43,
            kind: CatalogVariantKind.size,
            nameAr: 'كبير',
            nameEn: 'Large',
          ),
          throwsA(isA<ApiProtocolException>()),
        );
        expect(requests.map((item) => item.$1), [
          'GET',
          'POST',
          'PUT',
          'DELETE',
          'POST',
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
