import 'package:delivery_marketplace_client/core/network/api_client.dart';

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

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

final class CustomerCustomCartLine {
  const CustomerCustomCartLine({
    required this.customLineId,
    required this.sourceStoreName,
    required this.description,
    required this.imageId,
    required this.quantity,
    required this.customerNote,
  });

  final int customLineId;
  final String sourceStoreName;
  final String? description;
  final String? imageId;
  final int quantity;
  final String customerNote;

  factory CustomerCustomCartLine.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'customLineId',
          'sourceStoreName',
          'description',
          'imageId',
          'quantity',
          'customerNote',
          'pricingStatus',
        }).isNotEmpty ||
        value['customLineId'] is! int ||
        (value['customLineId'] as int) <= 0 ||
        value['sourceStoreName'] is! String ||
        (value['sourceStoreName'] as String).trim().isEmpty ||
        (value['description'] != null && value['description'] is! String) ||
        (value['imageId'] != null &&
            (value['imageId'] is! String ||
                !RegExp(r'^[0-9a-f]{32}$')
                    .hasMatch(value['imageId'] as String))) ||
        value['quantity'] is! int ||
        (value['quantity'] as int) < 1 ||
        (value['quantity'] as int) > 99 ||
        value['customerNote'] is! String ||
        value['pricingStatus'] != 'unknown' ||
        ((value['description'] as String?)?.trim().isEmpty ?? true) &&
            value['imageId'] == null) {
      throw const ApiProtocolException();
    }
    return CustomerCustomCartLine(
      customLineId: value['customLineId'] as int,
      sourceStoreName: value['sourceStoreName'] as String,
      description: value['description'] as String?,
      imageId: value['imageId'] as String?,
      quantity: value['quantity'] as int,
      customerNote: value['customerNote'] as String,
    );
  }
}

final class CustomerCustomImageSelection {
  const CustomerCustomImageSelection(this.bytes, this.contentType);

  final Uint8List bytes;
  final String contentType;
}

abstract interface class CustomerCustomImagePicker {
  Future<CustomerCustomImageSelection?> pickImage();
}

final class FilePickerCustomerCustomImagePicker
    implements CustomerCustomImagePicker {
  const FilePickerCustomerCustomImagePicker();

  @override
  Future<CustomerCustomImageSelection?> pickImage() async {
    final file = await FilePicker.pickFile(type: FileType.image);
    if (file == null) return null;
    final extension = (file.extension ?? file.name.split('.').last)
        .toLowerCase();
    final contentType = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => null,
    };
    final bytes = await file.readAsBytes();
    if (contentType == null || bytes.isEmpty) {
      throw const ApiProtocolException();
    }
    return CustomerCustomImageSelection(bytes, contentType);
  }
}

final class CustomerCart {
  const CustomerCart({
    required this.version,
    required this.lines,
    this.customLines = const [],
  });
  final int version;
  final List<CustomerCartLine> lines;
  final List<CustomerCustomCartLine> customLines;

  factory CustomerCart.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['version'] is! int ||
        value['lines'] is! List ||
        (value['customLines'] != null && value['customLines'] is! List)) {
      throw const ApiProtocolException();
    }
    return CustomerCart(
      version: value['version'] as int,
      lines: (value['lines'] as List)
          .map(CustomerCartLine.fromJson)
          .toList(growable: false),
      customLines: (value['customLines'] as List? ?? const [])
          .map(CustomerCustomCartLine.fromJson)
          .toList(growable: false),
    );
  }
}

final class CustomerCartService {
  const CustomerCartService(this._api);
  final ApiClient _api;
  ApiClient get apiClient => _api;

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

  Future<String> uploadCustomItemImage(
    Uint8List bytes,
    String contentType,
  ) async {
    if (bytes.isEmpty ||
        !const {
          'image/jpeg',
          'image/png',
          'image/webp',
        }.contains(contentType)) {
      throw const ApiProtocolException();
    }
    final response = await _api.postBytes(
      '/api/customer/cart/custom-item-images',
      bytes,
      contentType: contentType,
      authenticated: true,
    );
    final imageId = response['imageId'];
    if (imageId is! String || !RegExp(r'^[0-9a-f]{32}$').hasMatch(imageId)) {
      throw const ApiProtocolException();
    }
    return imageId;
  }

  Future<Uint8List> customItemImage(String imageId) {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(imageId)) {
      throw const ApiProtocolException();
    }
    return _api.getBytes(
      '/api/customer/cart/custom-item-images/$imageId',
      authenticated: true,
    );
  }

  Future<CustomerCart> addCustomLine({
    required int expectedVersion,
    required String sourceStoreName,
    required String? description,
    required String? imageId,
    required int quantity,
    required String customerNote,
  }) async {
    final payload = _customLinePayload(
      expectedVersion: expectedVersion,
      sourceStoreName: sourceStoreName,
      description: description,
      imageId: imageId,
      quantity: quantity,
      customerNote: customerNote,
    );
    final response = await _api.postJson('/api/customer/cart/custom-lines', {
      ...payload,
    }, authenticated: true);
    return CustomerCart.fromJson(_responseCart(response));
  }

  Future<CustomerCart> updateCustomLine({
    required int version,
    required CustomerCustomCartLine line,
    required String sourceStoreName,
    required String? description,
    required String? imageId,
    required int quantity,
    required String customerNote,
  }) async {
    final payload = _customLinePayload(
      expectedVersion: version,
      sourceStoreName: sourceStoreName,
      description: description,
      imageId: imageId,
      quantity: quantity,
      customerNote: customerNote,
    );
    final response = await _api.patchJson(
      '/api/customer/cart/custom-lines/${line.customLineId}',
      payload,
      authenticated: true,
    );
    return CustomerCart.fromJson(_responseCart(response));
  }

  Future<CustomerCart> removeCustomLine({
    required int version,
    required CustomerCustomCartLine line,
  }) async {
    if (version < 0 || line.customLineId <= 0) {
      throw const ApiProtocolException();
    }
    final response = await _api.deleteJson(
      '/api/customer/cart/custom-lines/${line.customLineId}?expectedVersion=$version',
      authenticated: true,
    );
    return CustomerCart.fromJson(_responseCart(response));
  }

  Map<String, Object?> _customLinePayload({
    required int expectedVersion,
    required String sourceStoreName,
    required String? description,
    required String? imageId,
    required int quantity,
    required String customerNote,
  }) {
    final storeName = sourceStoreName.trim();
    final cleanDescription = description?.trim();
    if (expectedVersion < 0 ||
        storeName.isEmpty ||
        (cleanDescription?.isEmpty ?? true) && imageId == null ||
        (imageId != null && !RegExp(r'^[0-9a-f]{32}$').hasMatch(imageId)) ||
        quantity < 1 ||
        quantity > 99 ||
        customerNote.trim().length > 500) {
      throw const ApiProtocolException();
    }
    return {
      'expectedVersion': expectedVersion,
      'sourceStoreName': storeName,
      if (cleanDescription?.isNotEmpty == true) 'description': cleanDescription,
      if (imageId != null) 'imageId': imageId,
      'quantity': quantity,
      'customerNote': customerNote.trim(),
    };
  }

  static Object? _responseCart(Map<String, dynamic> response) => response;
}
