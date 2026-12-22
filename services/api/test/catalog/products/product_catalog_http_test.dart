import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/auth/otp/customer_otp_challenges.dart';
import 'package:delivery_marketplace_api/auth/otp/otp_service.dart';
import 'package:delivery_marketplace_api/auth/otp_transport/otp_transport.dart';
import 'package:delivery_marketplace_api/auth/password/password_hasher.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_policy.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_policy.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_service.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/catalog/products/product_catalog_repository.dart';
import 'package:delivery_marketplace_api/catalog/products/product_catalog_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/catalog/product_routes.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test('PostgreSQL and HTTP catalog CRUD preserves barcode and enforces permissions', () async {
    final settings = _settings(Platform.environment);
    final connection = await _connect(settings);
    Connection? sessionConnection;
    HttpServer? server;
    HttpClient? client;
    final schema =
        't034_catalog_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      sessionConnection = await _connect(settings);
      await sessionConnection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );

      final adminRole = await connection.execute(
        "SELECT role_id FROM roles WHERE role_key='admin'",
      );
      final limitedRole = await connection.execute(
        Sql.named('''
        INSERT INTO roles (role_key, display_name, is_system_role, is_staff_role)
        VALUES (@key, 'T034 limited', FALSE, TRUE) RETURNING role_id
      '''),
        parameters: {'key': 't034.limited.$pid'},
      );
      final admin = await AccountRepository(connection)
          .createAccount(roleKey: 'admin', status: 'test-staff-active');
      final limited = await connection.execute(
        Sql.named('''
        INSERT INTO accounts (role_id, status) VALUES (@roleId, 'test-staff-active')
        RETURNING account_id
      '''),
        parameters: {'roleId': limitedRole.single[0]},
      );

      const actions = [
        AuthorizationAction.view,
        AuthorizationAction.add,
        AuthorizationAction.edit,
        AuthorizationAction.delete,
      ];
      final actionKeys = {
        AuthorizationAction.view: 'view',
        AuthorizationAction.add: 'add',
        AuthorizationAction.edit: 'edit',
        AuthorizationAction.delete: 'delete',
      };
      for (final screen in [
        'admin.catalog.categories',
        'admin.catalog.products',
      ]) {
        for (final action in actions) {
          final row = await connection.execute(
            Sql.named('''
            SELECT permission_id FROM permissions
            WHERE screen_key=@screen AND action_key=@action
          '''),
            parameters: {'screen': screen, 'action': actionKeys[action]},
          );
          await connection.execute(
            Sql.named('''
            INSERT INTO role_permission_grants (role_id, permission_id)
            VALUES (@roleId, @permissionId) ON CONFLICT DO NOTHING
          '''),
            parameters: {
              'roleId': adminRole.single[0],
              'permissionId': row.single[0],
            },
          );
        }
      }

      final audit = AuditEventStore(connection);
      final staffPolicy = EmployeeAuthenticationPolicy.fromEnvironment(const {
        'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 'test-staff-active',
        'STAFF_LOGIN_MAX_ATTEMPTS': '5',
        'STAFF_LOGIN_WINDOW_SECONDS': '900',
        'STAFF_LOGIN_RATE_LIMIT_KEY': 'test-only-t034-rate-key-0123456789',
      });
      final customerPolicy = AccountEligibilityPolicy.fromEnvironment(const {
        'CUSTOMER_ELIGIBLE_STATUS_KEYS': 'test-customer-active',
      });
      final sessions = SessionService(
        connection: sessionConnection,
        auditEvents: AuditEventStore(sessionConnection),
        policy: SessionPolicy.fromEnvironment(const {
          'SESSION_TTL_SECONDS': '900',
        }),
        customerEligibilityPolicy: customerPolicy,
        employeeEligibilityPolicy: staffPolicy,
      );
      final credentials = EmployeeCredentialsRepository(connection);
      final passwordHasher = Argon2idPasswordHasher();
      final authorization = AuthorizationService(
        AuthorizationRepository(connection),
      );
      final employeeAuth = EmployeeAuthenticationService(
        auditEvents: audit,
        credentials: credentials,
        passwordHasher: passwordHasher,
        policy: staffPolicy,
        sessions: sessions,
        clock: DateTime.now,
      );
      final adminApi = AdminAccountManagementService(
        connection: connection,
        auditEventStore: audit,
        authorization: authorization,
        employeeCredentialsRepository: credentials,
        employeeAuthenticationPolicy: staffPolicy,
        passwordHasher: passwordHasher,
        roleScreenKey: 't034.roles',
        roleResourceKey: 't034.role-record',
        accountScreenKey: 't034.accounts',
        accountResourceKey: 't034.account-record',
      );
      final otp = CustomerOtpService(
        auditEvents: audit,
        challenges: CustomerOtpChallenges(
          connection: connection,
          auditEvents: audit,
          hmacKey: utf8.encode('test-only-t034-otp-hmac-key-long-enough-1234'),
          eligibilityPolicy: customerPolicy,
          now: DateTime.now,
        ),
        transport: _NoOtpDelivery(),
        policy: OtpPolicy.fromEnvironment(const {
          'OTP_VALIDITY_SECONDS': '120',
          'OTP_MAX_ATTEMPTS': '3',
          'OTP_CODE_LENGTH': '6',
          'OTP_RESEND_WINDOW_SECONDS': '600',
          'OTP_RESEND_MAX_REQUESTS': '3',
        }),
        codeGenerator: SecureOtpCodeGenerator(),
      );
      final catalog = ProductCatalogService(
        ProductCatalogRepository(connection),
        authorization,
      );
      server = await startApiServer(
        customerOtpService: otp,
        sessionService: sessions,
        employeeAuthenticationService: employeeAuth,
        adminAccountManagementService: adminApi,
        productCatalogRoutes: ProductCatalogRoutes(catalog),
        allowInsecureHttpForTests: true,
        port: 0,
        address: InternetAddress.loopbackIPv4,
      );
      client = HttpClient();
      final base = Uri(
        scheme: 'http',
        host: server.address.address,
        port: server.port,
      );
      final adminSession = await sessions.createEmployeeSession(
        accountId: admin.accountId,
      );
      final limitedSession = await sessions.createEmployeeSession(
        accountId: limited.single[0] as int,
      );
      if (adminSession == null || limitedSession == null) {
        fail('Unable to create T034 test sessions.');
      }

      final root = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/categories',
        adminSession.token,
        {'nameAr': 'أغذية', 'nameEn': 'Food'},
      );
      expect(root.statusCode, HttpStatus.created);
      final rootId = (root.body['category'] as Map)['categoryId'] as int;
      final subcategory = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/categories',
        adminSession.token,
        {
          'nameAr': 'معلبات',
          'nameEn': 'Canned food',
          'parentCategoryId': rootId,
        },
      );
      expect(subcategory.statusCode, HttpStatus.created);
      final subcategoryId =
          (subcategory.body['category'] as Map)['categoryId'] as int;
      final updatedCategory = await _send(
        client,
        base,
        'PUT',
        '/api/admin/catalog/categories/$subcategoryId',
        adminSession.token,
        {
          'nameAr': 'معلبات معدّلة',
          'nameEn': 'Updated canned food',
          'parentCategoryId': rootId,
        },
      );
      expect(updatedCategory.statusCode, HttpStatus.ok);
      expect(
        (updatedCategory.body['category'] as Map)['nameEn'],
        'Updated canned food',
      );
      final listedSubcategories = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/categories?parentCategoryId=$rootId',
        adminSession.token,
      );
      expect(listedSubcategories.statusCode, HttpStatus.ok);
      expect(listedSubcategories.body['categories'], hasLength(1));
      expect(
        ((listedSubcategories.body['categories'] as List).single
            as Map)['nameAr'],
        'معلبات معدّلة',
      );

      const productFields = <String, Object?>{
        'nameAr': 'عصير',
        'nameEn': 'Juice',
        'barcode': '001234500067',
        'internalCode': 'JUICE-500',
        'description': 'عصير تفاح',
        'categoryId': 1,
        'subcategoryId': 2,
        'weightValue': 0.5,
        'weightUnit': 'kg',
        'sizeValue': 500,
        'sizeUnit': 'ml',
      };
      final createFields = {
        ...productFields,
        'categoryId': rootId,
        'subcategoryId': subcategoryId,
      };
      final createdProduct = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/products',
        adminSession.token,
        createFields,
      );
      expect(createdProduct.statusCode, HttpStatus.created);
      final created = createdProduct.body['product'] as Map;
      final productId = created['productId'] as int;
      final persistedProduct = await catalog.getProduct(
        admin.accountId,
        productId,
      );
      expect(persistedProduct?.barcode, '001234500067');
      expect(created['barcode'], '001234500067');
      expect(created['nameAr'], 'عصير');
      expect(created['nameEn'], 'Juice');
      expect(created['categoryId'], rootId);
      expect(created['subcategoryId'], subcategoryId);
      expect(created['weightValue'], 0.5);
      expect(created['sizeUnit'], 'ml');

      final productRead = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/products/$productId',
        adminSession.token,
      );
      expect(
        productRead.statusCode,
        HttpStatus.ok,
        reason: '${productRead.body}',
      );
      expect((productRead.body['product'] as Map)['barcode'], '001234500067');
      final productList = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/products',
        adminSession.token,
      );
      expect(productList.statusCode, HttpStatus.ok);
      expect(productList.body['products'], hasLength(1));

      final categoryConflict = await _send(
        client,
        base,
        'DELETE',
        '/api/admin/catalog/categories/$subcategoryId',
        adminSession.token,
      );
      expect(categoryConflict.statusCode, HttpStatus.conflict);

      final invalid = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/products',
        adminSession.token,
        {...createFields, 'nameAr': ' '},
      );
      expect(invalid.statusCode, HttpStatus.badRequest);
      expect(invalid.body['error'], 'invalid_request');

      for (final request in [
        ('GET', '/api/admin/catalog/categories', null),
        (
          'POST',
          '/api/admin/catalog/categories',
          {'nameAr': 'رفض', 'nameEn': 'Denied'},
        ),
        (
          'PUT',
          '/api/admin/catalog/categories/$subcategoryId',
          {'nameAr': 'رفض', 'nameEn': 'Denied', 'parentCategoryId': rootId},
        ),
        ('DELETE', '/api/admin/catalog/categories/$subcategoryId', null),
        ('GET', '/api/admin/catalog/products', null),
        ('POST', '/api/admin/catalog/products', createFields),
        ('GET', '/api/admin/catalog/products/$productId', null),
        ('PUT', '/api/admin/catalog/products/$productId', createFields),
        ('DELETE', '/api/admin/catalog/products/$productId', null),
      ]) {
        final denied = await _send(
          client,
          base,
          request.$1,
          request.$2,
          limitedSession.token,
          request.$3,
        );
        expect(denied.statusCode, HttpStatus.forbidden, reason: request.$2);
        expect(denied.body['error'], 'forbidden');
      }

      final update = await _send(
        client,
        base,
        'PUT',
        '/api/admin/catalog/products/$productId',
        adminSession.token,
        {...createFields, 'nameEn': 'Apple juice'},
      );
      expect(update.statusCode, HttpStatus.ok);
      expect((update.body['product'] as Map)['nameEn'], 'Apple juice');
      final deleteProduct = await _send(
        client,
        base,
        'DELETE',
        '/api/admin/catalog/products/$productId',
        adminSession.token,
      );
      expect(deleteProduct.statusCode, HttpStatus.ok);
      final deleteSubcategory = await _send(
        client,
        base,
        'DELETE',
        '/api/admin/catalog/categories/$subcategoryId',
        adminSession.token,
      );
      expect(deleteSubcategory.statusCode, HttpStatus.ok);
      final deleteRoot = await _send(
        client,
        base,
        'DELETE',
        '/api/admin/catalog/categories/$rootId',
        adminSession.token,
      );
      expect(deleteRoot.statusCode, HttpStatus.ok);
    } finally {
      client?.close(force: true);
      await server?.close(force: true);
      try {
        if (schemaCreated)
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
      } finally {
        await closePostgresConnection(connection);
        if (sessionConnection != null) {
          await closePostgresConnection(sessionConnection);
        }
      }
    }
  });
}

Future<_Response> _send(
  HttpClient client,
  Uri base,
  String method,
  String path,
  String token, [
  Map<String, Object?>? body,
]) async {
  final request = await client.openUrl(method, base.resolve(path));
  request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final text = await response.transform(utf8.decoder).join();
  return _Response(
    response.statusCode,
    text.isEmpty
        ? <String, Object?>{}
        : jsonDecode(text) as Map<String, Object?>,
  );
}

_Settings _settings(Map<String, String> environment) => _Settings(
  environment['PGHOST']!,
  int.parse(environment['PGPORT'] ?? '5432'),
  environment['PGDATABASE']!,
  environment['PGUSER']!,
  environment['PGPASSWORD']!,
  environment['PGSSLMODE'] == 'disable' ? SslMode.disable : SslMode.require,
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
  const _Settings(
    this.host,
    this.port,
    this.database,
    this.username,
    this.password,
    this.sslMode,
  );
  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
  final SslMode sslMode;
}

final class _Response {
  const _Response(this.statusCode, this.body);
  final int statusCode;
  final Map<String, Object?> body;
}

final class _NoOtpDelivery implements OtpTransport {
  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {}
}
