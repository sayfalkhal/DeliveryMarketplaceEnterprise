import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class CustomerCatalogStore {
  const CustomerCatalogStore({
    required this.storeId,
    required this.nameAr,
    required this.nameEn,
    required this.status,
    required this.logoUrl,
    required this.coverUrl,
  });

  final int storeId;
  final String nameAr;
  final String nameEn;
  final String status;
  final String? logoUrl;
  final String? coverUrl;

  String localizedName(String languageCode) =>
      languageCode == 'ar' ? nameAr : nameEn;

  factory CustomerCatalogStore.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['storeId'] is! int ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String ||
        value['status'] is! String ||
        (value['logoUrl'] != null && value['logoUrl'] is! String) ||
        (value['coverUrl'] != null && value['coverUrl'] is! String)) {
      throw const ApiProtocolException();
    }
    return CustomerCatalogStore(
      storeId: value['storeId'] as int,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
      status: value['status'] as String,
      logoUrl: value['logoUrl'] as String?,
      coverUrl: value['coverUrl'] as String?,
    );
  }
}

final class CustomerCatalogBranch {
  const CustomerCatalogBranch({
    required this.branchId,
    required this.storeId,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.phone,
    required this.openingHours,
    required this.deliveryZone,
    required this.isVisible,
  });

  final int branchId;
  final int storeId;
  final String address;
  final double latitude;
  final double longitude;
  final String phone;
  final String openingHours;
  final String deliveryZone;
  final bool isVisible;

  factory CustomerCatalogBranch.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['branchId'] is! int ||
        value['storeId'] is! int ||
        value['address'] is! String ||
        value['latitude'] is! num ||
        value['longitude'] is! num ||
        value['phone'] is! String ||
        value['openingHours'] is! String ||
        value['deliveryZone'] is! String ||
        value['isVisible'] is! bool) {
      throw const ApiProtocolException();
    }
    return CustomerCatalogBranch(
      branchId: value['branchId'] as int,
      storeId: value['storeId'] as int,
      address: value['address'] as String,
      latitude: (value['latitude'] as num).toDouble(),
      longitude: (value['longitude'] as num).toDouble(),
      phone: value['phone'] as String,
      openingHours: value['openingHours'] as String,
      deliveryZone: value['deliveryZone'] as String,
      isVisible: value['isVisible'] as bool,
    );
  }
}

final class CustomerCatalogPrice {
  const CustomerCatalogPrice({
    required this.currency,
    required this.originalMinor,
    required this.discountedMinor,
  });

  final String currency;
  final int originalMinor;
  final int? discountedMinor;

  factory CustomerCatalogPrice.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        !const {'USD', 'LBP'}.contains(value['currency']) ||
        value['originalMinor'] is! int ||
        (value['discountedMinor'] != null &&
            value['discountedMinor'] is! int)) {
      throw const ApiProtocolException();
    }
    return CustomerCatalogPrice(
      currency: value['currency'] as String,
      originalMinor: value['originalMinor'] as int,
      discountedMinor: value['discountedMinor'] as int?,
    );
  }

  bool get hasDiscount =>
      discountedMinor != null && discountedMinor! < originalMinor;
}

final class CustomerCatalogProductImage {
  const CustomerCatalogProductImage({
    required this.mediaId,
    required this.contentType,
    required this.position,
    required this.isPrimary,
    required this.sizeBytes,
  });

  final int mediaId;
  final String contentType;
  final int position;
  final bool isPrimary;
  final int sizeBytes;

  factory CustomerCatalogProductImage.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['mediaId'] is! int ||
        value['contentType'] is! String ||
        value['position'] is! int ||
        value['isPrimary'] is! bool ||
        value['sizeBytes'] is! int) {
      throw const ApiProtocolException();
    }
    return CustomerCatalogProductImage(
      mediaId: value['mediaId'] as int,
      contentType: value['contentType'] as String,
      position: value['position'] as int,
      isPrimary: value['isPrimary'] as bool,
      sizeBytes: value['sizeBytes'] as int,
    );
  }
}

final class CustomerCatalogProduct {
  const CustomerCatalogProduct({
    required this.productId,
    required this.nameAr,
    required this.nameEn,
    required this.description,
    required this.categoryId,
    required this.subcategoryId,
    required this.isAvailable,
    required this.prices,
    required this.media,
  });

  final int productId;
  final String nameAr;
  final String nameEn;
  final String? description;
  final int categoryId;
  final int? subcategoryId;
  final bool isAvailable;
  final List<CustomerCatalogPrice> prices;
  final List<CustomerCatalogProductImage> media;

  String localizedName(String languageCode) =>
      languageCode == 'ar' ? nameAr : nameEn;

  CustomerCatalogProductImage? get primaryImage {
    for (final image in media) {
      if (image.isPrimary) return image;
    }
    return media.isEmpty ? null : media.first;
  }

  factory CustomerCatalogProduct.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['productId'] is! int ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String ||
        (value['description'] != null && value['description'] is! String) ||
        value['categoryId'] is! int ||
        (value['subcategoryId'] != null && value['subcategoryId'] is! int) ||
        value['isAvailable'] is! bool ||
        value['prices'] is! List ||
        value['media'] is! List) {
      throw const ApiProtocolException();
    }
    final prices = (value['prices'] as List)
        .map(CustomerCatalogPrice.fromJson)
        .toList(growable: false);
    if (prices.map((price) => price.currency).toSet().length != prices.length) {
      throw const ApiProtocolException();
    }
    return CustomerCatalogProduct(
      productId: value['productId'] as int,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
      description: value['description'] as String?,
      categoryId: value['categoryId'] as int,
      subcategoryId: value['subcategoryId'] as int?,
      isAvailable: value['isAvailable'] as bool,
      prices: prices,
      media: (value['media'] as List)
          .map(CustomerCatalogProductImage.fromJson)
          .toList(growable: false),
    );
  }
}

final class CustomerCatalogService {
  const CustomerCatalogService(this._apiClient);

  final ApiClient _apiClient;
  ApiClient get apiClient => _apiClient;

  Future<List<CustomerCatalogStore>> listStores() async {
    final response = await _apiClient.getJson('/api/stores');
    final rows = response['stores'];
    if (rows is! List) throw const ApiProtocolException();
    return rows.map(CustomerCatalogStore.fromJson).toList(growable: false);
  }

  Future<List<CustomerCatalogBranch>> listBranches(int storeId) async {
    _validateId(storeId);
    final response = await _apiClient.getJson('/api/stores/$storeId/branches');
    final rows = response['branches'];
    if (rows is! List) throw const ApiProtocolException();
    final branches = rows
        .map(CustomerCatalogBranch.fromJson)
        .toList(growable: false);
    if (branches.any((branch) => branch.storeId != storeId)) {
      throw const ApiProtocolException();
    }
    return branches.where((branch) => branch.isVisible).toList(growable: false);
  }

  Future<List<CustomerCatalogProduct>> listProducts(int branchId) async {
    _validateId(branchId);
    final response = await _apiClient.getJson(
      '/api/branches/$branchId/products',
    );
    final rows = response['products'];
    if (rows is! List) throw const ApiProtocolException();
    final products = rows
        .map(CustomerCatalogProduct.fromJson)
        .toList(growable: false);
    return products
        .where((product) => product.isAvailable)
        .toList(growable: false);
  }

  Future<Uint8List> getStoreMedia({
    required int storeId,
    required String kind,
  }) {
    _validateId(storeId);
    if (!const {'logo', 'cover'}.contains(kind)) {
      throw const ApiProtocolException();
    }
    return _apiClient.getBytes('/api/stores/$storeId/media/$kind');
  }

  Future<Uint8List> getProductMedia({
    required int productId,
    required int mediaId,
  }) {
    _validateId(productId);
    _validateId(mediaId);
    return _apiClient.getBytes(
      '/api/catalog/products/$productId/media/$mediaId',
    );
  }

  static void _validateId(int id) {
    if (id <= 0) throw const ApiProtocolException();
  }
}
