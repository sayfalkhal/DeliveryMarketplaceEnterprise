import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_api/catalog/excel_import/catalog_excel_import_service.dart';
import 'package:delivery_marketplace_api/catalog/excel_import/catalog_import.dart';

const catalogExcelImportContentType =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const catalogExcelImportMaxBytes = 5 * 1024 * 1024;

final class CatalogExcelImportRoutes {
  const CatalogExcelImportRoutes(this._service);

  final CatalogExcelImportService _service;

  bool matches(HttpRequest request) =>
      request.method == 'POST' &&
      const {
        '/api/admin/catalog/excel-import/preview',
        '/api/admin/catalog/excel-import/commit',
      }.contains(request.uri.path);

  Future<void> handle(
    HttpRequest request, {
    required int actorAccountId,
  }) async {
    final path = request.uri.path;
    final isPreview = path.endsWith('/preview');
    if (!isPreview && !path.endsWith('/commit')) {
      return _respond(request.response, HttpStatus.notFound, {
        'error': 'not_found',
      });
    }
    if (request.headers.contentType?.mimeType !=
        catalogExcelImportContentType) {
      return _respond(request.response, HttpStatus.unsupportedMediaType, {
        'error': 'xlsx_required',
      });
    }
    if (request.contentLength > catalogExcelImportMaxBytes) {
      return _respond(request.response, HttpStatus.requestEntityTooLarge, {
        'error': 'file_too_large',
      });
    }
    final Uint8List? bytes;
    try {
      bytes = await _readBytes(request);
    } on TimeoutException {
      return _respond(request.response, HttpStatus.requestTimeout, {
        'error': 'request_timeout',
      });
    }
    if (bytes == null) {
      return _respond(request.response, HttpStatus.requestEntityTooLarge, {
        'error': 'file_too_large',
      });
    }
    if (bytes.isEmpty) {
      return _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_workbook',
      });
    }

    try {
      if (isPreview) {
        final preview = await _service.preview(actorAccountId, bytes: bytes);
        return await _respond(
          request.response,
          HttpStatus.ok,
          _previewJson(preview),
        );
      }
      final result = await _service.commit(actorAccountId, bytes: bytes);
      return await _respond(request.response, HttpStatus.created, {
        'createdProducts': result.createdProducts,
        'createdBranchItems': result.createdBranchItems,
        'importReference': result.importReference,
      });
    } on CatalogImportAuthorizationException {
      return await _respond(request.response, HttpStatus.forbidden, {
        'error': 'forbidden',
      });
    } on CatalogImportValidationException catch (error) {
      return await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_rows',
        ..._previewJson(error.preview),
      });
    } on FormatException {
      return await _respond(request.response, HttpStatus.badRequest, {
        'error': 'invalid_workbook',
      });
    } catch (_) {
      return await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_server_error',
      });
    }
  }

  Map<String, Object?> _previewJson(CatalogImportPreview preview) => {
    'totalRows': preview.totalRows,
    'validRows': preview.validRows,
    'rows': [for (final row in preview.rows) _rowJson(row)],
    'errors': [
      for (final error in preview.errors)
        {
          'rowNumber': error.rowNumber,
          'field': error.field,
          'code': error.code,
        },
    ],
  };

  Map<String, Object?> _rowJson(CatalogImportRow row) => {
    'rowNumber': row.rowNumber,
    'barcode': row.barcode,
    'nameAr': row.nameAr,
    'nameEn': row.nameEn,
    'categoryId': row.categoryId,
    'branchId': row.branchId,
    'internalCode': row.internalCode,
    'description': row.description,
    'subcategoryId': row.subcategoryId,
    'prices': [
      for (final price in row.prices)
        {
          'currency': price.currency.name,
          'originalMinor': price.originalMinor,
          'discountedMinor': price.discountedMinor,
        },
    ],
  };

  Future<Uint8List?> _readBytes(HttpRequest request) async {
    final builder = BytesBuilder(copy: false);
    var tooLarge = false;
    final completed = Completer<Uint8List?>();
    late final StreamSubscription<List<int>> subscription;
    subscription = request.listen(
      (chunk) {
        if (!tooLarge &&
            builder.length + chunk.length > catalogExcelImportMaxBytes) {
          tooLarge = true;
        } else if (!tooLarge) {
          builder.add(chunk);
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!completed.isCompleted) completed.completeError(error, stack);
      },
      onDone: () {
        if (!completed.isCompleted) {
          completed.complete(tooLarge ? null : builder.takeBytes());
        }
      },
      cancelOnError: true,
    );
    final timer = Timer(const Duration(seconds: 30), () {
      if (completed.isCompleted) return;
      completed.completeError(
        TimeoutException('XLSX upload exceeded the 30 second deadline.'),
      );
      unawaited(subscription.cancel());
    });
    try {
      return await completed.future;
    } finally {
      timer.cancel();
    }
  }

  Future<void> _respond(
    HttpResponse response,
    int statusCode,
    Object body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }
}
