import 'dart:convert';

import 'package:delivery_marketplace_api/cart/customer_cart.dart';
import 'package:delivery_marketplace_api/cart/customer_cart_repository.dart';
import 'package:delivery_marketplace_api/checkout/order_confirmation_models.dart';
import 'package:postgres/postgres.dart';

final class CustomerOrderHistoryService {
  CustomerOrderHistoryService({
    required Connection connection,
    required CustomerCartRepository cartRepository,
  }) : _connection = connection,
       _cartRepository = cartRepository;

  final Connection _connection;
  final CustomerCartRepository _cartRepository;

  Future<List<Map<String, Object?>>> listForCustomer(
    int customerAccountId, {
    int limit = 20,
  }) async {
    if (customerAccountId <= 0 || limit < 1 || limit > 100) {
      throw const CustomerOrderValidationException('invalid_request');
    }
    final rows = await _connection.execute(
      Sql.named('''
        SELECT order_id, status, created_at, payment_currency, payment_method,
               payment_status, delivery_mode, delivery_at_utc, snapshot
        FROM customer_orders
        WHERE customer_account_id=@customerId
        ORDER BY created_at DESC, order_id DESC
        LIMIT @limit
      '''),
      parameters: {'customerId': customerAccountId, 'limit': limit},
    );
    return [for (final row in rows) _summary(row)];
  }

  Future<Map<String, Object?>> readForCustomer(
    int customerAccountId,
    int orderId,
  ) async {
    if (customerAccountId <= 0 || orderId <= 0) {
      throw const CustomerOrderValidationException('invalid_request');
    }
    final rows = await _connection.execute(
      Sql.named('''
        SELECT order_id, customer_account_id, status, created_at,
               payment_currency, payment_method, payment_status, delivery_mode,
               delivery_at_utc, delivery_at_local, delivery_timezone, snapshot
        FROM customer_orders
        WHERE order_id=@orderId AND customer_account_id=@customerId
      '''),
      parameters: {'orderId': orderId, 'customerId': customerAccountId},
    );
    if (rows.isEmpty)
      throw const CustomerOrderNotFoundException('order_not_found');
    final row = rows.single;
    final snapshot = _jsonObject(row[11]);
    final quote = _jsonObject(snapshot['quote']);
    final publicQuote = _jsonObject(quote['quote']);
    final total = publicQuote['totalMinor'];
    if (total is! String) {
      throw const CustomerOrderConflictException('order_snapshot_unavailable');
    }
    return {
      'orderId': row[0],
      'status': row[2],
      'createdAtUtc': (row[3] as DateTime).toUtc().toIso8601String(),
      'amountMinor': total,
      'currency': row[4],
      'paymentMethod': row[5],
      'paymentStatus': row[6],
      'deliveryMode': row[7],
      if (row[8] != null)
        'deliveryAtUtc': (row[8] as DateTime).toUtc().toIso8601String(),
      if (row[9] != null) 'deliveryAtLocal': row[9].toString(),
      'deliveryTimezone': row[10],
      'snapshot': snapshot,
    };
  }

  Future<Map<String, Object?>> reorderToDraft(
    int customerAccountId,
    int orderId, {
    required int expectedCartVersion,
  }) async {
    if (customerAccountId <= 0 || orderId <= 0 || expectedCartVersion < 0) {
      throw const CustomerOrderValidationException('invalid_request');
    }
    try {
      return await _connection.runTx((transaction) async {
        var currentCart = await _cartRepository.readForUpdate(
          transaction,
          customerAccountId,
        );
        if (currentCart.version != expectedCartVersion) {
          throw const CustomerOrderConflictException('cart_version_conflict');
        }
        final rows = await transaction.execute(
          Sql.named('''
            SELECT payment_currency, snapshot
            FROM customer_orders
            WHERE order_id=@orderId AND customer_account_id=@customerId
          '''),
          parameters: {'orderId': orderId, 'customerId': customerAccountId},
        );
        if (rows.isEmpty) {
          throw const CustomerOrderNotFoundException('order_not_found');
        }
        final orderCurrency = rows.single[0] as String;
        final snapshot = _jsonObject(rows.single[1]);
        final quoteEnvelope = _jsonObject(snapshot['quote']);
        final quote = _jsonObject(quoteEnvelope['quote']);
        final historicalLines = quote['itemLines'];
        final oldCart = _jsonObject(snapshot['cart']);
        if (historicalLines is! List || oldCart['lines'] is! List) {
          throw const CustomerOrderConflictException(
            'order_snapshot_unavailable',
          );
        }
        var version = expectedCartVersion;
        final results = <Map<String, Object?>>[];
        for (final raw in historicalLines) {
          if (raw is! Map) continue;
          final line = Map<String, Object?>.from(raw);
          if (line['lineType'] == 'custom') {
            final sourceLineId = line['customLineId'];
            final description = line['description'];
            final imageId = line['imageId'];
            final quantity = line['quantity'];
            if (quantity is! int ||
                (description is! String || description.trim().isEmpty) &&
                    imageId is! String) {
              results.add({
                'lineType': 'custom',
                'sourceLineId': sourceLineId,
                'status': 'unavailable',
              });
              continue;
            }
            final previousIds = currentCart.customLines
                .map((customLine) => customLine.customLineId)
                .toSet();
            try {
              currentCart = await _cartRepository.addCustomLineInTransaction(
                transaction,
                customerAccountId: customerAccountId,
                expectedVersion: version,
                input: CustomerCustomCartLineInput(
                  sourceStoreName: line['storeName'] as String,
                  description: description as String?,
                  imageId: imageId as String?,
                  quantity: quantity,
                ),
              );
              version = currentCart.version;
              final addedLine = currentCart.customLines.firstWhere(
                (candidate) => !previousIds.contains(candidate.customLineId),
              );
              results.add({
                'lineType': 'custom',
                'sourceLineId': sourceLineId,
                'customLineId': addedLine.customLineId,
                'status': 'needs_pricing',
              });
            } on CustomerCustomCartImageNotFoundException {
              results.add({
                'lineType': 'custom',
                'sourceLineId': sourceLineId,
                'status': 'unavailable',
              });
            }
            continue;
          }
          final storeId = line['storeId'];
          final branchId = line['branchId'];
          final productId = line['productId'];
          final quantity = line['quantity'];
          final sourceLineId =
              _historicalCartLineId(
                oldCart['lines'] as List,
                storeId,
                branchId,
                productId,
              ) ??
              productId;
          if (storeId is! int ||
              branchId is! int ||
              productId is! int ||
              quantity is! int ||
              quantity < 1) {
            results.add({
              'lineType': 'product',
              'sourceLineId': sourceLineId,
              'status': 'unavailable',
            });
            continue;
          }
          final prices = await transaction.execute(
            Sql.named('''
              SELECT price.currency,
                     COALESCE(price.discounted_minor, price.original_minor)::TEXT
              FROM stores store
              JOIN store_branches branch ON branch.store_id=store.store_id
              JOIN branch_items item ON item.branch_id=branch.branch_id
              JOIN catalog_products product ON product.product_id=item.product_id
              JOIN branch_item_prices price
                ON price.branch_id=item.branch_id AND price.product_id=item.product_id
              WHERE store.store_id=@storeId AND branch.branch_id=@branchId
                AND item.product_id=@productId AND store.status='open'
                AND store.is_visible AND branch.is_visible AND item.is_available
                AND product.is_visible
              ORDER BY CASE WHEN price.currency=@orderCurrency THEN 0 ELSE 1 END,
                       price.currency
            '''),
            parameters: {
              'storeId': storeId,
              'branchId': branchId,
              'productId': productId,
              'orderCurrency': orderCurrency,
            },
          );
          if (prices.isEmpty) {
            results.add({
              'lineType': 'product',
              'sourceLineId': sourceLineId,
              'storeId': storeId,
              'branchId': branchId,
              'productId': productId,
              'status': 'unavailable',
            });
            continue;
          }
          final priorPrice = BigInt.tryParse(
            (line['effectiveUnitPriceMinor'] ?? line['originalUnitPriceMinor'])
                    as String? ??
                '',
          );
          try {
            currentCart = await _cartRepository.addInTransaction(
              transaction,
              customerAccountId: customerAccountId,
              expectedVersion: version,
              input: CustomerCartLineInput(
                storeId: storeId,
                branchId: branchId,
                productId: productId,
                quantity: quantity,
              ),
            );
          } on CustomerCartItemUnavailableException {
            results.add({
              'lineType': 'product',
              'sourceLineId': sourceLineId,
              'storeId': storeId,
              'branchId': branchId,
              'productId': productId,
              'status': 'unavailable',
            });
            continue;
          } on CustomerCartLineNotFoundException {
            results.add({
              'lineType': 'product',
              'sourceLineId': sourceLineId,
              'storeId': storeId,
              'branchId': branchId,
              'productId': productId,
              'status': 'unavailable',
            });
            continue;
          } on CustomerCartValidationException {
            results.add({
              'lineType': 'product',
              'sourceLineId': sourceLineId,
              'storeId': storeId,
              'branchId': branchId,
              'productId': productId,
              'status': 'unavailable',
            });
            continue;
          }
          version = currentCart.version;
          final refreshedLine = currentCart.lines.firstWhere(
            (cartLine) =>
                cartLine.storeId == storeId &&
                cartLine.branchId == branchId &&
                cartLine.productId == productId,
          );
          final refreshedPrices = refreshedLine.prices;
          if (refreshedPrices.isEmpty) {
            results.add({
              'lineType': 'product',
              'sourceLineId': sourceLineId,
              'storeId': storeId,
              'branchId': branchId,
              'productId': productId,
              'status': 'unavailable',
            });
            continue;
          }
          final matchingPrice = refreshedPrices.where(
            (price) => price.currency == orderCurrency,
          );
          final current = matchingPrice.isNotEmpty
              ? matchingPrice.first
              : refreshedPrices.first;
          final currentPrice = BigInt.parse(current.effectiveUnitPriceMinor);
          final priceChanged =
              priorPrice == null ||
              priorPrice != currentPrice ||
              line['sourceCurrency'] != current.currency;
          results.add({
            'lineType': 'product',
            'sourceLineId': sourceLineId,
            'storeId': storeId,
            'branchId': branchId,
            'productId': productId,
            'status': priceChanged ? 'price_changed' : 'added',
            'currentUnitPriceMinor': currentPrice.toString(),
            'currency': current.currency,
          });
        }
        return {
          'cart': currentCart.toJson(),
          'reorder': {
            'sourceOrderId': orderId,
            'autoConfirmed': false,
            'items': results,
          },
        };
      });
    } on CustomerCartConflictException {
      throw const CustomerOrderConflictException('cart_version_conflict');
    }
  }

  static Map<String, Object?> _summary(ResultRow row) {
    final snapshot = _jsonObject(row[8]);
    final quote = _jsonObject(_jsonObject(snapshot['quote'])['quote']);
    final itemLines = quote['itemLines'] is List
        ? quote['itemLines'] as List
        : const [];
    return {
      'orderId': row[0],
      'status': row[1],
      'createdAtUtc': (row[2] as DateTime).toUtc().toIso8601String(),
      'amountMinor': quote['totalMinor'],
      'currency': row[3],
      'paymentMethod': row[4],
      'paymentStatus': row[5],
      'deliveryMode': row[6],
      if (row[7] != null)
        'deliveryAtUtc': (row[7] as DateTime).toUtc().toIso8601String(),
      'itemCount': itemLines.length,
    };
  }

  static int? _historicalCartLineId(
    List lines,
    Object? store,
    Object? branch,
    Object? product,
  ) {
    for (final raw in lines) {
      if (raw is! Map) continue;
      if (raw['storeId'] == store &&
          raw['branchId'] == branch &&
          raw['productId'] == product) {
        return raw['cartLineId'] as int?;
      }
    }
    return null;
  }

  static Map<String, Object?> _jsonObject(Object? raw) {
    final value = raw is String ? jsonDecode(raw) : raw;
    return value is Map ? Map<String, Object?>.from(value) : const {};
  }
}
