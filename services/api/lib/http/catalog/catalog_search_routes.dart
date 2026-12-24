import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/catalog/read/catalog_search.dart';
import 'package:delivery_marketplace_api/catalog/read/catalog_search_service.dart';

/// Public text search and branch-specific comparison over current catalog rows.
final class CatalogSearchRoutes {
  CatalogSearchRoutes(this._service);

  static const searchPath = '/api/catalog/products/search';
  static const comparePath = '/api/catalog/products/compare';

  final CatalogSearchService _service;

  bool matches(HttpRequest request) =>
      (request.method == 'GET' && request.uri.path == searchPath) ||
      (request.method == 'POST' && request.uri.path == comparePath);

  Future<bool> handle(HttpRequest request) async {
    if (!matches(request)) return false;
    try {
      if (request.method == 'GET') {
        final query = request.uri.queryParametersAll;
        if (query.keys.any((key) => !const {'q', 'limit'}.contains(key)) ||
            query['q']?.length != 1 ||
            (query['limit'] != null && query['limit']!.length != 1)) {
          await _respond(request.response, HttpStatus.badRequest, {
            'error': 'invalid_request',
          });
          return true;
        }
        final limitText = query['limit']?.single;
        final limit = limitText == null ? 20 : int.tryParse(limitText);
        if (limit == null ||
            (limitText != null && limit.toString() != limitText)) {
          await _respond(request.response, HttpStatus.badRequest, {
            'error': 'invalid_request',
          });
          return true;
        }
        final products = await _service.search(
          query: query['q']!.single,
          limit: limit,
        );
        await _respond(request.response, HttpStatus.ok, {
          'products': [for (final product in products) _productJson(product)],
        });
        return true;
      }

      final body = await _readBody(request);
      if (body == null ||
          body.keys.length != 1 ||
          !body.containsKey('productIds') ||
          body['productIds'] is! List ||
          (body['productIds'] as List).any((id) => id is! int)) {
        await _respond(request.response, HttpStatus.badRequest, {
          'error': 'invalid_request',
        });
        return true;
      }
      final products = await _service.compare(
        (body['productIds'] as List).cast<int>(),
      );
      await _respond(request.response, HttpStatus.ok, {
        'products': [for (final product in products) _productJson(product)],
      });
      return true;
    } on FormatException {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
      return true;
    } catch (_) {
      await _respond(request.response, HttpStatus.serviceUnavailable, {
        'error': 'catalog_unavailable',
      });
      return true;
    }
  }

  Map<String, Object?> _productJson(PublicProductSearchResult product) => {
    'productId': product.productId,
    'nameAr': product.nameAr,
    'nameEn': product.nameEn,
    'storeId': product.storeId,
    'storeNameAr': product.storeNameAr,
    'storeNameEn': product.storeNameEn,
    'branchId': product.branchId,
    'branchAddress': product.branchAddress,
    'isAvailable': product.isAvailable,
    'prices': [
      for (final price in product.prices)
        {
          'currency': price.currency,
          'originalMinor': price.originalMinor,
          'discountedMinor': price.discountedMinor,
        },
    ],
  };

  Future<Map<String, dynamic>?> _readBody(HttpRequest request) async {
    if (request.contentLength > 4096) return null;
    final bytes = <int>[];
    try {
      await for (final chunk in request) {
        if (bytes.length + chunk.length > 4096) return null;
        bytes.addAll(chunk);
      }
      final value = jsonDecode(utf8.decode(bytes));
      return value is Map<String, dynamic> ? value : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _respond(
    HttpResponse response,
    int status,
    Map<String, Object?> body,
  ) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}
