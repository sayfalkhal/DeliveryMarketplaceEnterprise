import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/branch_items/branch_items_service.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/bulk_prices/bulk_branch_price_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'loads branch items and submits a two-currency bulk update with reference',
    () async {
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
        if (request.method == 'GET') {
          response.write(
            jsonEncode({
              'items': [_item(8, 42, 1299, 11000000)],
            }),
          );
        } else {
          response.write(
            jsonEncode({
              'count': 2,
              'updated': [
                _item(8, 42, 1399, 12000000),
                _item(8, 43, 2499, 22000000),
              ],
            }),
          );
        }
        await response.close();
      });
      final http = HttpClient();
      final service = BulkBranchPriceService(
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
      try {
        final listed = await service.listBranchItems(8);
        expect(listed.single.productId, 42);
        final updated = await service.updatePrices(
          branchId: 8,
          changeReference: '  INV-2026-0123  ',
          entries: [
            BranchItemPriceUpdate(
              productId: 42,
              prices: [
                const BranchItemPrice(
                  currency: 'USD',
                  originalMinor: 1399,
                  discountedMinor: 1199,
                ),
                const BranchItemPrice(
                  currency: 'LBP',
                  originalMinor: 12000000,
                  discountedMinor: null,
                ),
              ],
            ),
            BranchItemPriceUpdate(
              productId: 43,
              prices: [
                const BranchItemPrice(
                  currency: 'USD',
                  originalMinor: 2499,
                  discountedMinor: null,
                ),
                const BranchItemPrice(
                  currency: 'LBP',
                  originalMinor: 22000000,
                  discountedMinor: 20000000,
                ),
              ],
            ),
          ],
        );
        expect(updated.map((item) => item.productId).toSet(), {42, 43});
        final post = requests.last;
        expect(post.$1, 'POST');
        expect(post.$2, '/api/admin/catalog/branches/8/items/bulk-prices');
        expect(post.$3?['changeReference'], 'INV-2026-0123');
        expect((post.$3?['entries'] as List), hasLength(2));
        expect(((post.$3?['entries'] as List).first as Map)['prices'], [
          {'currency': 'USD', 'originalMinor': 1399, 'discountedMinor': 1199},
          {
            'currency': 'LBP',
            'originalMinor': 12000000,
            'discountedMinor': null,
          },
        ]);
      } finally {
        http.close(force: true);
        await subscription.cancel();
        await server.close(force: true);
      }
    },
  );

  test('rejects invalid, duplicate, empty, and oversized client updates before posting', () async {
    var posts = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final subscription = server.listen((request) async {
      if (request.method == 'POST') posts++;
      request.response.statusCode = HttpStatus.serviceUnavailable;
      request.response.write('{"error":"unavailable"}');
      await request.response.close();
    });
    final http = HttpClient();
    final service = BulkBranchPriceService(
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
    const valid = [
      BranchItemPrice(
        currency: 'USD',
        originalMinor: 100,
        discountedMinor: null,
      ),
      BranchItemPrice(
        currency: 'LBP',
        originalMinor: 10000,
        discountedMinor: null,
      ),
    ];
    try {
      await expectLater(
        service.updatePrices(
          branchId: 8,
          changeReference: 'ref',
          entries: const [],
        ),
        throwsA(isA<ApiProtocolException>()),
      );
      await expectLater(
        service.updatePrices(
          branchId: 8,
          changeReference: 'ref',
          entries: [
            const BranchItemPriceUpdate(productId: 42, prices: valid),
            const BranchItemPriceUpdate(productId: 42, prices: valid),
          ],
        ),
        throwsA(isA<ApiProtocolException>()),
      );
      await expectLater(
        service.updatePrices(
          branchId: 8,
          changeReference: ' ',
          entries: const [BranchItemPriceUpdate(productId: 42, prices: valid)],
        ),
        throwsA(isA<ApiProtocolException>()),
      );
      await expectLater(
        service.updatePrices(
          branchId: 8,
          changeReference: 'ref',
          entries: const [
            BranchItemPriceUpdate(
              productId: 42,
              prices: [
                BranchItemPrice(
                  currency: 'USD',
                  originalMinor: 100,
                  discountedMinor: 101,
                ),
                BranchItemPrice(
                  currency: 'LBP',
                  originalMinor: 10000,
                  discountedMinor: null,
                ),
              ],
            ),
          ],
        ),
        throwsA(isA<ApiProtocolException>()),
      );
      await expectLater(
        service.updatePrices(
          branchId: 8,
          changeReference: 'ref',
          entries: [
            const BranchItemPriceUpdate(
              productId: 42,
              prices: [
                BranchItemPrice(
                  currency: 'USD',
                  originalMinor: 100,
                  discountedMinor: null,
                ),
              ],
            ),
          ],
        ),
        throwsA(isA<ApiProtocolException>()),
      );
      expect(posts, 0);
    } finally {
      http.close(force: true);
      await subscription.cancel();
      await server.close(force: true);
    }
  });

  test('propagates server failure so the UI can retry', () async {
    var posts = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final subscription = server.listen((request) async {
      if (request.method == 'POST') posts++;
      request.response.statusCode = HttpStatus.serviceUnavailable;
      request.response.headers.contentType = ContentType.json;
      request.response.write('{"error":"unavailable"}');
      await request.response.close();
    });
    final http = HttpClient();
    final service = BulkBranchPriceService(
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
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        await expectLater(
          service.updatePrices(
            branchId: 8,
            changeReference: 'retry-ref',
            entries: const [
              BranchItemPriceUpdate(
                productId: 42,
                prices: [
                  BranchItemPrice(
                    currency: 'USD',
                    originalMinor: 100,
                    discountedMinor: null,
                  ),
                  BranchItemPrice(
                    currency: 'LBP',
                    originalMinor: 10000,
                    discountedMinor: null,
                  ),
                ],
              ),
            ],
          ),
          throwsA(isA<ApiClientException>()),
        );
      }
      expect(posts, 2);
    } finally {
      http.close(force: true);
      await subscription.cancel();
      await server.close(force: true);
    }
  });
}

Map<String, Object?> _item(int branchId, int productId, int usd, int lbp) => {
  'branchId': branchId,
  'productId': productId,
  'availability': 'available',
  'substituteProductId': null,
  'prices': [
    {'currency': 'USD', 'originalMinor': usd, 'discountedMinor': null},
    {'currency': 'LBP', 'originalMinor': lbp, 'discountedMinor': null},
  ],
};

final class _TokenStore implements SessionTokenStore {
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-test-only-token',
    sessionId: 38,
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
    principalKind: SessionPrincipalKind.employee,
  );

  @override
  Future<void> clear() async {}

  @override
  Future<void> write(StoredSessionToken session) async {}
}
