import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/catalog/variants/product_variant.dart';
import 'package:delivery_marketplace_api/catalog/variants/product_variant_service.dart';

final class ProductVariantRoutes {
  ProductVariantRoutes(this._service);
  final ProductVariantService _service;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    return RegExp(r'^/api/admin/catalog/products/[0-9]+/variants(?:/[0-9]+)?$')
            .hasMatch(path) &&
        switch (request.method) {
          'GET' || 'POST' => !path.contains(RegExp(r'/variants/[0-9]+$')),
          'PUT' || 'DELETE' => path.contains(RegExp(r'/variants/[0-9]+$')),
          _ => false,
        };
  }

  Future<void> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    final collection = RegExp(
      r'^/api/admin/catalog/products/([0-9]+)/variants$',
    ).firstMatch(request.uri.path);
    final item = RegExp(
      r'^/api/admin/catalog/products/([0-9]+)/variants/([0-9]+)$',
    ).firstMatch(request.uri.path);
    final productId = int.tryParse(
      collection?.group(1) ?? item?.group(1) ?? '',
    );
    final variantId = item == null ? null : int.tryParse(item.group(2)!);
    if (productId == null || (item != null && variantId == null)) {
      return await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
    }
    try {
      if (collection != null && request.method == 'GET') {
        final variants = await _service.listVariants(
          actorAccountId,
          productId: productId,
        );
        return await _respond(request.response, HttpStatus.ok, {
          'variants': [for (final variant in variants) _json(variant)],
        });
      }
      if (collection != null && request.method == 'POST') {
        final body = await _readJson(request);
        if (body == null) return await _invalid(request.response);
        final variant = await _service.createVariant(
          actorAccountId,
          productId: productId,
          kind: _kind(body['variantType']),
          nameAr: _requiredString(body, 'nameAr'),
          nameEn: _requiredString(body, 'nameEn'),
        );
        return await _respond(request.response, HttpStatus.created, {
          'variant': _json(variant),
        });
      }
      if (item == null || variantId == null)
        return await _notFound(request.response);
      if (request.method == 'DELETE') {
        final deleted = await _service.deleteVariant(
          actorAccountId,
          productId: productId,
          variantId: variantId,
        );
        if (!deleted) return await _notFound(request.response);
        return await _respond(request.response, HttpStatus.ok, {
          'deleted': true,
        });
      }
      final body = await _readJson(request);
      if (body == null) return await _invalid(request.response);
      final variant = await _service.updateVariant(
        actorAccountId,
        productId: productId,
        variantId: variantId,
        kind: _kind(body['variantType']),
        nameAr: _requiredString(body, 'nameAr'),
        nameEn: _requiredString(body, 'nameEn'),
      );
      if (variant == null) return await _notFound(request.response);
      return await _respond(request.response, HttpStatus.ok, {
        'variant': _json(variant),
      });
    } on ProductVariantAuthorizationException {
      return await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on ProductVariantNotFoundException {
      return await _notFound(request.response);
    } on ProductVariantConflictException {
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

  Map<String, Object?> _json(ProductVariantRecord variant) => {
    'variantId': variant.variantId,
    'productId': variant.productId,
    'variantType': variant.kind.name,
    'nameAr': variant.nameAr,
    'nameEn': variant.nameEn,
  };

  ProductVariantKind _kind(Object? value) => switch (value) {
    'size' => ProductVariantKind.size,
    'color' => ProductVariantKind.color,
    'flavor' => ProductVariantKind.flavor,
    _ => throw const FormatException('variantType is invalid.'),
  };

  String _requiredString(Map<String, Object?> body, String key) {
    final value = body[key];
    if (value is! String) throw FormatException('$key must be a string.');
    return value;
  }

  Future<Map<String, Object?>?> _readJson(HttpRequest request) async {
    try {
      final decoded = jsonDecode(await utf8.decoder.bind(request).join());
      return decoded is Map<String, Object?> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _invalid(HttpResponse response) =>
      _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});

  Future<void> _notFound(HttpResponse response) =>
      _respond(response, HttpStatus.notFound, {'error': 'not_found'});

  Future<void> _respond(HttpResponse response, int status, Object body) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
