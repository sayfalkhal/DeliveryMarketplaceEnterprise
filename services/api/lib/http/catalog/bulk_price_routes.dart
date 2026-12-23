import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/catalog/branch_items/branch_item.dart';
import 'package:delivery_marketplace_api/catalog/branch_items/branch_item_service.dart';
import 'package:delivery_marketplace_api/catalog/bulk_prices/bulk_price.dart';
import 'package:delivery_marketplace_api/catalog/bulk_prices/bulk_price_service.dart';

final class BulkPriceRoutes {
  BulkPriceRoutes(this._service);

  final BulkPriceService _service;

  bool matches(HttpRequest request) =>
      request.method == 'POST' &&
      RegExp(r'^/api/admin/catalog/branches/[0-9]+/items/bulk-prices$')
          .hasMatch(request.uri.path);

  Future<void> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    final match = RegExp(
      r'^/api/admin/catalog/branches/([0-9]+)/items/bulk-prices$',
    ).firstMatch(request.uri.path);
    final branchId = int.tryParse(match?.group(1) ?? '');
    if (branchId == null || branchId <= 0) {
      return _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
      });
    }

    try {
      final body = await _readJson(request);
      if (body == null) return await _invalid(request.response);
      final changeReference = body['changeReference'];
      if (changeReference is! String) {
        return await _invalid(request.response);
      }
      final entries = _entries(body['entries']);
      final updated = await _service.applyBulkPrices(
        actorAccountId,
        branchId: branchId,
        changeReference: changeReference,
        entries: entries,
      );
      return await _respond(request.response, HttpStatus.ok, {
        'updated': [for (final item in updated) _itemJson(item)],
        'count': updated.length,
      });
    } on BranchItemAuthorizationException {
      return _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on BranchItemNotFoundException {
      return _respond(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
    } on BranchItemConflictException {
      return _invalid(request.response);
    } on FormatException {
      return _invalid(request.response);
    } catch (_) {
      return _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_server_error',
      });
    }
  }

  List<BulkPriceEntry> _entries(Object? value) {
    if (value is! List || value.isEmpty) {
      throw const FormatException('At least one price entry is required.');
    }
    return [
      for (final row in value)
        if (row is Map<String, Object?>)
          BulkPriceEntry(
            productId: _requiredInt(row, 'productId'),
            prices: _prices(row['prices']),
          )
        else
          throw const FormatException('A price entry must be an object.'),
    ];
  }

  List<BranchItemPrice> _prices(Object? value) {
    if (value is! List || value.length != 2) {
      throw const FormatException('USD and LBP prices are both required.');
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
      throw const FormatException('USD and LBP prices are both required.');
    }
    return prices;
  }

  Map<String, Object?> _itemJson(BranchItemRecord item) => {
    'branchId': item.branchId,
    'productId': item.productId,
    'availability': item.isAvailable ? 'available' : 'unavailable',
    'substituteProductId': item.substituteProductId,
    'prices': [
      for (final price in item.prices)
        {
          'currency': price.currency.name,
          'originalMinor': price.originalMinor,
          'discountedMinor': price.discountedMinor,
        },
    ],
  };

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
