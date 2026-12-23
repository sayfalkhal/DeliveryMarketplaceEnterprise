import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/products/admin_catalog_products_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'round-trips bilingual categories and product fields over HTTP',
    () async {
      final requests = <(String, String, Map<String, dynamic>?)>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final subscription = server.listen((request) async {
        final bodyText = await utf8.decoder.bind(request).join();
        final body = bodyText.isEmpty
            ? null
            : jsonDecode(bodyText) as Map<String, dynamic>;
        requests.add((request.method, request.uri.path, body));
        final response = request.response;
        response.headers.contentType = ContentType.json;
        switch ('${request.method} ${request.uri.path}') {
          case 'GET /api/admin/catalog/categories':
            response.write(
              jsonEncode({
                'categories': [
                  {
                    'categoryId': 10,
                    'parentCategoryId': null,
                    'nameAr': 'أغذية',
                    'nameEn': 'Food',
                  },
                  {
                    'categoryId': 11,
                    'parentCategoryId': 10,
                    'nameAr': 'معلبات',
                    'nameEn': 'Canned food',
                  },
                ],
              }),
            );
          case 'POST /api/admin/catalog/categories':
            response.write(
              jsonEncode({
                'category': {
                  'categoryId': 12,
                  'parentCategoryId': body?['parentCategoryId'],
                  'nameAr': body?['nameAr'],
                  'nameEn': body?['nameEn'],
                },
              }),
            );
          case 'PUT /api/admin/catalog/categories/12':
            response.write(
              jsonEncode({
                'category': {
                  'categoryId': 12,
                  'parentCategoryId': body?['parentCategoryId'],
                  'nameAr': body?['nameAr'],
                  'nameEn': body?['nameEn'],
                },
              }),
            );
          case 'GET /api/admin/catalog/products':
            response.write(
              jsonEncode({
                'products': [_product],
              }),
            );
          case 'POST /api/admin/catalog/products':
          case 'PUT /api/admin/catalog/products/21':
            response.write(
              jsonEncode({
                'product': {...?body, 'productId': 21},
              }),
            );
          case 'DELETE /api/admin/catalog/categories/12':
          case 'DELETE /api/admin/catalog/products/21':
            response.write('{"deleted":true}');
          case 'DELETE /api/admin/catalog/products/403':
            response.statusCode = HttpStatus.forbidden;
            response.write('{"error":"forbidden"}');
          default:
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
      final service = AdminCatalogProductsService(api);

      try {
        final categories = await service.listCategories();
        expect(categories.map((value) => value.nameEn), [
          'Food',
          'Canned food',
        ]);
        expect(categories.last.parentCategoryId, 10);
        expect(categories.last.localizedName('ar'), 'معلبات');
        expect(categories.last.localizedName('en'), 'Canned food');

        final createdCategory = await service.saveCategory(
          nameAr: 'معلبات',
          nameEn: 'Canned food',
          parentCategoryId: 10,
        );
        expect(createdCategory.categoryId, 12);
        expect(requests[1].$3, {
          'nameAr': 'معلبات',
          'nameEn': 'Canned food',
          'parentCategoryId': 10,
        });
        final editedCategory = await service.saveCategory(
          categoryId: 12,
          nameAr: 'معلبات معدّلة',
          nameEn: 'Updated canned food',
          parentCategoryId: 10,
        );
        expect(editedCategory.nameAr, 'معلبات معدّلة');
        await service.deleteCategory(12);

        final products = await service.listProducts();
        expect(products.single.barcode, '001234500067');
        expect(products.single.subcategoryId, 11);
        expect(products.single.weightValue, 0.5);
        expect(products.single.sizeUnit, 'ml');
        expect(products.single.localizedName('ar'), 'عصير');
        expect(products.single.localizedName('en'), 'Juice');

        const fields = <String, Object?>{
          'nameAr': 'عصير',
          'nameEn': 'Juice',
          'barcode': '001234500067',
          'internalCode': 'JUICE-500',
          'description': 'عصير تفاح',
          'categoryId': 10,
          'subcategoryId': 11,
          'weightValue': 0.5,
          'weightUnit': 'kg',
          'sizeValue': 500,
          'sizeUnit': 'ml',
        };
        final createdProduct = await service.saveProduct(fields: fields);
        expect(createdProduct.barcode, '001234500067');
        expect(requests[5].$3, fields);
        final updatedProduct = await service.saveProduct(
          productId: 21,
          fields: {...fields, 'nameEn': 'Apple juice'},
        );
        expect(updatedProduct.nameEn, 'Apple juice');
        await service.deleteProduct(21);

        await expectLater(
          service.deleteProduct(403),
          throwsA(
            isA<ApiClientException>()
                .having((error) => error.statusCode, 'statusCode', 403)
                .having((error) => error.code, 'code', 'forbidden'),
          ),
        );
        expect(requests.map((value) => value.$1), [
          'GET',
          'POST',
          'PUT',
          'DELETE',
          'GET',
          'POST',
          'PUT',
          'DELETE',
          'DELETE',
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

final _product = <String, Object?>{
  'productId': 21,
  'nameAr': 'عصير',
  'nameEn': 'Juice',
  'barcode': '001234500067',
  'internalCode': 'JUICE-500',
  'description': 'عصير تفاح',
  'categoryId': 10,
  'subcategoryId': 11,
  'weightValue': 0.5,
  'weightUnit': 'kg',
  'sizeValue': 500,
  'sizeUnit': 'ml',
};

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
