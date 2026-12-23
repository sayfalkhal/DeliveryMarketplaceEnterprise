import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';

const catalogExcelContentType =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const catalogExcelMaximumBytes = 5 * 1024 * 1024;

enum CatalogImportCurrency { usd, lbp }

final class CatalogImportPrice {
  const CatalogImportPrice({
    required this.currency,
    required this.originalMinor,
    required this.discountedMinor,
  });

  final CatalogImportCurrency currency;
  final int originalMinor;
  final int? discountedMinor;

  factory CatalogImportPrice.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['currency'] is! String ||
        value['originalMinor'] is! int ||
        (value['discountedMinor'] != null &&
            value['discountedMinor'] is! int)) {
      throw const ApiProtocolException();
    }
    final currency = switch (value['currency']) {
      'USD' => CatalogImportCurrency.usd,
      'LBP' => CatalogImportCurrency.lbp,
      _ => throw const ApiProtocolException(),
    };
    return CatalogImportPrice(
      currency: currency,
      originalMinor: value['originalMinor'] as int,
      discountedMinor: value['discountedMinor'] as int?,
    );
  }
}

final class CatalogImportRow {
  const CatalogImportRow({
    required this.rowNumber,
    required this.barcode,
    required this.nameAr,
    required this.nameEn,
    required this.categoryId,
    required this.branchId,
    required this.internalCode,
    required this.description,
    required this.subcategoryId,
    required this.prices,
  });

  final int rowNumber;
  final String barcode;
  final String nameAr;
  final String nameEn;
  final int categoryId;
  final int branchId;
  final String? internalCode;
  final String? description;
  final int? subcategoryId;
  final List<CatalogImportPrice> prices;

  factory CatalogImportRow.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['rowNumber'] is! int ||
        value['barcode'] is! String ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String ||
        value['categoryId'] is! int ||
        value['branchId'] is! int ||
        (value['internalCode'] != null && value['internalCode'] is! String) ||
        (value['description'] != null && value['description'] is! String) ||
        (value['subcategoryId'] != null && value['subcategoryId'] is! int) ||
        value['prices'] is! List) {
      throw const ApiProtocolException();
    }
    return CatalogImportRow(
      rowNumber: value['rowNumber'] as int,
      barcode: value['barcode'] as String,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
      categoryId: value['categoryId'] as int,
      branchId: value['branchId'] as int,
      internalCode: value['internalCode'] as String?,
      description: value['description'] as String?,
      subcategoryId: value['subcategoryId'] as int?,
      prices: (value['prices'] as List)
          .map(CatalogImportPrice.fromJson)
          .toList(growable: false),
    ).validate();
  }

  CatalogImportRow validate() {
    final currencies = prices.map((price) => price.currency).toSet();
    if (currencies.length != 2 ||
        !currencies.contains(CatalogImportCurrency.usd) ||
        !currencies.contains(CatalogImportCurrency.lbp)) {
      throw const ApiProtocolException();
    }
    return this;
  }
}

final class CatalogImportError {
  const CatalogImportError({
    required this.rowNumber,
    required this.field,
    required this.code,
  });

  final int rowNumber;
  final String field;
  final String code;

  factory CatalogImportError.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['rowNumber'] is! int ||
        value['field'] is! String ||
        value['code'] is! String) {
      throw const ApiProtocolException();
    }
    return CatalogImportError(
      rowNumber: value['rowNumber'] as int,
      field: value['field'] as String,
      code: value['code'] as String,
    );
  }
}

final class CatalogImportPreview {
  const CatalogImportPreview({
    required this.totalRows,
    required this.validRows,
    required this.rows,
    required this.errors,
  });

  final int totalRows;
  final int validRows;
  final List<CatalogImportRow> rows;
  final List<CatalogImportError> errors;

  factory CatalogImportPreview.fromJson(Map<String, dynamic> value) {
    if (value['totalRows'] is! int ||
        value['validRows'] is! int ||
        value['rows'] is! List ||
        value['errors'] is! List) {
      throw const ApiProtocolException();
    }
    final preview = CatalogImportPreview(
      totalRows: value['totalRows'] as int,
      validRows: value['validRows'] as int,
      rows: (value['rows'] as List)
          .map(CatalogImportRow.fromJson)
          .toList(growable: false),
      errors: (value['errors'] as List)
          .map(CatalogImportError.fromJson)
          .toList(growable: false),
    );
    if (preview.totalRows < 0 ||
        preview.validRows < 0 ||
        preview.validRows > preview.totalRows ||
        preview.rows.length != preview.validRows) {
      throw const ApiProtocolException();
    }
    return preview;
  }
}

final class CatalogImportResult {
  const CatalogImportResult({
    required this.createdProducts,
    required this.createdBranchItems,
    required this.importReference,
  });

  final int createdProducts;
  final int createdBranchItems;
  final String importReference;

  factory CatalogImportResult.fromJson(Map<String, dynamic> value) {
    if (value['createdProducts'] is! int ||
        value['createdBranchItems'] is! int ||
        value['importReference'] is! String ||
        (value['createdProducts'] as int) < 0 ||
        (value['createdBranchItems'] as int) < 0 ||
        (value['importReference'] as String).isEmpty) {
      throw const ApiProtocolException();
    }
    return CatalogImportResult(
      createdProducts: value['createdProducts'] as int,
      createdBranchItems: value['createdBranchItems'] as int,
      importReference: value['importReference'] as String,
    );
  }
}

final class CatalogImportCommitException implements Exception {
  const CatalogImportCommitException(this.errors);

  final List<CatalogImportError> errors;
}

final class AdminCatalogExcelImportService {
  const AdminCatalogExcelImportService(this._apiClient);

  final ApiClient _apiClient;

  Future<CatalogImportPreview> preview(Uint8List bytes) async {
    _validateFile(bytes);
    final response = await _apiClient.postBytes(
      '/api/admin/catalog/excel-import/preview',
      bytes,
      contentType: catalogExcelContentType,
      authenticated: true,
    );
    return CatalogImportPreview.fromJson(response);
  }

  Future<CatalogImportResult> commit(Uint8List bytes) async {
    _validateFile(bytes);
    try {
      final response = await _apiClient.postBytes(
        '/api/admin/catalog/excel-import/commit',
        bytes,
        contentType: catalogExcelContentType,
        authenticated: true,
      );
      return CatalogImportResult.fromJson(response);
    } on ApiClientException catch (error) {
      if (error.code != 'invalid_rows') rethrow;
      final currentPreview = await preview(bytes);
      throw CatalogImportCommitException(currentPreview.errors);
    }
  }

  void _validateFile(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > catalogExcelMaximumBytes) {
      throw const ApiProtocolException();
    }
  }
}
