import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/catalog/excel_import/catalog_excel_import_service.dart';
import 'package:delivery_marketplace_api/catalog/excel_import/catalog_excel_import_repository.dart';
import 'package:delivery_marketplace_api/catalog/excel_import/catalog_xlsx_parser.dart';
import 'package:delivery_marketplace_api/catalog/excel_import/catalog_import.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/catalog/catalog_excel_import_routes.dart';
import 'package:excel_plus/excel_plus.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test(
    'money parser uses exact BIGINT bounds and rejects ambiguous XLSX numbers',
    () {
      final parser = CatalogXlsxParser();
      CatalogImportPreview parseMoney(
        CellValue usd,
        CellValue lbp, {
        CellValue? usdDiscount,
      }) {
        final workbook = Excel.createExcel();
        workbook.rename('Sheet1', 'Catalog');
        final sheet = workbook['Catalog'];
        sheet.appendRow([
          for (final header in [
            'barcode',
            'name_ar',
            'name_en',
            'category_id',
            'branch_id',
            'usd_original',
            'lbp_original',
            'usd_discounted',
          ])
            TextCellValue(header),
        ]);
        sheet.appendRow([
          TextCellValue('T039-MONEY'),
          TextCellValue('اختبار'),
          TextCellValue('Money test'),
          IntCellValue(1),
          IntCellValue(1),
          usd,
          lbp,
          usdDiscount,
        ]);
        return parser.parse(Uint8List.fromList(workbook.save()!));
      }

      final maximum = parseMoney(
        TextCellValue('92233720368547758.07'),
        TextCellValue('9223372036854775807'),
      );
      expect(maximum.validRows, 1);
      expect(maximum.rows.single.prices.map((price) => price.originalMinor), [
        9223372036854775807,
        9223372036854775807,
      ]);

      final exactDiscountBoundary = parseMoney(
        TextCellValue('1.00'),
        TextCellValue('1'),
        usdDiscount: TextCellValue('1.00'),
      );
      expect(exactDiscountBoundary.validRows, 1);
      final exceededDiscountBoundary = parseMoney(
        TextCellValue('1.00'),
        TextCellValue('1'),
        usdDiscount: TextCellValue('1.01'),
      );
      expect(exceededDiscountBoundary.validRows, 0);
      expect(
        exceededDiscountBoundary.errors.any(
          (error) => error.code == 'discount_exceeds_original',
        ),
        isTrue,
      );

      for (final value in [
        '92233720368547758.08',
        '184467440737095517',
        '1.234',
      ]) {
        final parsed = parseMoney(TextCellValue(value), TextCellValue('1'));
        expect(parsed.validRows, 0, reason: 'USD $value must be rejected');
        expect(parsed.errors, isNotEmpty);
      }
      final lbpOverflow = parseMoney(
        TextCellValue('1.00'),
        TextCellValue('9223372036854775808'),
      );
      expect(lbpOverflow.validRows, 0);

      final ambiguousNumeric = parseMoney(
        DoubleCellValue(90071992547410.0),
        IntCellValue(1),
      );
      expect(ambiguousNumeric.validRows, 0);
      expect(
        ambiguousNumeric.errors.any(
          (error) => error.code == 'numeric_precision_ambiguous',
        ),
        isTrue,
      );

      final fractional = parseMoney(DoubleCellValue(1.25), IntCellValue(1));
      expect(fractional.validRows, 1);
      expect(fractional.rows.single.prices.first.originalMinor, 125);

      for (final (amount, expectedMinor) in [
        (0.29, 29),
        (0.58, 58),
        (19.99, 1999),
      ]) {
        final commonDecimal = parseMoney(
          DoubleCellValue(amount),
          IntCellValue(1),
        );
        expect(commonDecimal.validRows, 1, reason: 'USD $amount is exact');
        expect(
          commonDecimal.rows.single.prices.first.originalMinor,
          expectedMinor,
        );
      }

      expect(90071992547409.90, 90071992547409.91);
      final ambiguousAdjacentCents = parseMoney(
        DoubleCellValue(90071992547409.91),
        IntCellValue(1),
      );
      expect(ambiguousAdjacentCents.validRows, 0);
      expect(
        ambiguousAdjacentCents.errors.any(
          (error) => error.code == 'numeric_precision_ambiguous',
        ),
        isTrue,
      );
    },
  );

  test('XLSX parser rejects multiple sheets and enforces 1,000-row / 32-column caps', () {
    final parser = CatalogXlsxParser();
    final multipleSheets = Excel.createExcel();
    multipleSheets.rename('Sheet1', 'Catalog');
    multipleSheets['Catalog'].appendRow([
      for (final header in [
        'barcode',
        'name_ar',
        'name_en',
        'category_id',
        'branch_id',
        'usd_original',
        'lbp_original',
      ])
        TextCellValue(header),
    ]);
    multipleSheets['Other'].appendRow([TextCellValue('second sheet')]);
    expect(
      () => parser.parse(Uint8List.fromList(multipleSheets.save()!)),
      throwsFormatException,
    );

    final tooManyColumns = Excel.createExcel();
    tooManyColumns.rename('Sheet1', 'Catalog');
    tooManyColumns['Catalog'].appendRow([
      for (final header in [
        'barcode',
        'name_ar',
        'name_en',
        'category_id',
        'branch_id',
        'usd_original',
        'lbp_original',
      ])
        TextCellValue(header),
      for (var index = 0; index < 26; index++) TextCellValue('extra_$index'),
    ]);
    expect(
      () => parser.parse(Uint8List.fromList(tooManyColumns.save()!)),
      throwsFormatException,
    );

    final rowBoundary = Excel.createExcel();
    rowBoundary.rename('Sheet1', 'Catalog');
    final sheet = rowBoundary['Catalog'];
    sheet.appendRow([
      for (final header in [
        'barcode',
        'name_ar',
        'name_en',
        'category_id',
        'branch_id',
        'usd_original',
        'lbp_original',
      ])
        TextCellValue(header),
    ]);
    for (var index = 0; index < 1000; index++) {
      sheet.appendRow(_row('T039-$index', 1, 1, '1.00', '10000'));
    }
    expect(
      parser.parse(Uint8List.fromList(rowBoundary.save()!)).totalRows,
      1000,
    );
    sheet.appendRow(_row('T039-1000', 1, 1, '1.00', '10000'));
    expect(
      () => parser.parse(Uint8List.fromList(rowBoundary.save()!)),
      throwsFormatException,
    );
  });

  test('real XLSX HTTP import validates without writes and commits atomically with audit context', () async {
    final connection = await _connect(_settings(Platform.environment));
    HttpServer? server;
    HttpClient? client;
    final schema = 't039_excel_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );

      final roles = <String, int>{};
      for (final key in ['importer', 'no-access']) {
        final row = await connection.execute(
          Sql.named('''
            INSERT INTO roles (role_key, display_name, is_system_role, is_staff_role)
            VALUES (@key, @label, FALSE, TRUE) RETURNING role_id
          '''),
          parameters: {'key': 't039.$pid.$key', 'label': 'T039 $key'},
        );
        roles[key] = row.single[0] as int;
      }
      Future<int> account(int roleId) async {
        final row = await connection.execute(
          Sql.named(
            "INSERT INTO accounts (role_id,status) VALUES (@roleId,'test-staff-active') RETURNING account_id",
          ),
          parameters: {'roleId': roleId},
        );
        return row.single[0] as int;
      }

      final admin = await AccountRepository(connection)
          .createAccount(roleKey: 'admin', status: 'test-staff-active');
      final importer = await account(roles['importer']!);
      final noAccess = await account(roles['no-access']!);
      final adminRole =
          (await connection.execute(
                "SELECT role_id FROM roles WHERE role_key='admin'",
              )).single[0]
              as int;
      await _grant(connection, adminRole, 'add');
      await _grant(connection, roles['importer']!, 'add');

      final store = await connection.execute(
        "INSERT INTO stores (name_en,name_ar,status) VALUES ('T039 test','اختبار T039','open') RETURNING store_id",
      );
      Future<int> branch(String suffix) async {
        final row = await connection.execute(
          Sql.named('''
            INSERT INTO store_branches (store_id,address,latitude,longitude,phone,opening_hours,delivery_zone)
            VALUES (@storeId,@address,33.9,35.5,@phone,'08:00-20:00','zone') RETURNING branch_id
          '''),
          parameters: {
            'storeId': store.single[0],
            'address': 'T039 $suffix',
            'phone': '+961710000$suffix',
          },
        );
        return row.single[0] as int;
      }

      final branchOne = await branch('01');
      final branchTwo = await branch('02');
      final categoryRow = await connection.execute(
        "INSERT INTO catalog_categories (name_ar,name_en) VALUES ('فئة T039','T039 category') RETURNING category_id",
      );
      final categoryId = categoryRow.single[0] as int;

      final authorization = AuthorizationService(
        AuthorizationRepository(connection),
      );
      final routes = CatalogExcelImportRoutes(
        CatalogExcelImportService(
          CatalogExcelImportRepository(connection),
          authorization,
        ),
      );
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final actor =
            int.tryParse(request.headers.value('x-test-actor') ?? '') ?? 0;
        if (routes.matches(request)) {
          await routes.handle(request, actorAccountId: actor);
        } else {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
        }
      });
      client = HttpClient();
      final base = Uri(
        scheme: 'http',
        host: server.address.address,
        port: server.port,
      );

      final bytes = _workbook([
        _row(
          '000012345678',
          categoryId,
          branchOne,
          '1.15',
          '1250000',
          usdDiscount: '0.00',
          lbpDiscount: '0',
        ),
        _row('000012345678', categoryId, branchTwo, '2.50', '2500000'),
      ]);
      final beforePreview = await _counts(connection);
      final preview = await _send(client, base, '/preview', importer, bytes);
      expect(preview.statusCode, HttpStatus.ok);
      expect(preview.body['totalRows'], 2);
      expect(preview.body['validRows'], 2);
      final parsedRows = preview.body['rows'] as List;
      expect(parsedRows.map((row) => row['barcode']), [
        '000012345678',
        '000012345678',
      ]);
      expect(
        (parsedRows.first['prices'] as List).map(
          (price) => price['originalMinor'],
        ),
        [115, 1250000],
      );
      expect(
        (parsedRows.first['prices'] as List).map(
          (price) => price['discountedMinor'],
        ),
        [0, 0],
        reason: 'zero-valued discounts are valid nonnegative amounts',
      );
      expect(
        await _counts(connection),
        beforePreview,
        reason: 'preview must not write any catalog or price rows',
      );

      final invalid = _workbook([
        _row('T039-WILL-NOT-WRITE', categoryId, branchOne, '5.00', '500000'),
        _row('T039-MISSING-LBP', categoryId, branchTwo, '6.00', null),
      ]);
      final invalidPreview = await _send(
        client,
        base,
        '/preview',
        importer,
        invalid,
      );
      expect(invalidPreview.statusCode, HttpStatus.ok);
      expect(invalidPreview.body['validRows'], 1);
      expect(
        (invalidPreview.body['errors'] as List).any(
          (e) => e['rowNumber'] == 3 && e['field'] == 'lbp_original',
        ),
        isTrue,
      );
      final beforeInvalidCommit = await _counts(connection);
      final invalidCommit = await _send(
        client,
        base,
        '/commit',
        importer,
        invalid,
      );
      expect(invalidCommit.statusCode, HttpStatus.badRequest);
      expect(invalidCommit.body['error'], 'invalid_rows');
      expect(
        await _counts(connection),
        beforeInvalidCommit,
        reason: 'commit containing any invalid row must be atomic',
      );

      final duplicatePair = await _send(
        client,
        base,
        '/preview',
        importer,
        _workbook([
          _row('T039-DUP-PAIR', categoryId, branchOne, '1.00', '10000'),
          _row('T039-DUP-PAIR', categoryId, branchOne, '1.00', '10000'),
        ]),
      );
      expect(duplicatePair.statusCode, HttpStatus.ok);
      expect(
        (duplicatePair.body['errors'] as List).any(
          (e) => e['code'] == 'duplicate_barcode_branch',
        ),
        isTrue,
      );

      final wrongBranch = await _send(
        client,
        base,
        '/preview',
        importer,
        _workbook([
          _row('T039-BAD-BRANCH', categoryId, 2147483647, '1.00', '10000'),
        ]),
      );
      expect(
        (wrongBranch.body['errors'] as List).any(
          (e) => e['code'] == 'branch_not_found',
        ),
        isTrue,
      );

      final deniedPreview = await _send(
        client,
        base,
        '/preview',
        noAccess,
        bytes,
      );
      final deniedCommit = await _send(
        client,
        base,
        '/commit',
        noAccess,
        bytes,
      );
      expect(deniedPreview.statusCode, HttpStatus.forbidden);
      expect(deniedCommit.statusCode, HttpStatus.forbidden);

      final beforeOverflow = await _counts(connection);
      final overflowWorkbook = _workbook([
        _row(
          'T039-OVERFLOW',
          categoryId,
          branchOne,
          '184467440737095517',
          '10000',
        ),
      ]);
      final overflowPreview = await _send(
        client,
        base,
        '/preview',
        importer,
        overflowWorkbook,
      );
      expect(overflowPreview.statusCode, HttpStatus.ok);
      expect(overflowPreview.body['validRows'], 0);
      final overflowCommit = await _send(
        client,
        base,
        '/commit',
        importer,
        overflowWorkbook,
      );
      expect(overflowCommit.statusCode, HttpStatus.badRequest);
      expect(overflowCommit.body['error'], 'invalid_rows');
      expect(await _counts(connection), beforeOverflow);

      final maxBoundaryWorkbook = _workbook([
        _row(
          'T039-MAX-MINOR',
          categoryId,
          branchOne,
          '92233720368547758.07',
          '9223372036854775807',
        ),
      ]);
      final maxBoundaryCommit = await _send(
        client,
        base,
        '/commit',
        admin.accountId,
        maxBoundaryWorkbook,
      );
      expect(maxBoundaryCommit.statusCode, HttpStatus.created);
      final maxBoundaryRows = await connection.execute(
        Sql.named('''SELECT currency,original_minor FROM branch_item_prices
          WHERE product_id=(SELECT product_id FROM catalog_products WHERE barcode='T039-MAX-MINOR')
          ORDER BY currency'''),
      );
      expect(maxBoundaryRows, hasLength(2));
      expect(maxBoundaryRows.map((row) => '${row[0]}:${row[1]}'), [
        'LBP:9223372036854775807',
        'USD:9223372036854775807',
      ]);

      final committed = await _send(
        client,
        base,
        '/commit',
        admin.accountId,
        bytes,
      );
      expect(committed.statusCode, HttpStatus.created);
      expect(committed.body['createdProducts'], 1);
      expect(committed.body['createdBranchItems'], 2);
      final reference = committed.body['importReference'] as String;
      expect(reference, matches(RegExp(r'^xlsx:[0-9a-f]{64}$')));
      final productRows = await connection.execute(
        Sql.named(
          'SELECT product_id,barcode FROM catalog_products WHERE barcode=@barcode',
        ),
        parameters: {'barcode': '000012345678'},
      );
      expect(productRows, hasLength(1));
      final productId = productRows.single[0] as int;
      final priceRows = await connection.execute(
        Sql.named('''SELECT branch_id,currency,original_minor,discounted_minor FROM branch_item_prices
          WHERE product_id=@productId ORDER BY branch_id,currency'''),
        parameters: {'productId': productId},
      );
      expect(priceRows, hasLength(4));
      expect(priceRows.map((row) => '${row[0]}:${row[1]}:${row[2]}').toSet(), {
        '$branchOne:USD:115',
        '$branchOne:LBP:1250000',
        '$branchTwo:USD:250',
        '$branchTwo:LBP:2500000',
      });
      expect(
        priceRows.where((row) => row[0] == branchOne).map((row) => row[3]),
        [0, 0],
      );
      final history = await connection.execute(
        Sql.named('''SELECT actor_account_id,change_reference,old_original_minor,old_discounted_minor
          FROM branch_item_price_history WHERE product_id=@productId'''),
        parameters: {'productId': productId},
      );
      expect(history, hasLength(4));
      for (final row in history) {
        expect(row[0], admin.accountId);
        expect(row[1], reference);
        expect(row[2], isNull);
        expect(row[3], isNull);
      }
      final countsAfterCommit = await _counts(connection);
      final repeated = await _send(
        client,
        base,
        '/commit',
        admin.accountId,
        bytes,
      );
      expect(repeated.statusCode, HttpStatus.badRequest);
      expect(repeated.body['error'], 'invalid_rows');
      expect(
        await _counts(connection),
        countsAfterCommit,
        reason: 're-import must not duplicate product, branch, price, or history data',
      );
    } finally {
      client?.close(force: true);
      await server?.close(force: true);
      await connection.execute('DROP SCHEMA IF EXISTS "$schema" CASCADE');
      await connection.close();
    }
  });
}

List<CellValue?> _row(
  String barcode,
  int categoryId,
  int branchId,
  String usd,
  String? lbp, {
  String? usdDiscount,
  String? lbpDiscount,
}) => [
  TextCellValue(barcode),
  TextCellValue('منتج تجريبي'),
  TextCellValue('Fixture product'),
  IntCellValue(categoryId),
  IntCellValue(branchId),
  TextCellValue(usd),
  if (lbp == null) null else TextCellValue(lbp),
  if (usdDiscount == null) null else TextCellValue(usdDiscount),
  if (lbpDiscount == null) null else TextCellValue(lbpDiscount),
];

Uint8List _workbook(List<List<CellValue?>> rows) {
  final workbook = Excel.createExcel();
  workbook.rename('Sheet1', 'Catalog');
  final sheet = workbook['Catalog'];
  sheet.appendRow([
    for (final header in [
      'barcode',
      'name_ar',
      'name_en',
      'category_id',
      'branch_id',
      'usd_original',
      'lbp_original',
      'usd_discounted',
      'lbp_discounted',
    ])
      TextCellValue(header),
  ]);
  for (final row in rows) {
    sheet.appendRow(row);
  }
  return Uint8List.fromList(workbook.save()!);
}

Future<List<int>> _counts(Connection connection) async {
  final result = <int>[];
  for (final table in [
    'catalog_products',
    'branch_items',
    'branch_item_prices',
    'branch_item_price_history',
  ]) {
    final rows = await connection.execute('SELECT count(*) FROM $table');
    result.add((rows.single[0] as int));
  }
  return result;
}

Future<void> _grant(Connection connection, int roleId, String action) async {
  final rows = await connection.execute(
    Sql.named(
      "SELECT permission_id FROM permissions WHERE screen_key='admin.catalog.products' AND action_key=@action",
    ),
    parameters: {'action': action},
  );
  if (rows.isEmpty)
    throw StateError('Missing admin.catalog.products/$action permission');
  await connection.execute(
    Sql.named(
      'INSERT INTO role_permission_grants(role_id,permission_id) VALUES(@roleId,@permissionId) ON CONFLICT DO NOTHING',
    ),
    parameters: {'roleId': roleId, 'permissionId': rows.single[0]},
  );
}

Future<_Response> _send(
  HttpClient client,
  Uri base,
  String suffix,
  int actor,
  Uint8List bytes,
) async {
  final request = await client.postUrl(
    base.resolve('/api/admin/catalog/excel-import$suffix'),
  );
  request.headers.set('x-test-actor', '$actor');
  request.headers.contentType = ContentType(
    'application',
    'vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  );
  request.add(bytes);
  final response = await request.close();
  final text = await utf8.decodeStream(response);
  return _Response(
    response.statusCode,
    jsonDecode(text) as Map<String, dynamic>,
  );
}

final class _Response {
  const _Response(this.statusCode, this.body);
  final int statusCode;
  final Map<String, dynamic> body;
}

String _requiredSetting(Map<String, String> environment, String name) {
  final value = environment[name]?.trim();
  if (value == null || value.isEmpty) {
    throw FormatException('Required environment variable $name is missing.');
  }
  return value;
}

_Settings _settings(Map<String, String> environment) => _Settings(
  host: _requiredSetting(environment, 'PGHOST'),
  port: int.parse(environment['PGPORT'] ?? '5432'),
  database: _requiredSetting(environment, 'PGDATABASE'),
  username: _requiredSetting(environment, 'PGUSER'),
  password: _requiredSetting(environment, 'PGPASSWORD'),
  sslMode: environment['PGSSLMODE'] == 'disable'
      ? SslMode.disable
      : SslMode.require,
);

Future<Connection> _connect(_Settings settings) => openPostgresConnection(
  host: settings.host,
  port: settings.port,
  database: settings.database,
  username: settings.username,
  password: settings.password,
  sslMode: settings.sslMode,
);

final class _Settings {
  const _Settings({
    required this.host,
    required this.port,
    required this.database,
    required this.username,
    required this.password,
    required this.sslMode,
  });
  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
  final SslMode sslMode;
}
