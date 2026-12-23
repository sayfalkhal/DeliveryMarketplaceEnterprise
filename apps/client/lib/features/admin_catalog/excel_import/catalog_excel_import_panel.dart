import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/excel_import/admin_catalog_excel_import_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

final class CatalogExcelImportPanel extends StatefulWidget {
  const CatalogExcelImportPanel({
    super.key,
    required this.apiClient,
    required this.canImport,
  });

  final ApiClient apiClient;
  final bool canImport;

  @override
  State<CatalogExcelImportPanel> createState() =>
      _CatalogExcelImportPanelState();
}

final class _CatalogExcelImportPanelState
    extends State<CatalogExcelImportPanel> {
  late AdminCatalogExcelImportService _service;
  Uint8List? _fileBytes;
  String? _fileName;
  CatalogImportPreview? _previewResult;
  CatalogImportResult? _result;
  List<CatalogImportError> _errors = const [];
  bool _busy = false;
  String? _failure;

  @override
  void initState() {
    super.initState();
    _service = AdminCatalogExcelImportService(widget.apiClient);
  }

  @override
  void didUpdateWidget(covariant CatalogExcelImportPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apiClient != widget.apiClient) {
      _service = AdminCatalogExcelImportService(widget.apiClient);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.excelImportTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            if (!widget.canImport)
              Text(l10n.excelImportNoPermission)
            else ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    key: const Key('catalog-excel-import-pick'),
                    onPressed: _busy ? null : _pickFile,
                    icon: const Icon(Icons.upload_file),
                    label: Text(l10n.excelImportChooseFile),
                  ),
                  if (_fileName case final fileName?)
                    Text(fileName, key: const Key('catalog-excel-import-file')),
                  if (_fileBytes != null)
                    FilledButton.tonal(
                      key: const Key('catalog-excel-import-preview'),
                      onPressed: _busy ? null : _runPreview,
                      child: Text(l10n.excelImportPreview),
                    ),
                  if (_previewResult != null &&
                      _result == null &&
                      _previewResult!.totalRows > 0 &&
                      _previewResult!.errors.isEmpty)
                    FilledButton(
                      key: const Key('catalog-excel-import-commit'),
                      onPressed: _busy ? null : _commit,
                      child: Text(l10n.excelImportCommit),
                    ),
                  if (_busy)
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              if (_fileBytes == null && _failure == 'no_file') ...[
                const SizedBox(height: 8),
                Text(l10n.excelImportNoFile),
              ],
              if (_failure == 'size') ...[
                const SizedBox(height: 8),
                Text(l10n.excelImportFileTooLarge),
              ],
              if (_failure == 'preview') ...[
                const SizedBox(height: 8),
                Text(l10n.excelImportPreviewFailed),
                TextButton(
                  onPressed: _busy ? null : _runPreview,
                  child: Text(l10n.excelImportRetry),
                ),
              ],
              if (_failure == 'commit') ...[
                const SizedBox(height: 8),
                Text(l10n.excelImportCommitFailed),
                TextButton(
                  onPressed: _busy ? null : _commit,
                  child: Text(l10n.excelImportRetry),
                ),
              ],
              if (_previewResult case final preview?) ...[
                const SizedBox(height: 16),
                Text('${l10n.excelImportRows}: ${preview.totalRows}'),
                Text('${l10n.excelImportValidRows}: ${preview.validRows}'),
                if (preview.rows.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ...preview.rows.map((row) => _rowTile(row, l10n)),
                ],
                if (preview.errors.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(l10n.excelImportInvalidRows),
                  ),
                ..._errors.map((error) => _errorTile(error, l10n)),
              ],
              if (_result case final result?) ...[
                const SizedBox(height: 12),
                Text(
                  '${l10n.excelImportSuccess}: '
                  '${result.createdProducts} / ${result.createdBranchItems}',
                  key: const Key('catalog-excel-import-success'),
                ),
                SelectableText(result.importReference),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _errorTile(CatalogImportError error, AppLocalizations l10n) =>
      ListTile(
        key: ValueKey(
          'catalog-excel-import-error-${error.rowNumber}-${error.field}',
        ),
        dense: true,
        leading: const Icon(Icons.error_outline),
        title: Text('${l10n.excelImportRow} ${error.rowNumber}'),
        subtitle: Text(
          '${l10n.excelImportField}: ${error.field} · '
          '${l10n.excelImportError}: ${error.code}',
        ),
      );

  Widget _rowTile(CatalogImportRow row, AppLocalizations l10n) {
    final usd = row.prices.firstWhere(
      (price) => price.currency == CatalogImportCurrency.usd,
    );
    final lbp = row.prices.firstWhere(
      (price) => price.currency == CatalogImportCurrency.lbp,
    );
    return Card(
      key: ValueKey('catalog-excel-import-row-${row.rowNumber}'),
      margin: const EdgeInsets.only(top: 8),
      child: ListTile(
        title: Text(
          '${l10n.catalogBarcode}: ${row.barcode}\n'
          '${l10n.catalogNameEnglish}: ${row.nameEn}\n'
          '${l10n.catalogNameArabic}: ${row.nameAr}',
        ),
        subtitle: Text(
          '${l10n.branch}: ${row.branchId}\n'
          '${l10n.usdCurrency}: ${_formatUsd(usd.originalMinor)}'
          '${usd.discountedMinor == null ? '' : ' / ${_formatUsd(usd.discountedMinor!)}'}\n'
          '${l10n.lbpCurrency}: ${lbp.originalMinor}'
          '${lbp.discountedMinor == null ? '' : ' / ${lbp.discountedMinor}'}',
        ),
        isThreeLine: true,
      ),
    );
  }

  String _formatUsd(int minor) =>
      '${minor ~/ 100}.${(minor % 100).toString().padLeft(2, '0')}';

  Future<void> _pickFile() async {
    setState(() {
      _failure = null;
      _result = null;
      _previewResult = null;
      _errors = const [];
    });
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['xlsx'],
      );
      if (!mounted || file == null) return;
      final knownLength = await file.length();
      if (knownLength == 0) {
        setState(() {
          _fileBytes = null;
          _fileName = file.name;
          _failure = 'no_file';
        });
        return;
      }
      if (knownLength != null && knownLength > catalogExcelMaximumBytes) {
        setState(() {
          _fileBytes = null;
          _fileName = file.name;
          _failure = 'size';
        });
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty) {
        setState(() {
          _fileBytes = null;
          _fileName = file.name;
          _failure = 'no_file';
        });
        return;
      }
      if (bytes.length > catalogExcelMaximumBytes) {
        setState(() {
          _fileBytes = null;
          _fileName = file.name;
          _failure = 'size';
        });
        return;
      }
      setState(() {
        _fileBytes = bytes;
        _fileName = file.name;
        _failure = null;
      });
      await _runPreview();
    } on ApiProtocolException {
      if (!mounted) return;
      setState(() => _failure = 'size');
    } catch (_) {
      if (!mounted) return;
      setState(() => _failure = 'preview');
    }
  }

  Future<void> _runPreview() async {
    final bytes = _fileBytes;
    if (bytes == null) {
      setState(() => _failure = 'no_file');
      return;
    }
    setState(() {
      _busy = true;
      _failure = null;
      _result = null;
      _previewResult = null;
      _errors = const [];
    });
    try {
      final preview = await _service.preview(bytes);
      if (!mounted) return;
      setState(() {
        _previewResult = preview;
        _errors = preview.errors;
      });
    } catch (_) {
      if (mounted) setState(() => _failure = 'preview');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _commit() async {
    final bytes = _fileBytes;
    final preview = _previewResult;
    if (bytes == null || preview == null || preview.errors.isNotEmpty) return;
    setState(() {
      _busy = true;
      _failure = null;
      _result = null;
      _errors = const [];
    });
    try {
      final result = await _service.commit(bytes);
      if (!mounted) return;
      setState(() => _result = result);
    } on CatalogImportCommitException catch (error) {
      if (!mounted) return;
      setState(() {
        _failure = 'commit';
        _errors = error.errors;
      });
    } catch (_) {
      if (mounted) setState(() => _failure = 'commit');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
