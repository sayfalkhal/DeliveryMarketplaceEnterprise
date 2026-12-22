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
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/catalog/variants/product_variant_repository.dart';
import 'package:delivery_marketplace_api/catalog/variants/product_variant_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/catalog/variant_routes.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test('PostgreSQL and HTTP variants cover CRUD, types, parent scope, validation, and permissions', () async {
    final settings = _settings(Platform.environment);
    final connection = await _connect(settings);
    Connection? sessionConnection;
    HttpServer? server;
    HttpClient? client;
    final schema =
        't035_variants_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
        VALUES (@key, 'T035 limited', FALSE, TRUE) RETURNING role_id
      '''),
        parameters: {'key': 't035.limited.$pid'},
      );
      final admin = await AccountRepository(connection)
          .createAccount(roleKey: 'admin', status: 'test-staff-active');
      final limitedAccount = await connection.execute(
        Sql.named('''
        INSERT INTO accounts (role_id, status) VALUES (@roleId, 'test-staff-active')
        RETURNING account_id
      '''),
        parameters: {'roleId': limitedRole.single[0]},
      );
      const actions = {'view', 'add', 'edit', 'delete'};
      for (final action in actions) {
        final permission = await connection.execute(
          Sql.named('''
          SELECT permission_id FROM permissions
          WHERE screen_key='admin.catalog.products' AND action_key=@action
        '''),
          parameters: {'action': action},
        );
        await connection.execute(
          Sql.named('''
          INSERT INTO role_permission_grants (role_id, permission_id)
          VALUES (@roleId, @permissionId) ON CONFLICT DO NOTHING
        '''),
          parameters: {
            'roleId': adminRole.single[0],
            'permissionId': permission.single[0],
          },
        );
      }

      final category = await connection.execute(
        "INSERT INTO catalog_categories (name_ar, name_en) VALUES ('عام', 'General') RETURNING category_id",
      );
      final categoryId = category.single[0] as int;
      Future<int> addProduct(String suffix) async {
        final rows = await connection.execute(
          Sql.named('''
          INSERT INTO catalog_products
            (name_ar, name_en, barcode, internal_code, category_id)
          VALUES (@nameAr, @nameEn, @barcode, @internalCode, @categoryId)
          RETURNING product_id
        '''),
          parameters: {
            'nameAr': 'منتج $suffix',
            'nameEn': 'Product $suffix',
            'barcode': '0000000000$suffix',
            'internalCode': 'T035-$suffix',
            'categoryId': categoryId,
          },
        );
        return rows.single[0] as int;
      }

      final productA = await addProduct('1');
      final productB = await addProduct('2');
      final audit = AuditEventStore(connection);
      final staffPolicy = EmployeeAuthenticationPolicy.fromEnvironment(const {
        'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 'test-staff-active',
        'STAFF_LOGIN_MAX_ATTEMPTS': '5',
        'STAFF_LOGIN_WINDOW_SECONDS': '900',
        'STAFF_LOGIN_RATE_LIMIT_KEY': 'test-only-t035-rate-key-0123456789',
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
        roleScreenKey: 't035.roles',
        roleResourceKey: 't035.role-record',
        accountScreenKey: 't035.accounts',
        accountResourceKey: 't035.account-record',
      );
      final otp = CustomerOtpService(
        auditEvents: audit,
        challenges: CustomerOtpChallenges(
          connection: connection,
          auditEvents: audit,
          hmacKey: utf8.encode('test-only-t035-otp-hmac-key-long-enough-1234'),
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
      final variants = ProductVariantService(
        ProductVariantRepository(connection),
        authorization,
      );
      server = await startApiServer(
        customerOtpService: otp,
        sessionService: sessions,
        employeeAuthenticationService: employeeAuth,
        adminAccountManagementService: adminApi,
        productVariantRoutes: ProductVariantRoutes(variants),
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
        accountId: limitedAccount.single[0] as int,
      );
      if (adminSession == null || limitedSession == null) {
        fail('Unable to create T035 test sessions.');
      }

      final variantsByKind = <String, int>{};
      for (final variant in [
        ('size', 'كبير', 'Large'),
        ('color', 'أزرق', 'Blue'),
        ('flavor', 'تفاح', 'Apple'),
      ]) {
        final response = await _send(
          client,
          base,
          'POST',
          '/api/admin/catalog/products/$productA/variants',
          adminSession.token,
          {
            'variantType': variant.$1,
            'nameAr': variant.$2,
            'nameEn': variant.$3,
          },
        );
        expect(response.statusCode, HttpStatus.created);
        final record = response.body['variant'] as Map;
        expect(record['productId'], productA);
        expect(record['variantType'], variant.$1);
        expect(record['nameAr'], variant.$2);
        expect(record['nameEn'], variant.$3);
        variantsByKind[variant.$1] = record['variantId'] as int;
      }
      final listed = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/products/$productA/variants',
        adminSession.token,
      );
      expect(listed.statusCode, HttpStatus.ok);
      expect(listed.body['variants'], hasLength(3));
      final listRows = listed.body['variants'] as List;
      expect(
        listRows.every((item) => (item as Map)['productId'] == productA),
        isTrue,
      );

      final updated = await _send(
        client,
        base,
        'PUT',
        '/api/admin/catalog/products/$productA/variants/${variantsByKind['size']}',
        adminSession.token,
        {'variantType': 'size', 'nameAr': 'صغير', 'nameEn': 'Small'},
      );
      expect(updated.statusCode, HttpStatus.ok);
      expect((updated.body['variant'] as Map)['nameEn'], 'Small');

      final invalidKind = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/products/$productA/variants',
        adminSession.token,
        {'variantType': 'material', 'nameAr': 'قطن', 'nameEn': 'Cotton'},
      );
      expect(invalidKind.statusCode, HttpStatus.badRequest);
      final blankName = await _send(
        client,
        base,
        'POST',
        '/api/admin/catalog/products/$productA/variants',
        adminSession.token,
        {'variantType': 'size', 'nameAr': ' ', 'nameEn': 'Small'},
      );
      expect(blankName.statusCode, HttpStatus.badRequest);

      final wrongParentUpdate = await _send(
        client,
        base,
        'PUT',
        '/api/admin/catalog/products/$productB/variants/${variantsByKind['size']}',
        adminSession.token,
        {'variantType': 'size', 'nameAr': 'صغير', 'nameEn': 'Small'},
      );
      expect(wrongParentUpdate.statusCode, HttpStatus.notFound);
      final wrongParentDelete = await _send(
        client,
        base,
        'DELETE',
        '/api/admin/catalog/products/$productB/variants/${variantsByKind['size']}',
        adminSession.token,
      );
      expect(wrongParentDelete.statusCode, HttpStatus.notFound);
      final productBVariants = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/products/$productB/variants',
        adminSession.token,
      );
      expect(productBVariants.statusCode, HttpStatus.ok);
      expect(productBVariants.body['variants'], isEmpty);
      final productAVariants = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/products/$productA/variants',
        adminSession.token,
      );
      expect(productAVariants.body['variants'], hasLength(3));
      final missingProduct = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/products/999999/variants',
        adminSession.token,
      );
      expect(missingProduct.statusCode, HttpStatus.notFound);

      for (final request in [
        ('GET', '/api/admin/catalog/products/$productA/variants', null),
        (
          'POST',
          '/api/admin/catalog/products/$productA/variants',
          {'variantType': 'size', 'nameAr': 'متوسط', 'nameEn': 'Medium'},
        ),
        (
          'PUT',
          '/api/admin/catalog/products/$productA/variants/${variantsByKind['size']}',
          {'variantType': 'size', 'nameAr': 'متوسط', 'nameEn': 'Medium'},
        ),
        (
          'DELETE',
          '/api/admin/catalog/products/$productA/variants/${variantsByKind['size']}',
          null,
        ),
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

      final deleted = await _send(
        client,
        base,
        'DELETE',
        '/api/admin/catalog/products/$productA/variants/${variantsByKind['size']}',
        adminSession.token,
      );
      expect(deleted.statusCode, HttpStatus.ok);
      expect(deleted.body['deleted'], isTrue);
      final finalList = await _send(
        client,
        base,
        'GET',
        '/api/admin/catalog/products/$productA/variants',
        adminSession.token,
      );
      expect(finalList.body['variants'], hasLength(2));
    } finally {
      client?.close(force: true);
      await server?.close(force: true);
      try {
        if (schemaCreated) {
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        }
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
