import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/catalog/read/catalog_read.dart';
import 'package:delivery_marketplace_api/catalog/read/catalog_read_service.dart';

/// Public, read-only catalog routes for customer store and branch browsing.
final class CatalogReadRoutes {
  CatalogReadRoutes(this._service);

  final CatalogReadService _service;

  bool matches(HttpRequest request) {
    if (request.method != 'GET') return false;
    final path = request.uri.path;
    return path == '/api/stores' ||
        RegExp(r'^/api/stores/[0-9]+/branches$').hasMatch(path) ||
        RegExp(r'^/api/branches/[0-9]+/products$').hasMatch(path);
  }

  Future<bool> handle(HttpRequest request) async {
    if (!matches(request)) return false;
    final path = request.uri.path;
    try {
      if (path == '/api/stores') {
        final stores = await _service.listVisibleStores();
        await _respond(request.response, HttpStatus.ok, {
          'stores': [for (final store in stores) _storeJson(store)],
        });
        return true;
      }

      final branchMatch = RegExp(r'^/api/stores/([0-9]+)/branches$')
          .firstMatch(path);
      if (branchMatch != null) {
        final storeId = int.tryParse(branchMatch.group(1)!);
        if (storeId == null || storeId <= 0) {
          await _invalid(request.response);
          return true;
        }
        final branches = await _service.listVisibleBranches(storeId);
        await _respond(request.response, HttpStatus.ok, {
          'branches': [for (final branch in branches) _branchJson(branch)],
        });
        return true;
      }

      final productsMatch = RegExp(r'^/api/branches/([0-9]+)/products$')
          .firstMatch(path);
      final branchId = int.tryParse(productsMatch?.group(1) ?? '');
      if (branchId == null || branchId <= 0) {
        await _invalid(request.response);
        return true;
      }
      final products = await _service.listAvailableProducts(branchId);
      await _respond(request.response, HttpStatus.ok, {
        'products': [for (final product in products) _productJson(product)],
      });
      return true;
    } on FormatException {
      await _invalid(request.response);
    } catch (_) {
      await _respond(request.response, HttpStatus.serviceUnavailable, {
        'error': 'catalog_unavailable',
      });
    }
    return true;
  }

  Map<String, Object?> _storeJson(PublicStore store) => {
    'storeId': store.storeId,
    'nameAr': store.nameAr,
    'nameEn': store.nameEn,
    'status': store.status,
    'categories': [
      for (final category in store.categories)
        {
          'categoryId': category.categoryId,
          'nameAr': category.nameAr,
          'nameEn': category.nameEn,
        },
    ],
    'logoUrl': store.logoUrl,
    'coverUrl': store.coverUrl,
  };

  Map<String, Object?> _branchJson(PublicStoreBranch branch) => {
    'branchId': branch.branchId,
    'storeId': branch.storeId,
    'address': branch.address,
    'latitude': branch.latitude,
    'longitude': branch.longitude,
    'phone': branch.phone,
    'openingHours': branch.openingHours,
    'deliveryZone': branch.deliveryZone,
    'isVisible': branch.isVisible,
  };

  Map<String, Object?> _productJson(PublicBranchProduct product) => {
    'productId': product.productId,
    'nameAr': product.nameAr,
    'nameEn': product.nameEn,
    'description': product.description,
    'categoryId': product.categoryId,
    'subcategoryId': product.subcategoryId,
    'isAvailable': product.isAvailable,
    'prices': [
      for (final price in product.prices)
        {
          'currency': price.currency,
          'originalMinor': price.originalMinor,
          'discountedMinor': price.discountedMinor,
        },
    ],
    'media': [
      for (final media in product.media)
        {
          'mediaId': media.mediaId,
          'position': media.position,
          'isPrimary': media.isPrimary,
          'contentType': media.contentType,
          'sizeBytes': media.sizeBytes,
          'url': media.url,
        },
    ],
  };

  Future<void> _invalid(HttpResponse response) =>
      _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});

  Future<void> _respond(
    HttpResponse response,
    int status,
    Map<String, Object?> body,
  ) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.headers.set('cache-control', 'no-store');
    response.write(jsonEncode(body));
    await response.close();
  }
}
