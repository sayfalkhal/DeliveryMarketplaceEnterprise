import 'dart:typed_data';

import 'package:delivery_marketplace_api/catalog/branch_items/branch_item.dart';
import 'package:delivery_marketplace_api/catalog/money/minor_units.dart';
import 'package:excel_plus/excel_plus.dart';

import 'catalog_import.dart';

class CatalogXlsxParser {
  static const maxBytes = 5 * 1024 * 1024;
  static const maxWorksheetRows = 1002;
  static const maxWorksheetColumns = 32;
  static final BigInt _maxSignedBigint = BigInt.from(catalogMaxSignedMinor);
  // Excel stores numeric cells as IEEE-754 doubles. Beyond this minor-unit
  // range, adjacent integer amounts cannot be represented exactly.
  static final BigInt _maxExactDoubleInteger = BigInt.parse('9007199254740991');
  // At 2^46 USD, a double's spacing is larger than one cent, so distinct
  // cent amounts can collapse to the same Excel numeric cell value.
  static const double _firstAmbiguousUsdCell = 70368744177664.0;

  static const _requiredHeaders = {
    'barcode',
    'name_ar',
    'name_en',
    'category_id',
    'branch_id',
    'usd_original',
    'lbp_original',
  };
  static const _optionalHeaders = {
    'internal_code',
    'description',
    'subcategory_id',
    'usd_discounted',
    'lbp_discounted',
  };

  CatalogImportPreview parse(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw const FormatException(
        'XLSX file must be between 1 byte and 5 MiB.',
      );
    }
    if (bytes.length < 4 ||
        bytes[0] != 0x50 ||
        bytes[1] != 0x4b ||
        !((bytes[2] == 0x03 && bytes[3] == 0x04) ||
            (bytes[2] == 0x05 && bytes[3] == 0x06))) {
      throw const FormatException('A valid XLSX workbook is required.');
    }
    final Excel workbook;
    try {
      workbook = Excel.decodeBytes(bytes, maxRows: maxWorksheetRows);
    } on ExcelException {
      throw const FormatException(
        'The XLSX workbook is invalid or unreadable.',
      );
    } catch (_) {
      throw const FormatException(
        'The XLSX workbook is invalid or unreadable.',
      );
    }
    if (workbook.tables.length != 1) {
      throw const FormatException(
        'The XLSX import template must contain exactly one worksheet.',
      );
    }
    final sheet = workbook.tables.values.first;
    final rawRows = sheet.rows;
    if (rawRows.length >= maxWorksheetRows ||
        rawRows.any((row) => row.length > maxWorksheetColumns)) {
      throw const FormatException(
        'XLSX worksheet exceeds the row or column limit.',
      );
    }
    final formulaErrors = <CatalogImportRowError>[];
    for (var rowIndex = 0; rowIndex < rawRows.length; rowIndex++) {
      final row = rawRows[rowIndex];
      for (var column = 0; column < row.length; column++) {
        if (row[column]?.value is FormulaCellValue) {
          formulaErrors.add(
            CatalogImportRowError(
              rowNumber: rowIndex + 1,
              field: 'workbook',
              code: 'formula_not_allowed',
            ),
          );
          break;
        }
      }
    }
    if (formulaErrors.isNotEmpty) {
      return CatalogImportPreview(
        totalRows: 0,
        validRows: 0,
        rows: const [],
        errors: List.unmodifiable(formulaErrors),
      );
    }

    if (rawRows.isEmpty) {
      throw const FormatException('XLSX worksheet headers are missing.');
    }
    final headerIndexes = <String, int>{};
    final headerErrors = <CatalogImportRowError>[];
    final header = rawRows.first;
    for (var column = 0; column < header.length; column++) {
      final cell = header[column];
      if (cell == null || cell.value == null) continue;
      if (cell.value is! TextCellValue) {
        headerErrors.add(
          CatalogImportRowError(
            rowNumber: 1,
            field: 'header',
            code: 'invalid_header',
          ),
        );
        continue;
      }
      final name = (cell.value as TextCellValue).value.toString().trim();
      if (name.isEmpty) continue;
      if (!(_requiredHeaders.contains(name) ||
              _optionalHeaders.contains(name)) ||
          headerIndexes.containsKey(name)) {
        headerErrors.add(
          CatalogImportRowError(
            rowNumber: 1,
            field: name,
            code: headerIndexes.containsKey(name)
                ? 'duplicate_header'
                : 'unknown_header',
          ),
        );
      } else {
        headerIndexes[name] = column;
      }
    }
    for (final required in _requiredHeaders) {
      if (!headerIndexes.containsKey(required)) {
        headerErrors.add(
          CatalogImportRowError(
            rowNumber: 1,
            field: required,
            code: 'missing_header',
          ),
        );
      }
    }
    if (headerErrors.isNotEmpty) {
      return CatalogImportPreview(
        totalRows: 0,
        validRows: 0,
        rows: const [],
        errors: List.unmodifiable(headerErrors),
      );
    }

    final parsedRows = <CatalogImportRow>[];
    final errors = <CatalogImportRowError>[];
    var totalRows = 0;
    for (var rowIndex = 1; rowIndex < rawRows.length; rowIndex++) {
      final cells = rawRows[rowIndex];
      if (cells.every((cell) => cell?.value == null)) continue;
      totalRows++;
      final rowNumber = rowIndex + 1;
      final rowErrors = <CatalogImportRowError>[];
      String? text(String name, {bool required = false}) {
        final index = headerIndexes[name];
        final cell = index == null || index >= cells.length
            ? null
            : cells[index];
        if (cell == null || cell.value == null) {
          if (required) rowErrors.add(_error(rowNumber, name, 'required'));
          return null;
        }
        if (cell.value is! TextCellValue) {
          rowErrors.add(_error(rowNumber, name, 'text_required'));
          return null;
        }
        final value = (cell.value as TextCellValue).value.toString().trim();
        if (required && value.isEmpty) {
          rowErrors.add(_error(rowNumber, name, 'required'));
        }
        return value.isEmpty ? null : value;
      }

      int? integer(String name, {bool required = false}) {
        final cell = _cell(cells, headerIndexes[name]);
        if (cell == null || cell.value == null) {
          if (required) rowErrors.add(_error(rowNumber, name, 'required'));
          return null;
        }
        final value = cell.value;
        final int? parsed = switch (value) {
          IntCellValue() => value.value,
          TextCellValue() => int.tryParse(value.value.toString().trim()),
          DoubleCellValue()
              when value.value.isFinite &&
                  value.value == value.value.roundToDouble() =>
            value.value.toInt(),
          _ => null,
        };
        if (parsed == null || parsed <= 0) {
          rowErrors.add(_error(rowNumber, name, 'positive_integer_required'));
          return null;
        }
        return parsed;
      }

      int? money(String name, {required bool usd, required bool required}) {
        final cell = _cell(cells, headerIndexes[name]);
        if (cell == null || cell.value == null) {
          if (required) rowErrors.add(_error(rowNumber, name, 'required'));
          return null;
        }
        final cellValue = cell.value;
        final String? source;
        if (cellValue is TextCellValue) {
          source = cellValue.value.toString().trim();
        } else if (cellValue is IntCellValue) {
          source = cellValue.value.toString();
        } else if (cellValue is DoubleCellValue) {
          if (!cellValue.value.isFinite ||
              (usd && cellValue.value.abs() >= _firstAmbiguousUsdCell)) {
            rowErrors.add(
              _error(rowNumber, name, 'numeric_precision_ambiguous'),
            );
            return null;
          }
          source = cellValue.value.toString();
        } else {
          source = null;
        }
        if (source == null) {
          rowErrors.add(_error(rowNumber, name, 'invalid_amount'));
          return null;
        }
        final pattern = usd ? RegExp(r'^\d+(?:\.\d{1,2})?$') : RegExp(r'^\d+$');
        if (!pattern.hasMatch(source)) {
          rowErrors.add(
            _error(rowNumber, name, usd ? 'invalid_usd' : 'invalid_lbp'),
          );
          return null;
        }
        final pieces = source.split('.');
        final BigInt? major = BigInt.tryParse(pieces.first);
        final BigInt? fractional = usd && pieces.length == 2
            ? BigInt.tryParse(pieces[1].padRight(2, '0'))
            : BigInt.zero;
        if (major == null || fractional == null) {
          rowErrors.add(_error(rowNumber, name, 'invalid_amount'));
          return null;
        }
        final minor = usd ? major * BigInt.from(100) + fractional : major;
        if (cellValue is IntCellValue && minor > _maxExactDoubleInteger) {
          rowErrors.add(_error(rowNumber, name, 'numeric_precision_ambiguous'));
          return null;
        }
        if (cellValue is DoubleCellValue) {
          final roundTripped = usd ? minor.toDouble() / 100 : minor.toDouble();
          if (minor > _maxExactDoubleInteger ||
              roundTripped != cellValue.value) {
            rowErrors.add(
              _error(rowNumber, name, 'numeric_precision_ambiguous'),
            );
            return null;
          }
        }
        if (minor > _maxSignedBigint) {
          rowErrors.add(_error(rowNumber, name, 'amount_out_of_range'));
          return null;
        }
        if ((required && minor <= BigInt.zero) ||
            (!required && minor < BigInt.zero)) {
          rowErrors.add(
            _error(
              rowNumber,
              name,
              required ? 'positive_amount_required' : 'invalid_amount',
            ),
          );
          return null;
        }
        return minor.toInt();
      }

      final barcode = text('barcode', required: true);
      final nameAr = text('name_ar', required: true);
      final nameEn = text('name_en', required: true);
      final categoryId = integer('category_id', required: true);
      final branchId = integer('branch_id', required: true);
      final subcategoryId = integer('subcategory_id');
      final internalCode = text('internal_code');
      final description = text('description');
      final usdOriginal = money('usd_original', usd: true, required: true);
      final usdDiscounted = money('usd_discounted', usd: true, required: false);
      final lbpOriginal = money('lbp_original', usd: false, required: true);
      final lbpDiscounted = money(
        'lbp_discounted',
        usd: false,
        required: false,
      );
      if (usdOriginal != null &&
          usdDiscounted != null &&
          usdDiscounted > usdOriginal) {
        rowErrors.add(
          _error(rowNumber, 'usd_discounted', 'discount_exceeds_original'),
        );
      }
      if (lbpOriginal != null &&
          lbpDiscounted != null &&
          lbpDiscounted > lbpOriginal) {
        rowErrors.add(
          _error(rowNumber, 'lbp_discounted', 'discount_exceeds_original'),
        );
      }
      if (rowErrors.isNotEmpty ||
          barcode == null ||
          nameAr == null ||
          nameEn == null ||
          categoryId == null ||
          branchId == null ||
          usdOriginal == null ||
          lbpOriginal == null) {
        errors.addAll(rowErrors);
        continue;
      }
      parsedRows.add(
        CatalogImportRow(
          rowNumber: rowNumber,
          barcode: barcode,
          nameAr: nameAr,
          nameEn: nameEn,
          categoryId: categoryId,
          branchId: branchId,
          internalCode: internalCode,
          description: description,
          subcategoryId: subcategoryId,
          prices: [
            BranchItemPrice(
              currency: BranchItemCurrency.USD,
              originalMinor: usdOriginal,
              discountedMinor: usdDiscounted,
            ),
            BranchItemPrice(
              currency: BranchItemCurrency.LBP,
              originalMinor: lbpOriginal,
              discountedMinor: lbpDiscounted,
            ),
          ],
        ),
      );
    }
    return CatalogImportPreview(
      totalRows: totalRows,
      validRows: parsedRows.length,
      rows: List.unmodifiable(parsedRows),
      errors: List.unmodifiable(errors),
    );
  }

  Data? _cell(List<Data?> row, int? index) =>
      index == null || index >= row.length ? null : row[index];

  CatalogImportRowError _error(int rowNumber, String field, String code) =>
      CatalogImportRowError(rowNumber: rowNumber, field: field, code: code);
}
