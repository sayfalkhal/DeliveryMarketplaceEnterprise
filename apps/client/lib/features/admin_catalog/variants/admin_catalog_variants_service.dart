import 'package:delivery_marketplace_client/core/network/api_client.dart';

enum CatalogVariantKind { size, color, flavor }

final class CatalogVariant {
  const CatalogVariant({
    required this.variantId,
    required this.productId,
    required this.kind,
    required this.nameAr,
    required this.nameEn,
  });

  final int variantId;
  final int productId;
  final CatalogVariantKind kind;
  final String nameAr;
  final String nameEn;

  String localizedName(String languageCode) =>
      languageCode == 'ar' ? nameAr : nameEn;

  factory CatalogVariant.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['variantId'] is! int ||
        value['productId'] is! int ||
        value['variantType'] is! String ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String) {
      throw const ApiProtocolException();
    }
    final kind = switch (value['variantType']) {
      'size' => CatalogVariantKind.size,
      'color' => CatalogVariantKind.color,
      'flavor' => CatalogVariantKind.flavor,
      _ => throw const ApiProtocolException(),
    };
    return CatalogVariant(
      variantId: value['variantId'] as int,
      productId: value['productId'] as int,
      kind: kind,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
    );
  }
}

final class AdminCatalogVariantsService {
  const AdminCatalogVariantsService(this._apiClient);

  final ApiClient _apiClient;

  Future<List<CatalogVariant>> listVariants(int productId) async {
    _validateProductId(productId);
    final response = await _apiClient.getJson(
      _productPath(productId),
      authenticated: true,
    );
    final values = response['variants'];
    if (values is! List) throw const ApiProtocolException();
    final variants = values
        .map(CatalogVariant.fromJson)
        .toList(growable: false);
    if (variants.any((variant) => variant.productId != productId)) {
      throw const ApiProtocolException();
    }
    return variants;
  }

  Future<CatalogVariant> createVariant({
    required int productId,
    required CatalogVariantKind kind,
    required String nameAr,
    required String nameEn,
  }) async {
    _validateNames(productId, nameAr, nameEn);
    final response = await _apiClient.postJson(
      _productPath(productId),
      _body(kind, nameAr, nameEn),
      authenticated: true,
    );
    return _variantResponse(response, productId);
  }

  Future<CatalogVariant> updateVariant({
    required int productId,
    required int variantId,
    required CatalogVariantKind kind,
    required String nameAr,
    required String nameEn,
  }) async {
    _validateNames(productId, nameAr, nameEn);
    if (variantId <= 0) throw const ApiProtocolException();
    final response = await _apiClient.putJson(
      '${_productPath(productId)}/$variantId',
      _body(kind, nameAr, nameEn),
      authenticated: true,
    );
    return _variantResponse(response, productId);
  }

  Future<void> deleteVariant({
    required int productId,
    required int variantId,
  }) async {
    _validateProductId(productId);
    if (variantId <= 0) throw const ApiProtocolException();
    await _apiClient.deleteJson(
      '${_productPath(productId)}/$variantId',
      authenticated: true,
    );
  }

  CatalogVariant _variantResponse(
    Map<String, dynamic> response,
    int productId,
  ) {
    final variant = CatalogVariant.fromJson(response['variant']);
    if (variant.productId != productId) throw const ApiProtocolException();
    return variant;
  }

  Map<String, Object?> _body(
    CatalogVariantKind kind,
    String nameAr,
    String nameEn,
  ) => {
    'variantType': kind.name,
    'nameAr': nameAr.trim(),
    'nameEn': nameEn.trim(),
  };

  String _productPath(int productId) =>
      '/api/admin/catalog/products/$productId/variants';

  void _validateNames(int productId, String nameAr, String nameEn) {
    _validateProductId(productId);
    if (nameAr.trim().isEmpty || nameEn.trim().isEmpty) {
      throw const ApiProtocolException();
    }
  }

  void _validateProductId(int productId) {
    if (productId <= 0) throw const ApiProtocolException();
  }
}
