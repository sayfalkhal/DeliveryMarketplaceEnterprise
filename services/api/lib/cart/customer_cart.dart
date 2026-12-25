class CustomerCartLineInput {
  const CustomerCartLineInput({
    required this.storeId,
    required this.branchId,
    required this.productId,
    required this.quantity,
    this.customerNote = '',
  });

  final int storeId;
  final int branchId;
  final int productId;
  final int quantity;
  final String customerNote;
}

class CustomerCartLine {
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

  Map<String, Object?> toJson() => {
    'cartLineId': cartLineId,
    'storeId': storeId,
    'storeNameAr': storeNameAr,
    'storeNameEn': storeNameEn,
    'branchId': branchId,
    'branchAddress': branchAddress,
    'productId': productId,
    'productNameAr': productNameAr,
    'productNameEn': productNameEn,
    'quantity': quantity,
    'customerNote': customerNote,
    'available': available,
    'prices': [for (final price in prices) price.toJson()],
  };
}

class CustomerCartPrice {
  const CustomerCartPrice({
    required this.currency,
    required this.originalUnitPriceMinor,
    required this.effectiveUnitPriceMinor,
    required this.updatedAtUtc,
  });

  final String currency;
  final String originalUnitPriceMinor;
  final String effectiveUnitPriceMinor;
  final DateTime updatedAtUtc;

  Map<String, Object?> toJson() => {
    'currency': currency,
    'originalUnitPriceMinor': originalUnitPriceMinor,
    'effectiveUnitPriceMinor': effectiveUnitPriceMinor,
    'updatedAt': updatedAtUtc.toIso8601String(),
  };
}

class CustomerCart {
  const CustomerCart({required this.version, required this.lines});

  final int version;
  final List<CustomerCartLine> lines;

  Map<String, Object?> toJson() => {
    'version': version,
    'lines': [for (final line in lines) line.toJson()],
  };
}

class CustomerCartValidationException implements Exception {
  const CustomerCartValidationException();
}

class CustomerCartConflictException implements Exception {
  const CustomerCartConflictException();
}

class CustomerCartLineNotFoundException implements Exception {
  const CustomerCartLineNotFoundException();
}

class CustomerCartItemUnavailableException implements Exception {
  const CustomerCartItemUnavailableException();
}
