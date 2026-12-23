import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/excel_import/catalog_excel_import_panel.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final oldPicker = FilePickerPlatform.instance;
  tearDown(() => FilePickerPlatform.instance = oldPicker);

  testWidgets('rejects an oversized selected workbook before preview', (
    tester,
  ) async {
    FilePickerPlatform.instance = _Picker(Uint8List(5 * 1024 * 1024 + 1));
    final apiClient = ApiClient(
      baseUri: Uri(scheme: 'http', host: '127.0.0.1', port: 9),
      tokenStore: _TokenStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CatalogExcelImportPanel(apiClient: apiClient, canImport: true),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('catalog-excel-import-pick')));
    await tester.pumpAndSettle();
    expect(find.textContaining('smaller'), findsOneWidget);
    expect(find.byKey(const Key('catalog-excel-import-preview')), findsNothing);
  });

  testWidgets('hides file controls when import permission is denied', (
    tester,
  ) async {
    final apiClient = ApiClient(
      baseUri: Uri(scheme: 'http', host: '127.0.0.1', port: 9),
      tokenStore: _TokenStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CatalogExcelImportPanel(apiClient: apiClient, canImport: false),
        ),
      ),
    );
    expect(find.byKey(const Key('catalog-excel-import-pick')), findsNothing);
    expect(find.textContaining('permission'), findsOneWidget);
  });
}

final class _Picker extends FilePickerPlatform {
  _Picker(this.bytes);
  final Uint8List bytes;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => _PickedFile(bytes);
}

final class _PickedFile extends PlatformFile {
  _PickedFile(this.bytes);
  final Uint8List bytes;
  @override
  String get name => 'catalog.xlsx';
  @override
  Uri get uri => Uri.dataFromBytes(bytes);
  @override
  Future<Uint8List> readAsBytes() async => bytes;
  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
  @override
  int? lengthSync() => bytes.length;
  @override
  Future<int?> length() async => bytes.length;
  @override
  XFile get xFile => XFile.fromData(bytes, name: name, length: bytes.length);
}

final class _TokenStore implements SessionTokenStore {
  @override
  Future<StoredSessionToken?> read() async => StoredSessionToken(
    token: 'fixture-test-only-token',
    sessionId: 39,
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
    principalKind: SessionPrincipalKind.employee,
  );
  @override
  Future<void> clear() async {}
  @override
  Future<void> write(StoredSessionToken session) async {}
}
