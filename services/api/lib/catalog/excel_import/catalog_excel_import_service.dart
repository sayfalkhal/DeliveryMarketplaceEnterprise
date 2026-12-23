import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:postgres/postgres.dart';

import 'catalog_excel_import_repository.dart';
import 'catalog_import.dart';
import 'catalog_xlsx_parser.dart';

class CatalogExcelImportService {
  CatalogExcelImportService(this._repository, this._authorization);

  final CatalogExcelImportRepository _repository;
  final AuthorizationService _authorization;
  final CatalogXlsxParser _parser = CatalogXlsxParser();

  Future<CatalogImportPreview> preview(
    int actorAccountId, {
    required Uint8List bytes,
  }) async {
    await _authorize(actorAccountId);
    final parsed = _parser.parse(bytes);
    if (parsed.errors.isNotEmpty || parsed.rows.isEmpty) return parsed;
    final errors = _validateWorkbookRows(parsed.rows);
    errors.addAll(await _repository.validateReferences(parsed.rows));
    final invalidRows = errors.map((error) => error.rowNumber).toSet();
    final validRows = parsed.rows
        .where((row) => !invalidRows.contains(row.rowNumber))
        .toList(growable: false);
    return CatalogImportPreview(
      totalRows: parsed.totalRows,
      validRows: validRows.length,
      rows: List.unmodifiable(validRows),
      errors: List.unmodifiable(errors),
    );
  }

  Future<CatalogImportResult> commit(
    int actorAccountId, {
    required Uint8List bytes,
  }) async {
    await _authorize(actorAccountId);
    final parsed = _parser.parse(bytes);
    var previewResult = parsed;
    if (parsed.errors.isEmpty && parsed.rows.isNotEmpty) {
      final errors = _validateWorkbookRows(parsed.rows);
      errors.addAll(await _repository.validateReferences(parsed.rows));
      final invalidRows = errors.map((error) => error.rowNumber).toSet();
      final validRows = parsed.rows
          .where((row) => !invalidRows.contains(row.rowNumber))
          .toList(growable: false);
      previewResult = CatalogImportPreview(
        totalRows: parsed.totalRows,
        validRows: validRows.length,
        rows: List.unmodifiable(validRows),
        errors: List.unmodifiable(errors),
      );
    }
    if (previewResult.errors.isNotEmpty || previewResult.validRows == 0) {
      throw CatalogImportValidationException(previewResult);
    }
    final importReference = 'xlsx:${sha256.convert(bytes)}';
    try {
      final attempt = await _repository.commit(
        rows: parsed.rows,
        actorAccountId: actorAccountId,
        importReference: importReference,
        totalRows: parsed.totalRows,
      );
      if (attempt.errors.isNotEmpty) {
        throw CatalogImportValidationException(
          CatalogImportPreview(
            totalRows: parsed.totalRows,
            validRows: 0,
            rows: const [],
            errors: List.unmodifiable(attempt.errors),
          ),
        );
      }
      return CatalogImportResult(
        createdProducts: attempt.createdProducts,
        createdBranchItems: attempt.createdBranchItems,
        importReference: importReference,
      );
    } on ServerException catch (error) {
      if (error.code == '23505' || error.code == '23503') {
        throw CatalogImportValidationException(
          CatalogImportPreview(
            totalRows: parsed.totalRows,
            validRows: 0,
            rows: const [],
            errors: [
              CatalogImportRowError(
                rowNumber: parsed.rows.first.rowNumber,
                field: 'row',
                code: 'concurrent_conflict',
              ),
            ],
          ),
        );
      }
      rethrow;
    }
  }

  List<CatalogImportRowError> _validateWorkbookRows(
    List<CatalogImportRow> rows,
  ) {
    final errors = <CatalogImportRowError>[];
    final barcodeOwners = <String, CatalogImportRow>{};
    final barcodeBranches = <String, Map<int, CatalogImportRow>>{};
    final codeOwners = <String, CatalogImportRow>{};
    for (final row in rows) {
      final previousBarcode = barcodeOwners[row.barcode];
      if (previousBarcode == null) {
        barcodeOwners[row.barcode] = row;
        barcodeBranches[row.barcode] = {row.branchId: row};
      } else {
        final sameBranch = barcodeBranches[row.barcode]![row.branchId];
        if (sameBranch != null) {
          errors.add(_error(row, 'barcode', 'duplicate_barcode_branch'));
        } else {
          barcodeBranches[row.barcode]![row.branchId] = row;
        }
        if (!_sameProduct(previousBarcode, row)) {
          errors.add(
            _error(previousBarcode, 'barcode', 'product_attributes_mismatch'),
          );
          errors.add(_error(row, 'barcode', 'product_attributes_mismatch'));
        }
      }
      final internalCode = row.internalCode ?? row.barcode;
      final codeOwner = codeOwners[internalCode];
      if (codeOwner != null && codeOwner.barcode != row.barcode) {
        errors.add(
          _error(codeOwner, 'internal_code', 'duplicate_internal_code'),
        );
        errors.add(_error(row, 'internal_code', 'duplicate_internal_code'));
      } else {
        codeOwners[internalCode] = row;
      }
    }
    return errors;
  }

  bool _sameProduct(CatalogImportRow first, CatalogImportRow second) =>
      first.nameAr == second.nameAr &&
      first.nameEn == second.nameEn &&
      first.categoryId == second.categoryId &&
      first.subcategoryId == second.subcategoryId &&
      (first.internalCode ?? first.barcode) ==
          (second.internalCode ?? second.barcode) &&
      first.description == second.description;

  CatalogImportRowError _error(
    CatalogImportRow row,
    String field,
    String code,
  ) =>
      CatalogImportRowError(rowNumber: row.rowNumber, field: field, code: code);

  Future<void> _authorize(int actorAccountId) async {
    if (actorAccountId <= 0 ||
        !await _authorization.allowsAction(
          accountId: actorAccountId,
          screenKey: 'admin.catalog.products',
          action: AuthorizationAction.add,
        )) {
      throw const CatalogImportAuthorizationException();
    }
  }
}

class CatalogImportAuthorizationException implements Exception {
  const CatalogImportAuthorizationException();
}

class CatalogImportValidationException implements Exception {
  const CatalogImportValidationException(this.preview);

  final CatalogImportPreview preview;
}
