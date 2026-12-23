import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/catalog/products/catalog_product.dart';
import 'package:delivery_marketplace_api/catalog/products/product_catalog_service.dart';

final class ProductCatalogRoutes {
  ProductCatalogRoutes(this._service);
  final ProductCatalogService _service;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    return ((path == '/api/admin/catalog/categories' ||
                path == '/api/admin/catalog/products') &&
            {'GET', 'POST'}.contains(request.method)) ||
        (RegExp(r'^/api/admin/catalog/categories/[0-9]+$').hasMatch(path) &&
            {'PUT', 'DELETE'}.contains(request.method)) ||
        (RegExp(r'^/api/admin/catalog/products/[0-9]+$').hasMatch(path) &&
            {'GET', 'PUT', 'DELETE'}.contains(request.method)) ||
        (RegExp(r'^/api/admin/catalog/products/[0-9]+/visibility$')
                .hasMatch(path) &&
            request.method == 'PATCH');
  }

  Future<void> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    final path = request.uri.path;
    try {
      if (path == '/api/admin/catalog/categories') {
        if (request.method == 'GET') {
          final parent = request.uri.queryParameters['parentCategoryId'];
          final categories = await _service.listCategories(
            actorAccountId,
            parentCategoryId: parent == null ? null : _parseInt(parent),
          );
          return await _respond(request.response, HttpStatus.ok, {
            'categories': [for (final c in categories) _categoryJson(c)],
          });
        }
        final body = await _readJson(request);
        if (body == null) return await _invalid(request.response);
        final category = await _service.createCategory(
          actorAccountId,
          nameAr: _string(body, 'nameAr'),
          nameEn: _string(body, 'nameEn'),
          parentCategoryId: _optionalInt(body, 'parentCategoryId'),
        );
        return await _respond(request.response, HttpStatus.created, {
          'category': _categoryJson(category),
        });
      }
      if (path == '/api/admin/catalog/products') {
        if (request.method == 'GET') {
          final products = await _service.listProducts(actorAccountId);
          return await _respond(request.response, HttpStatus.ok, {
            'products': [for (final p in products) _productJson(p)],
          });
        }
        final body = await _readJson(request);
        if (body == null) return await _invalid(request.response);
        final product = await _createProduct(actorAccountId, body);
        return await _respond(request.response, HttpStatus.created, {
          'product': _productJson(product),
        });
      }
      final visibilityProductId = _pathId(
        path,
        r'^/api/admin/catalog/products/([0-9]+)/visibility$',
      );
      if (visibilityProductId != null) {
        final body = await _readJson(request);
        if (body == null || body['isVisible'] is! bool) {
          return await _invalid(request.response);
        }
        final updated = await _service.setProductVisibility(
          actorAccountId,
          productId: visibilityProductId,
          isVisible: body['isVisible'] as bool,
        );
        if (!updated) return await _notFound(request.response);
        return await _respond(request.response, HttpStatus.ok, {
          'productId': visibilityProductId,
          'isVisible': body['isVisible'],
        });
      }
      final categoryId = _pathId(
        path,
        r'^/api/admin/catalog/categories/([0-9]+)$',
      );
      if (categoryId != null) {
        if (request.method == 'DELETE') {
          final deleted = await _service.deleteCategory(
            actorAccountId,
            categoryId: categoryId,
          );
          return await _respond(
            request.response,
            deleted ? HttpStatus.ok : HttpStatus.notFound,
            deleted ? {'deleted': true} : {'error': 'not_found'},
          );
        }
        final body = await _readJson(request);
        if (body == null) return await _invalid(request.response);
        final category = await _service.updateCategory(
          actorAccountId,
          categoryId: categoryId,
          nameAr: _string(body, 'nameAr'),
          nameEn: _string(body, 'nameEn'),
          parentCategoryId: _optionalInt(body, 'parentCategoryId'),
        );
        if (category == null) return await _notFound(request.response);
        return await _respond(request.response, HttpStatus.ok, {
          'category': _categoryJson(category),
        });
      }
      final productId = _pathId(
        path,
        r'^/api/admin/catalog/products/([0-9]+)$',
      );
      if (productId == null) return await _notFound(request.response);
      if (request.method == 'GET') {
        final product = await _service.getProduct(actorAccountId, productId);
        if (product == null) return await _notFound(request.response);
        return await _respond(request.response, HttpStatus.ok, {
          'product': _productJson(product),
        });
      }
      if (request.method == 'DELETE') {
        final deleted = await _service.deleteProduct(
          actorAccountId,
          productId: productId,
        );
        return await _respond(
          request.response,
          deleted ? HttpStatus.ok : HttpStatus.notFound,
          deleted ? {'deleted': true} : {'error': 'not_found'},
        );
      }
      final body = await _readJson(request);
      if (body == null) return await _invalid(request.response);
      final product = await _updateProduct(actorAccountId, productId, body);
      if (product == null) return await _notFound(request.response);
      return await _respond(request.response, HttpStatus.ok, {
        'product': _productJson(product),
      });
    } on ProductCatalogAuthorizationException {
      return await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on ProductCatalogConflictException {
      return await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
    } on FormatException {
      return await _invalid(request.response);
    } catch (_) {
      return await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_server_error',
      });
    }
  }

  Future<CatalogProductRecord> _createProduct(
    int actor,
    Map<String, Object?> b,
  ) => _service.createProduct(
    actor,
    nameAr: _string(b, 'nameAr'),
    nameEn: _string(b, 'nameEn'),
    barcode: _string(b, 'barcode'),
    internalCode: _string(b, 'internalCode'),
    categoryId: _int(b, 'categoryId'),
    description: _optionalString(b, 'description'),
    subcategoryId: _optionalInt(b, 'subcategoryId'),
    weightValue: _optionalNumber(b, 'weightValue'),
    weightUnit: _optionalString(b, 'weightUnit'),
    sizeValue: _optionalNumber(b, 'sizeValue'),
    sizeUnit: _optionalString(b, 'sizeUnit'),
  );

  Future<CatalogProductRecord?> _updateProduct(
    int actor,
    int id,
    Map<String, Object?> b,
  ) => _service.updateProduct(
    actor,
    productId: id,
    nameAr: _string(b, 'nameAr'),
    nameEn: _string(b, 'nameEn'),
    barcode: _string(b, 'barcode'),
    internalCode: _string(b, 'internalCode'),
    categoryId: _int(b, 'categoryId'),
    description: _optionalString(b, 'description'),
    subcategoryId: _optionalInt(b, 'subcategoryId'),
    weightValue: _optionalNumber(b, 'weightValue'),
    weightUnit: _optionalString(b, 'weightUnit'),
    sizeValue: _optionalNumber(b, 'sizeValue'),
    sizeUnit: _optionalString(b, 'sizeUnit'),
  );

  Map<String, Object?> _categoryJson(ProductCategoryRecord c) => {
    'categoryId': c.categoryId,
    'parentCategoryId': c.parentCategoryId,
    'nameAr': c.nameAr,
    'nameEn': c.nameEn,
  };
  Map<String, Object?> _productJson(CatalogProductRecord p) => {
    'productId': p.productId,
    'nameAr': p.nameAr,
    'nameEn': p.nameEn,
    'barcode': p.barcode,
    'internalCode': p.internalCode,
    'description': p.description,
    'categoryId': p.categoryId,
    'subcategoryId': p.subcategoryId,
    'weightValue': p.weightValue,
    'weightUnit': p.weightUnit,
    'sizeValue': p.sizeValue,
    'sizeUnit': p.sizeUnit,
    'isVisible': p.isVisible,
  };
  Future<Map<String, Object?>?> _readJson(HttpRequest r) async {
    try {
      final value = jsonDecode(await utf8.decoder.bind(r).join());
      return value is Map<String, Object?> ? value : null;
    } catch (_) {
      return null;
    }
  }

  String _string(Map<String, Object?> b, String k) => b[k] is String
      ? b[k] as String
      : (throw FormatException('$k must be a string.'));
  String? _optionalString(Map<String, Object?> b, String k) =>
      b[k] == null ? null : _string(b, k);
  int _int(Map<String, Object?> b, String k) => b[k] is int
      ? b[k] as int
      : (throw FormatException('$k must be an integer.'));
  int? _optionalInt(Map<String, Object?> b, String k) =>
      b[k] == null ? null : _int(b, k);
  double? _optionalNumber(Map<String, Object?> b, String k) => b[k] == null
      ? null
      : b[k] is num
      ? (b[k] as num).toDouble()
      : (throw FormatException('$k must be numeric.'));
  int? _pathId(String path, String pattern) {
    final match = RegExp(pattern).firstMatch(path);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  int _parseInt(String value) =>
      int.tryParse(value) ??
      (throw const FormatException('ID must be an integer.'));
  Future<void> _invalid(HttpResponse r) =>
      _respond(r, HttpStatus.badRequest, {'error': 'invalid_request'});
  Future<void> _notFound(HttpResponse r) =>
      _respond(r, HttpStatus.notFound, {'error': 'not_found'});
  Future<void> _respond(HttpResponse r, int status, Object body) async {
    r.statusCode = status;
    r.headers.contentType = ContentType.json;
    r.write(jsonEncode(body));
    await r.close();
  }
}
