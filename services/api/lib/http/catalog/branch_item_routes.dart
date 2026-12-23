import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/catalog/branch_items/branch_item.dart';
import 'package:delivery_marketplace_api/catalog/branch_items/branch_item_service.dart';

final class BranchItemRoutes {
  BranchItemRoutes(this._service);

  final BranchItemService _service;

  bool matches(HttpRequest request) {
    final path = request.uri.path;
    final collection = RegExp(r'^/api/admin/catalog/branches/[0-9]+/items$')
        .hasMatch(path);
    final item = RegExp(r'^/api/admin/catalog/branches/[0-9]+/items/[0-9]+$')
        .hasMatch(path);
    final history = RegExp(
      r'^/api/admin/catalog/branches/[0-9]+/items/[0-9]+/price-history$',
    ).hasMatch(path);
    return (collection && const {'GET', 'POST'}.contains(request.method)) ||
        (item && const {'PUT', 'DELETE'}.contains(request.method)) ||
        (history && request.method == 'GET');
  }

  Future<void> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    final collection = RegExp(r'^/api/admin/catalog/branches/([0-9]+)/items$')
        .firstMatch(request.uri.path);
    final history = RegExp(
      r'^/api/admin/catalog/branches/([0-9]+)/items/([0-9]+)/price-history$',
    ).firstMatch(request.uri.path);
    final item = RegExp(
      r'^/api/admin/catalog/branches/([0-9]+)/items/([0-9]+)$',
    ).firstMatch(request.uri.path);
    final branchId = int.tryParse(
      collection?.group(1) ?? history?.group(1) ?? item?.group(1) ?? '',
    );
    final productId = int.tryParse(history?.group(2) ?? item?.group(2) ?? '');
    if (branchId == null ||
        branchId <= 0 ||
        ((history != null || item != null) &&
            (productId == null || productId <= 0))) {
      await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
      return;
    }

    try {
      if (collection != null && request.method == 'GET') {
        final values = await _service.listItems(
          actorAccountId,
          branchId: branchId,
        );
        await _respond(request.response, HttpStatus.ok, {
          'items': [for (final value in values) _itemJson(value)],
        });
        return;
      }
      if (collection != null && request.method == 'POST') {
        final body = await _readJson(request);
        if (body == null) return await _invalid(request.response);
        final requestedBranch = _optionalInt(body, 'branchId');
        if (requestedBranch != null && requestedBranch != branchId) {
          return await _invalid(request.response);
        }
        final value = await _service.createItem(
          actorAccountId,
          branchId: branchId,
          productId: _requiredInt(body, 'productId'),
          isAvailable: _availability(body['availability']),
          substituteProductId: _optionalInt(body, 'substituteProductId'),
          prices: _prices(body['prices']),
        );
        await _respond(request.response, HttpStatus.created, {
          'item': _itemJson(value),
        });
        return;
      }
      if (history != null) {
        final values = await _service.listPriceHistory(
          actorAccountId,
          branchId: branchId,
          productId: productId!,
        );
        await _respond(request.response, HttpStatus.ok, {
          'history': [for (final value in values) _historyJson(value)],
        });
        return;
      }
      if (item != null && request.method == 'DELETE') {
        final deleted = await _service.deleteItem(
          actorAccountId,
          branchId: branchId,
          productId: productId!,
        );
        await _respond(
          request.response,
          deleted ? HttpStatus.ok : HttpStatus.notFound,
          deleted ? {'deleted': true} : {'error': 'not_found'},
        );
        return;
      }
      if (item != null && request.method == 'PUT') {
        final body = await _readJson(request);
        if (body == null) return await _invalid(request.response);
        final requestedBranch = _optionalInt(body, 'branchId');
        final requestedProduct = _optionalInt(body, 'productId');
        if ((requestedBranch != null && requestedBranch != branchId) ||
            (requestedProduct != null && requestedProduct != productId)) {
          return await _invalid(request.response);
        }
        final value = await _service.updateItem(
          actorAccountId,
          branchId: branchId,
          productId: productId!,
          isAvailable: _availability(body['availability']),
          substituteProductId: _optionalInt(body, 'substituteProductId'),
          prices: _prices(body['prices']),
        );
        if (value == null) return await _notFound(request.response);
        await _respond(request.response, HttpStatus.ok, {
          'item': _itemJson(value),
        });
        return;
      }
      await _notFound(request.response);
    } on BranchItemAuthorizationException {
      await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on BranchItemNotFoundException {
      await _notFound(request.response);
    } on BranchItemConflictException {
      await _respond(request.response, HttpStatus.conflict, {
        'error': 'conflict',
      });
    } on FormatException {
      await _invalid(request.response);
    } catch (_) {
      await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_server_error',
      });
    }
  }

  Map<String, Object?> _itemJson(BranchItemRecord value) => {
    'branchId': value.branchId,
    'productId': value.productId,
    'availability': value.isAvailable ? 'available' : 'unavailable',
    'substituteProductId': value.substituteProductId,
    'prices': [
      for (final price in value.prices)
        {
          'currency': price.currency.name,
          'originalMinor': price.originalMinor,
          'discountedMinor': price.discountedMinor,
        },
    ],
  };

  Map<String, Object?> _historyJson(BranchItemPriceHistoryRecord value) => {
    'historyId': value.historyId,
    'branchId': value.branchId,
    'productId': value.productId,
    'currency': value.currency.name,
    'oldOriginalMinor': value.oldOriginalMinor,
    'oldDiscountedMinor': value.oldDiscountedMinor,
    'newOriginalMinor': value.newOriginalMinor,
    'newDiscountedMinor': value.newDiscountedMinor,
    'changedAt': value.changedAt.toUtc().toIso8601String(),
    'changedByAccountId': value.changedByAccountId,
    'changeReference': value.changeReference,
  };

  bool _availability(Object? value) => switch (value) {
    'available' => true,
    'unavailable' => false,
    _ => throw const FormatException('availability is invalid.'),
  };

  List<BranchItemPrice> _prices(Object? value) {
    if (value is! List || value.length != 2) {
      throw const FormatException('Exactly two currency prices are required.');
    }
    final prices = <BranchItemPrice>[];
    final currencies = <BranchItemCurrency>{};
    for (final row in value) {
      if (row is! Map<String, Object?>) {
        throw const FormatException('A price must be an object.');
      }
      final currency = switch (row['currency']) {
        'USD' => BranchItemCurrency.USD,
        'LBP' => BranchItemCurrency.LBP,
        _ => throw const FormatException('currency is invalid.'),
      };
      final original = _requiredInt(row, 'originalMinor');
      final discounted = _optionalInt(row, 'discountedMinor');
      if (original <= 0 ||
          (discounted != null && (discounted < 0 || discounted > original)) ||
          !currencies.add(currency)) {
        throw const FormatException('Price values are invalid.');
      }
      prices.add(
        BranchItemPrice(
          currency: currency,
          originalMinor: original,
          discountedMinor: discounted,
        ),
      );
    }
    if (!currencies.containsAll(BranchItemCurrency.values)) {
      throw const FormatException('USD and LBP prices are required.');
    }
    return prices;
  }

  int _requiredInt(Map<String, Object?> body, String key) {
    final value = body[key];
    if (value is! int) throw FormatException('$key must be an integer.');
    return value;
  }

  int? _optionalInt(Map<String, Object?> body, String key) {
    final value = body[key];
    if (value == null) return null;
    if (value is! int) throw FormatException('$key must be an integer.');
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

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Object body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
