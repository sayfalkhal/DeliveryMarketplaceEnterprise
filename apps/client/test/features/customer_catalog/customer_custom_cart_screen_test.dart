import 'dart:convert';
import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_screen.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_cart_service.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_api_http_client.dart';

const _imageId = '0123456789abcdef0123456789abcdef';
final _validPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAFklEQVR4nGM8IafBwMDAxMDAwMDAAAANcgESOXKF8gAAAABJRU5ErkJggg==',
);

void main() {
  testWidgets('text-only custom request stays unpriced and sends no amount', (
    tester,
  ) async {
    final backend = _CustomCartBackend();
    final api = ApiClient(
      baseUri: Uri.parse('https://fixture.invalid/'),
      tokenStore: const _TokenStore(),
      httpClient: FakeApiHttpClient(backend.handle),
    );
    await tester.pumpWidget(
      MaterialApp(home: CustomerCartScreen(service: CustomerCartService(api))),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('customer-cart-custom-store-name')),
      'Outside shop',
    );
    await tester.enterText(
      find.byKey(const Key('customer-cart-custom-description')),
      'Fresh bread',
    );
    final addButton = find.byKey(const Key('customer-cart-custom-add'));
    await tester.ensureVisible(addButton);
    await tester.pumpAndSettle();
    await tester.tap(addButton);
    await tester.pumpAndSettle();

    expect(backend.customLinePost, {
      'expectedVersion': 0,
      'sourceStoreName': 'Outside shop',
      'description': 'Fresh bread',
      'quantity': 1,
      'customerNote': '',
    });
    expect(backend.customLinePost!.keys, isNot(contains('price')));
    expect(backend.customLinePost!.keys, isNot(contains('amount')));
    expect(
      find.byKey(const Key('customer-cart-custom-line-201')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('customer-cart-custom-price-status-201')),
      findsOneWidget,
    );
    expect(
      find.text('Price unknown. No amount is available for this request.'),
      findsOneWidget,
    );
    api.close(force: true);
  });

  testWidgets(
    'image custom request uploads, reads owner image, edits, and removes',
    (tester) async {
      final backend = _CustomCartBackend();
      final api = ApiClient(
        baseUri: Uri.parse('https://fixture.invalid/'),
        tokenStore: const _TokenStore(),
        httpClient: FakeApiHttpClient(backend.handle),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: CustomerCartScreen(
            service: CustomerCartService(api),
            imagePicker: _FixtureImagePicker(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('customer-cart-custom-store-name')),
        'Picture shop',
      );
      await tester.tap(
        find.byKey(const Key('customer-cart-custom-image-pick')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('customer-cart-custom-image-preview')),
        findsOneWidget,
      );
      final addButton = find.byKey(const Key('customer-cart-custom-add'));
      await tester.ensureVisible(addButton);
      await tester.pumpAndSettle();
      await tester.tap(addButton);
      await tester.pumpAndSettle();

      expect(backend.uploadPath, '/api/customer/cart/custom-item-images');
      expect(backend.uploadedContentType, 'image/png');
      expect(backend.customLinePost, {
        'expectedVersion': 0,
        'sourceStoreName': 'Picture shop',
        'imageId': _imageId,
        'quantity': 1,
        'customerNote': '',
      });
      expect(
        find.byKey(const Key('customer-cart-custom-image-$_imageId')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('customer-cart-custom-price-status-201')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('customer-cart-custom-store-201')),
        'Picture shop updated',
      );
      await tester.tap(find.byKey(const Key('customer-cart-custom-save-201')));
      await tester.pumpAndSettle();
      expect(
        backend.customLinePatch?['sourceStoreName'],
        'Picture shop updated',
      );
      expect(backend.customLinePatch?['imageId'], _imageId);

      await tester.tap(
        find.byKey(const Key('customer-cart-custom-remove-201')),
      );
      await tester.pumpAndSettle();
      expect(backend.customLineDeletePath, contains('expectedVersion='));
      expect(
        find.byKey(const Key('customer-cart-custom-line-201')),
        findsNothing,
      );
      expect(find.byKey(const Key('customer-cart-empty')), findsOneWidget);
      api.close(force: true);
    },
  );
}

final class _CustomCartBackend {
  int version = 0;
  bool hasLine = false;
  String? uploadPath;
  String? uploadedContentType;
  String? customLineDeletePath;
  Map<String, dynamic>? customLinePost;
  Map<String, dynamic>? customLinePatch;

  FakeApiResponse handle(
    String method,
    Uri uri,
    Map<String, String> headers,
    String body,
  ) {
    if (method == 'GET' && uri.path == '/api/customer/cart') {
      return (statusCode: 200, body: _cart());
    }
    if (method == 'GET' &&
        uri.path == '/api/customer/cart/custom-item-images/$_imageId') {
      return (
        statusCode: 200,
        body: {
          '_fakeBinaryBase64': base64Encode(_validPng),
          '_fakeContentType': 'image/png',
        },
      );
    }
    if (method == 'POST' &&
        uri.path == '/api/customer/cart/custom-item-images') {
      uploadPath = uri.path;
      uploadedContentType = headers['content-type'];
      return (statusCode: 201, body: {'imageId': _imageId});
    }
    if (method == 'POST' && uri.path == '/api/customer/cart/custom-lines') {
      customLinePost = jsonDecode(body) as Map<String, dynamic>;
      hasLine = true;
      version++;
      return (
        statusCode: 200,
        body: _cart(includeImage: customLinePost!.containsKey('imageId')),
      );
    }
    if (method == 'PATCH' &&
        uri.path == '/api/customer/cart/custom-lines/201') {
      customLinePatch = jsonDecode(body) as Map<String, dynamic>;
      version++;
      return (statusCode: 200, body: _cart(includeImage: true));
    }
    if (method == 'DELETE' &&
        uri.path == '/api/customer/cart/custom-lines/201') {
      customLineDeletePath = '${uri.path}?${uri.query}';
      hasLine = false;
      version++;
      return (statusCode: 200, body: _cart());
    }
    return (statusCode: 404, body: {'error': 'not_found'});
  }

  Map<String, Object?> _cart({bool includeImage = false}) => {
    'version': version,
    'lines': const [],
    'customLines': hasLine
        ? [
            {
              'customLineId': 201,
              'sourceStoreName':
                  customLinePatch?['sourceStoreName'] ??
                  customLinePost?['sourceStoreName'] ??
                  'Picture shop',
              'description': customLinePost?['description'],
              'imageId': includeImage ? _imageId : null,
              'quantity':
                  customLinePatch?['quantity'] ??
                  customLinePost?['quantity'] ??
                  1,
              'customerNote':
                  customLinePatch?['customerNote'] ??
                  customLinePost?['customerNote'] ??
                  '',
              'pricingStatus': 'unknown',
            },
          ]
        : const [],
  };
}

final class _FixtureImagePicker implements CustomerCustomImagePicker {
  @override
  Future<CustomerCustomImageSelection?> pickImage() async =>
      CustomerCustomImageSelection(Uint8List.fromList(_validPng), 'image/png');
}

final class _TokenStore implements SessionTokenStore {
  const _TokenStore();
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-customer-token',
    sessionId: 1,
    expiresAt: DateTime.utc(2030),
    principalKind: SessionPrincipalKind.customer,
  );
  @override
  Future<void> clear() async {}
  @override
  Future<void> write(StoredSessionToken session) async {}
}
