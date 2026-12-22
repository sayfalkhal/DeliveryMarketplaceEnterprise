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
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:delivery_marketplace_api/http/stores/branch_routes.dart';
import 'package:delivery_marketplace_api/stores/store_repository.dart';
import 'package:delivery_marketplace_api/stores/store_service.dart';
import 'package:delivery_marketplace_api/stores/branches/branch_repository.dart';
import 'package:delivery_marketplace_api/stores/branches/branch_service.dart';
import 'package:delivery_marketplace_api/http/stores/store_routes.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test('authorized store/category CRUD persists bilingual values and statuses; direct writes are denied', () async {
    final settings = _settings(Platform.environment);
    final connection = await _connect(settings);
    Connection? sessionConnection;
    HttpServer? server;
    HttpClient? client;
    final schema =
        't031_stores_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var created = false;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      created = true;
      await connection.execute('SET search_path TO "$schema"');
      sessionConnection = await _connect(settings);
      await sessionConnection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );

      final roles = await connection.execute(
        'SELECT role_id FROM roles WHERE role_key = \'admin\'',
      );
      final adminRoleId = roles.single[0] as int;
      final limitedRole = await connection.execute(
        Sql.named('''
        INSERT INTO roles (role_key, display_name, is_system_role, is_staff_role)
        VALUES (@key, 'T031 limited', FALSE, TRUE) RETURNING role_id
      '''),
        parameters: {'key': 't031.limited.$pid'},
      );
      final limitedRoleId = limitedRole.single[0] as int;
      final admin = await AccountRepository(connection)
          .createAccount(roleKey: 'admin', status: 'test-staff-active');
      final limited = await connection.execute(
        Sql.named('''
        INSERT INTO accounts (role_id, status) VALUES (@roleId, 'test-staff-active')
        RETURNING account_id
      '''),
        parameters: {'roleId': limitedRoleId},
      );
      final limitedAccountId = limited.single[0] as int;
      final actionIds = <String, int>{};
      const storeActions = ['view', 'add', 'edit', 'delete'];
      for (final screen in ['admin.stores', 'admin.store_categories']) {
        for (final action in storeActions) {
          final row = await connection.execute(
            Sql.named('''
            SELECT permission_id FROM permissions WHERE screen_key=@screen AND action_key=@action
          '''),
            parameters: {'screen': screen, 'action': action},
          );
          actionIds['$screen/$action'] = row.single[0] as int;
        }
      }
      for (final screen in ['admin.stores', 'admin.store_categories']) {
        for (final action in storeActions) {
          await connection.execute(
            Sql.named('''
            INSERT INTO role_permission_grants (role_id, permission_id)
            VALUES (@roleId, @permissionId)
            ON CONFLICT DO NOTHING
          '''),
            parameters: {
              'roleId': adminRoleId,
              'permissionId': actionIds['$screen/$action'],
            },
          );
        }
      }

      final audit = AuditEventStore(connection);
      final staffPolicy = EmployeeAuthenticationPolicy.fromEnvironment(const {
        'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 'test-staff-active',
        'STAFF_LOGIN_MAX_ATTEMPTS': '5',
        'STAFF_LOGIN_WINDOW_SECONDS': '900',
        'STAFF_LOGIN_RATE_LIMIT_KEY': 'test-only-t031-rate-key-0123456789',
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
      final hasher = Argon2idPasswordHasher();
      final employeeAuth = EmployeeAuthenticationService(
        auditEvents: audit,
        credentials: credentials,
        passwordHasher: hasher,
        policy: staffPolicy,
        sessions: sessions,
        clock: DateTime.now,
      );
      final adminApi = AdminAccountManagementService(
        connection: connection,
        auditEventStore: audit,
        authorization: AuthorizationService(
          AuthorizationRepository(connection),
        ),
        employeeCredentialsRepository: credentials,
        employeeAuthenticationPolicy: staffPolicy,
        passwordHasher: hasher,
        roleScreenKey: 't031.roles',
        roleResourceKey: 't031.role-record',
        accountScreenKey: 't031.accounts',
        accountResourceKey: 't031.account-record',
      );
      final otp = CustomerOtpService(
        auditEvents: audit,
        challenges: CustomerOtpChallenges(
          connection: connection,
          auditEvents: audit,
          hmacKey: utf8.encode(
            'test-only-t031-otp-hmac-key-long-enough-012345',
          ),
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
      final storeService = StoreService(
        repository: StoreRepository(connection),
        authorization: AuthorizationService(
          AuthorizationRepository(connection),
        ),
      );
      final branchService = BranchService(
        repository: PostgresBranchRepository(connection),
        authorization: AuthorizationService(
          AuthorizationRepository(connection),
        ),
      );
      server = await startApiServer(
        customerOtpService: otp,
        sessionService: sessions,
        employeeAuthenticationService: employeeAuth,
        adminAccountManagementService: adminApi,
        storeRoutes: StoreRoutes(storeService),
        branchRoutes: BranchRoutes(branchService),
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
        accountId: limitedAccountId,
      );
      if (adminSession == null || limitedSession == null)
        fail('Could not create fixture sessions.');

      final category = await _send(
        client,
        base,
        'POST',
        '/api/admin/store-categories',
        adminSession.token,
        {'nameAr': 'مخبوزات', 'nameEn': 'Bakery'},
      );
      expect(category.statusCode, HttpStatus.created);
      final categoryId =
          (category.body['category'] as Map)['categoryId'] as int;
      final deniedCategory = await _send(
        client,
        base,
        'POST',
        '/api/admin/store-categories',
        limitedSession.token,
        {'nameAr': 'رفض', 'nameEn': 'Denied'},
      );
      expect(deniedCategory.statusCode, HttpStatus.forbidden);
      final storeIds = <int>[];
      for (final status in ['open', 'closed', 'suspended']) {
        final createdStore = await _send(
          client,
          base,
          'POST',
          '/api/admin/stores',
          adminSession.token,
          {
            'nameAr': 'متجر $status',
            'nameEn': 'Store $status',
            'categoryIds': [categoryId],
            'status': status,
            'isVisible': true,
          },
        );
        expect(createdStore.statusCode, HttpStatus.created);
        final store = createdStore.body['store'] as Map;
        storeIds.add(store['storeId'] as int);
        expect(store['nameAr'], 'متجر $status');
        expect(store['nameEn'], 'Store $status');
        expect(store['status'], status);
        expect(store['categories'], hasLength(1));
        expect((store['categories'] as List).single['nameAr'], 'مخبوزات');
        expect((store['categories'] as List).single['nameEn'], 'Bakery');
      }

      final forbidden = await _send(
        client,
        base,
        'PUT',
        '/api/admin/stores/${storeIds.first}',
        limitedSession.token,
        {
          'nameAr': 'تعديل غير مخول',
          'nameEn': 'Unauthorized edit',
          'categoryIds': [categoryId],
          'status': 'closed',
          'isVisible': false,
        },
      );
      expect(forbidden.statusCode, HttpStatus.forbidden);
      final stillStored = await _send(
        client,
        base,
        'GET',
        '/api/admin/stores',
        adminSession.token,
      );
      expect(stillStored.statusCode, HttpStatus.ok);
      final records = stillStored.body['stores'] as List;
      final unchanged = records.singleWhere(
        (row) => (row as Map)['storeId'] == storeIds.first,
      ) as Map;
      expect(unchanged['nameAr'], 'متجر open');
      expect(unchanged['status'], 'open');
      expect(unchanged['isVisible'], isTrue);

      final updated = await _send(
        client,
        base,
        'PUT',
        '/api/admin/stores/${storeIds.first}',
        adminSession.token,
        {
          'nameAr': 'اسم محدث',
          'nameEn': 'Updated name',
          'categoryIds': [categoryId],
          'status': 'closed',
          'isVisible': false,
        },
      );
      expect(updated.statusCode, HttpStatus.ok);
      final updatedStore = updated.body['store'] as Map;
      expect(updatedStore['nameAr'], 'اسم محدث');
      expect(updatedStore['nameEn'], 'Updated name');
      expect(updatedStore['status'], 'closed');
      expect(updatedStore['isVisible'], isFalse);

      // Restore the parent store visibility before checking branch-level
      // filtering; branch visibility must remain independent.
      final parentVisible = await _send(
        client,
        base,
        'PUT',
        '/api/admin/stores/${storeIds.first}',
        adminSession.token,
        {
          'nameAr': 'اسم محدث',
          'nameEn': 'Updated name',
          'categoryIds': [categoryId],
          'status': 'closed',
          'isVisible': true,
        },
      );
      expect(parentVisible.statusCode, HttpStatus.ok);

      final branchInput = <String, Object?>{
        'address': 'Fixture address',
        'latitude': 33.8938,
        'longitude': 35.5018,
        'phone': '+96100000000',
        'openingHours': '09:00-17:00',
        'deliveryZone': 'Central zone',
        'isVisible': true,
      };
      final firstBranchResponse = await _send(
        client,
        base,
        'POST',
        '/api/admin/stores/${storeIds.first}/branches',
        adminSession.token,
        branchInput,
      );
      expect(firstBranchResponse.statusCode, HttpStatus.created);
      final firstBranch = firstBranchResponse.body['branch'] as Map;
      final firstBranchId = firstBranch['branchId'] as int;
      expect(firstBranch['storeId'], storeIds.first);
      expect(firstBranch['address'], 'Fixture address');
      expect(firstBranch['latitude'], 33.8938);
      expect(firstBranch['longitude'], 35.5018);
      expect(firstBranch['phone'], '+96100000000');
      expect(firstBranch['openingHours'], '09:00-17:00');
      expect(firstBranch['deliveryZone'], 'Central zone');
      expect(firstBranch['isVisible'], isTrue);

      final secondBranchResponse = await _send(
        client,
        base,
        'POST',
        '/api/admin/stores/${storeIds.first}/branches',
        adminSession.token,
        {
          ...branchInput,
          'address': 'Second address',
          'latitude': 34.4367,
          'longitude': 35.8497,
          'phone': '+96111111111',
          'openingHours': '10:00-18:00',
          'deliveryZone': 'North zone',
          'isVisible': false,
        },
      );
      expect(secondBranchResponse.statusCode, HttpStatus.created);
      final secondBranch = secondBranchResponse.body['branch'] as Map;
      final secondBranchId = secondBranch['branchId'] as int;
      expect(secondBranchId, isNot(firstBranchId));
      expect(secondBranch['storeId'], storeIds.first);

      final adminBranches = await _send(
        client,
        base,
        'GET',
        '/api/admin/stores/${storeIds.first}/branches',
        adminSession.token,
      );
      expect(adminBranches.statusCode, HttpStatus.ok);
      expect(adminBranches.body['branches'], hasLength(2));
      final publicBranches = await _send(
        client,
        base,
        'GET',
        '/api/stores/${storeIds.first}/branches',
        '',
      );
      expect(publicBranches.statusCode, HttpStatus.ok);
      expect(publicBranches.body['branches'], hasLength(1));
      expect(
        (publicBranches.body['branches'] as List).single['branchId'],
        firstBranchId,
      );

      final unauthorizedBranchEdit = await _send(
        client,
        base,
        'PUT',
        '/api/admin/branches/$firstBranchId',
        limitedSession.token,
        {...branchInput, 'address': 'Unauthorized branch address'},
      );
      expect(unauthorizedBranchEdit.statusCode, HttpStatus.forbidden);
      final unchangedBranches = await _send(
        client,
        base,
        'GET',
        '/api/admin/stores/${storeIds.first}/branches',
        adminSession.token,
      );
      expect(
        ((unchangedBranches.body['branches'] as List).first as Map)['address'],
        'Fixture address',
      );

      final hideFirstBranch = await _send(
        client,
        base,
        'PUT',
        '/api/admin/branches/$firstBranchId',
        adminSession.token,
        {...branchInput, 'isVisible': false},
      );
      expect(hideFirstBranch.statusCode, HttpStatus.ok);
      final showSecondBranch = await _send(
        client,
        base,
        'PUT',
        '/api/admin/branches/$secondBranchId',
        adminSession.token,
        {
          ...branchInput,
          'address': 'Second address',
          'latitude': 34.4367,
          'longitude': 35.8497,
          'phone': '+96111111111',
          'openingHours': '10:00-18:00',
          'deliveryZone': 'North zone',
          'isVisible': true,
        },
      );
      expect(showSecondBranch.statusCode, HttpStatus.ok);
      final secondOnlyPublic = await _send(
        client,
        base,
        'GET',
        '/api/stores/${storeIds.first}/branches',
        '',
      );
      expect(secondOnlyPublic.body['branches'], hasLength(1));
      expect(
        ((secondOnlyPublic.body['branches'] as List).single as Map)['branchId'],
        secondBranchId,
      );

      final hiddenParent = await _send(
        client,
        base,
        'PUT',
        '/api/admin/stores/${storeIds.first}',
        adminSession.token,
        {
          'nameAr': 'اسم محدث',
          'nameEn': 'Updated name',
          'categoryIds': [categoryId],
          'status': 'closed',
          'isVisible': false,
        },
      );
      expect(hiddenParent.statusCode, HttpStatus.ok);
      final noPublicBranches = await _send(
        client,
        base,
        'GET',
        '/api/stores/${storeIds.first}/branches',
        '',
      );
      expect(noPublicBranches.body['branches'], isEmpty);

      final deletedSecondBranch = await _send(
        client,
        base,
        'DELETE',
        '/api/admin/branches/$secondBranchId',
        adminSession.token,
      );
      expect(deletedSecondBranch.statusCode, HttpStatus.ok);
      final afterDelete = await _send(
        client,
        base,
        'GET',
        '/api/admin/stores/${storeIds.first}/branches',
        adminSession.token,
      );
      expect(afterDelete.body['branches'], hasLength(1));
      expect(
        ((afterDelete.body['branches'] as List).single as Map)['branchId'],
        firstBranchId,
      );

      final invalidCoordinates = await _send(
        client,
        base,
        'POST',
        '/api/admin/stores/${storeIds.first}/branches',
        adminSession.token,
        {...branchInput, 'latitude': 91},
      );
      expect(invalidCoordinates.statusCode, HttpStatus.badRequest);
      final updatedCategory = await _send(
        client,
        base,
        'PUT',
        '/api/admin/store-categories/$categoryId',
        adminSession.token,
        {'nameAr': 'مخبوزات محدثة', 'nameEn': 'Updated bakery'},
      );
      expect(updatedCategory.statusCode, HttpStatus.ok);
      expect(
        (updatedCategory.body['category'] as Map)['nameEn'],
        'Updated bakery',
      );
      final blockedCategoryDelete = await _send(
        client,
        base,
        'DELETE',
        '/api/admin/store-categories/$categoryId',
        adminSession.token,
      );
      expect(blockedCategoryDelete.statusCode, HttpStatus.conflict);
      final categoriesAfterConflict = await _send(
        client,
        base,
        'GET',
        '/api/admin/store-categories',
        adminSession.token,
      );
      expect(categoriesAfterConflict.statusCode, HttpStatus.ok);
      expect(categoriesAfterConflict.body['categories'], hasLength(1));
      for (final storeId in storeIds) {
        final deletedStore = await _send(
          client,
          base,
          'DELETE',
          '/api/admin/stores/$storeId',
          adminSession.token,
        );
        expect(deletedStore.statusCode, HttpStatus.ok);
      }
      final deletedCategory = await _send(
        client,
        base,
        'DELETE',
        '/api/admin/store-categories/$categoryId',
        adminSession.token,
      );
      expect(deletedCategory.statusCode, HttpStatus.ok);
    } finally {
      client?.close(force: true);
      await server?.close(force: true);
      try {
        if (created) await connection.execute('DROP SCHEMA "$schema" CASCADE');
      } finally {
        await closePostgresConnection(connection);
        if (sessionConnection != null)
          await closePostgresConnection(sessionConnection);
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

_Settings _settings(Map<String, String> environment) {
  final sslMode = environment['PGSSLMODE'] == 'disable'
      ? SslMode.disable
      : SslMode.require;
  return _Settings(
    environment['PGHOST']!,
    int.parse(environment['PGPORT'] ?? '5432'),
    environment['PGDATABASE']!,
    environment['PGUSER']!,
    environment['PGPASSWORD']!,
    sslMode,
  );
}

Future<Connection> _connect(_Settings settings) => openPostgresConnection(
  host: settings.host,
  port: settings.port,
  database: settings.database,
  username: settings.user,
  password: settings.password,
  sslMode: settings.sslMode,
);

final class _Settings {
  const _Settings(
    this.host,
    this.port,
    this.database,
    this.user,
    this.password,
    this.sslMode,
  );
  final String host;
  final int port;
  final String database;
  final String user;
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
