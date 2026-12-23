import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/branch_items/branch_items_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('loads, saves, reads price history, and deletes branch items', () async {
    final requests = <(String, String, Map<String, dynamic>?)>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final subscription = server.listen((request) async {
      final bytes = await request
          .fold<BytesBuilder>(
            BytesBuilder(copy: false),
            (builder, chunk) => builder..add(chunk),
          )
          .then((builder) => builder.takeBytes());
      Map<String, dynamic>? body;
      if (bytes.isNotEmpty)
        body = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      requests.add((request.method, request.uri.path, body));
      final response = request.response;
      response.headers.contentType = ContentType.json;
      if (request.method == 'GET' &&
          request.uri.path.endsWith('/price-history')) {
        response.write(
          jsonEncode({
            'history': [
              {
                'currency': 'USD',
                'oldOriginalMinor': 1299,
                'oldDiscountedMinor': 1099,
                'newOriginalMinor': 1399,
                'newDiscountedMinor': 1199,
                'changedAt': '2026-12-23T10:00:00Z',
              },
            ],
          }),
        );
      } else if (request.method == 'GET') {
        response.write(
          jsonEncode({
            'items': [_item()],
          }),
        );
      } else if (request.method == 'POST' || request.method == 'PUT') {
        response.statusCode = request.method == 'POST'
            ? HttpStatus.created
            : HttpStatus.ok;
        response.write(jsonEncode({'item': body}));
      } else if (request.method == 'DELETE') {
        response.write('{"deleted":true}');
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
    final service = BranchItemsService(api);
    try {
      final loaded = await service.listItems(7);
      expect(loaded.single.productId, 42);
      expect(loaded.single.availability, BranchItemAvailability.available);
      expect(loaded.single.prices.map((price) => price.currency).toSet(), {
        'USD',
        'LBP',
      });

      final prices = [
        const BranchItemPrice(
          currency: 'USD',
          originalMinor: 1399,
          discountedMinor: 1199,
        ),
        const BranchItemPrice(
          currency: 'LBP',
          originalMinor: 12000000,
          discountedMinor: 10000000,
        ),
      ];
      final updated = await service.saveItem(
        branchId: 7,
        productId: 42,
        availability: BranchItemAvailability.unavailable,
        substituteProductId: 43,
        prices: prices,
        exists: true,
      );
      expect(updated.availability, BranchItemAvailability.unavailable);
      expect(updated.substituteProductId, 43);
      expect(requests[1].$1, 'PUT');
      expect(requests[1].$2, '/api/admin/catalog/branches/7/items/42');
      expect(requests[1].$3?['prices'], [
        {'currency': 'USD', 'originalMinor': 1399, 'discountedMinor': 1199},
        {
          'currency': 'LBP',
          'originalMinor': 12000000,
          'discountedMinor': 10000000,
        },
      ]);

      final history = await service.priceHistory(7, 42);
      expect(history.single.currency, 'USD');
      expect(history.single.oldOriginalMinor, 1299);
      expect(history.single.newOriginalMinor, 1399);
      await service.deleteItem(7, 42);
      expect(requests.last.$1, 'DELETE');
      expect(requests.last.$2, '/api/admin/catalog/branches/7/items/42');
    } finally {
      http.close(force: true);
      await subscription.cancel();
      await server.close(force: true);
    }
  });

  test('rejects invalid money, duplicate currencies, and incomplete currency pairs', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final subscription = server.listen(
      (request) async => request.response.close(),
    );
    final http = HttpClient();
    final service = BranchItemsService(
      ApiClient(
        baseUri: Uri(
          scheme: 'http',
          host: server.address.address,
          port: server.port,
        ),
        tokenStore: _TokenStore(),
        httpClient: http,
      ),
    );
    const usd = BranchItemPrice(
      currency: 'USD',
      originalMinor: 1000,
      discountedMinor: 1200,
    );
    try {
      await expectLater(
        service.saveItem(
          branchId: 7,
          productId: 42,
          availability: BranchItemAvailability.available,
          substituteProductId: null,
          prices: const [
            usd,
            BranchItemPrice(
              currency: 'LBP',
              originalMinor: 1000,
              discountedMinor: null,
            ),
          ],
          exists: false,
        ),
        throwsA(isA<ApiProtocolException>()),
      );
      await expectLater(
        service.saveItem(
          branchId: 7,
          productId: 42,
          availability: BranchItemAvailability.available,
          substituteProductId: null,
          prices: const [
            BranchItemPrice(
              currency: 'USD',
              originalMinor: 1000,
              discountedMinor: null,
            ),
            BranchItemPrice(
              currency: 'USD',
              originalMinor: 1100,
              discountedMinor: null,
            ),
          ],
          exists: false,
        ),
        throwsA(isA<ApiProtocolException>()),
      );
      await expectLater(
        service.saveItem(
          branchId: 7,
          productId: 42,
          availability: BranchItemAvailability.available,
          substituteProductId: null,
          prices: const [usd],
          exists: false,
        ),
        throwsA(isA<ApiProtocolException>()),
      );
    } finally {
      http.close(force: true);
      await subscription.cancel();
      await server.close(force: true);
    }
  });
}

Map<String, Object?> _item() => {
  'branchId': 7,
  'productId': 42,
  'availability': 'available',
  'substituteProductId': null,
  'prices': [
    {'currency': 'USD', 'originalMinor': 1299, 'discountedMinor': 1099},
    {'currency': 'LBP', 'originalMinor': 11000000, 'discountedMinor': null},
  ],
};

final class _TokenStore implements SessionTokenStore {
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-test-only-token',
    sessionId: 1,
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
    principalKind: SessionPrincipalKind.employee,
  );

  @override
  Future<void> clear() async {}

  @override
  Future<void> write(StoredSessionToken session) async {}
}
