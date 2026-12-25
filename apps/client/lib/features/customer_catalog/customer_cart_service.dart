import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class CustomerCartLine {
  const CustomerCartLine({
    required this.cartLineId,
    required this.storeId,
    required this.storeNameAr,
    required this.storeNameEn,
    required this.branchId,
    required this.branchAddress,
    required this.productId,
    required this.productNameAr,
    required this.productNameEn,
    required this.quantity,
    required this.customerNote,
    required this.available,
    required this.prices,
  });

  final int cartLineId;
  final int storeId;
  final String storeNameAr;
  final String storeNameEn;
  final int branchId;
  final String branchAddress;
  final int productId;
  final String productNameAr;
  final String productNameEn;
  final int quantity;
  final String customerNote;
  final bool available;
  final List<CustomerCartPrice> prices;

  String productName(String locale) =>
      locale == 'ar' ? productNameAr : productNameEn;
  String storeName(String locale) => locale == 'ar' ? storeNameAr : storeNameEn;

  factory CustomerCartLine.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['cartLineId'] is! int ||
        value['storeId'] is! int ||
        value['storeNameAr'] is! String ||
        value['storeNameEn'] is! String ||
        value['branchId'] is! int ||
        value['branchAddress'] is! String ||
        value['productId'] is! int ||
        value['productNameAr'] is! String ||
        value['productNameEn'] is! String ||
        value['quantity'] is! int ||
        value['customerNote'] is! String ||
        value['available'] is! bool ||
        value['prices'] is! List) {
      throw const ApiProtocolException();
    }
    return CustomerCartLine(
      cartLineId: value['cartLineId'] as int,
      storeId: value['storeId'] as int,
      storeNameAr: value['storeNameAr'] as String,
      storeNameEn: value['storeNameEn'] as String,
      branchId: value['branchId'] as int,
      branchAddress: value['branchAddress'] as String,
      productId: value['productId'] as int,
      productNameAr: value['productNameAr'] as String,
      productNameEn: value['productNameEn'] as String,
      quantity: value['quantity'] as int,
      customerNote: value['customerNote'] as String,
      available: value['available'] as bool,
      prices: (value['prices'] as List)
          .map(CustomerCartPrice.fromJson)
          .toList(growable: false),
    );
  }
}

final class CustomerCartPrice {
  const CustomerCartPrice({
    required this.currency,
    required this.originalUnitPriceMinor,
    required this.effectiveUnitPriceMinor,
  });
  final String currency;
  final BigInt originalUnitPriceMinor;
  final BigInt effectiveUnitPriceMinor;

  factory CustomerCartPrice.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        !const {'USD', 'LBP'}.contains(value['currency']) ||
        value['originalUnitPriceMinor'] is! String ||
        value['effectiveUnitPriceMinor'] is! String ||
        value['updatedAt'] is! String ||
        DateTime.tryParse(value['updatedAt'] as String) == null) {
      throw const ApiProtocolException();
    }
    try {
      return CustomerCartPrice(
        currency: value['currency'] as String,
        originalUnitPriceMinor: BigInt.parse(
          value['originalUnitPriceMinor'] as String,
        ),
        effectiveUnitPriceMinor: BigInt.parse(
          value['effectiveUnitPriceMinor'] as String,
        ),
      );
    } on FormatException {
      throw const ApiProtocolException();
    }
  }
}

final class CustomerCart {
  const CustomerCart({required this.version, required this.lines});
  final int version;
  final List<CustomerCartLine> lines;

  factory CustomerCart.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['version'] is! int ||
        value['lines'] is! List) {
      throw const ApiProtocolException();
    }
    return CustomerCart(
      version: value['version'] as int,
      lines: (value['lines'] as List)
          .map(CustomerCartLine.fromJson)
          .toList(growable: false),
    );
  }
}

final class CustomerCartService {
  const CustomerCartService(this._api);
  final ApiClient _api;

  Future<CustomerCart> read() async => CustomerCart.fromJson(
    _responseCart(
      await _api.getJson('/api/customer/cart', authenticated: true),
    ),
  );

  Future<CustomerCart> add({
    required int storeId,
    required int branchId,
    required int productId,
    int quantity = 1,
    String customerNote = '',
  }) async {
    final current = await read();
    final response = await _api.postJson('/api/customer/cart', {
      'expectedVersion': current.version,
      'storeId': storeId,
      'branchId': branchId,
      'productId': productId,
      'quantity': quantity,
      'customerNote': customerNote,
    }, authenticated: true);
    return CustomerCart.fromJson(_responseCart(response));
  }

  Future<CustomerCart> update({
    required int version,
    required CustomerCartLine line,
    required int quantity,
    required String customerNote,
  }) async {
    final response = await _api.patchJson(
      '/api/customer/cart/lines/${line.cartLineId}',
      {
        'expectedVersion': version,
        'quantity': quantity,
        'customerNote': customerNote,
      },
      authenticated: true,
    );
    return CustomerCart.fromJson(_responseCart(response));
  }

  Future<CustomerCart> remove({
    required int version,
    required CustomerCartLine line,
  }) async {
    final response = await _api.deleteJson(
      '/api/customer/cart/lines/${line.cartLineId}?expectedVersion=$version',
      authenticated: true,
    );
    return CustomerCart.fromJson(_responseCart(response));
  }

  static Object? _responseCart(Map<String, dynamic> response) => response;
}
