import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/approvals/database_approval_policy.dart';
import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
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
import 'package:delivery_marketplace_api/customer_addresses/customer_address_repository.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address_service.dart';
import 'package:delivery_marketplace_api/customer_discovery/customer_nearby_stores_repository.dart';
import 'package:delivery_marketplace_api/customer_discovery/customer_nearby_stores_service.dart';
import 'package:delivery_marketplace_api/http/customer_discovery/customer_nearby_stores_routes.dart';
import 'package:delivery_marketplace_api/http/customer_addresses/customer_addresses_routes.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _customerStatus = 't051-address-customer-active';
const _staffStatus = 't051-address-staff-active';
const _otpKey = 'fixture-t051-address-otp-key-at-least-32-bytes';
const _staffRateKey = 'fixture-t051-address-rate-key-at-least-32-bytes';

void main() {
  test('customer addresses are private, owner-scoped, and validate locations over PostgreSQL HTTP', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't051_customer_addresses_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    HttpServer? server;
    HttpClient? client;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );

      final accounts = AccountRepository(connection);
      final firstCustomer = await accounts.createAccount(
        roleKey: 'customer',
        status: _customerStatus,
      );
      final secondCustomer = await accounts.createAccount(
        roleKey: 'customer',
        status: _customerStatus,
      );
      final employee = await accounts.createAccount(
        roleKey: 'admin',
        status: _staffStatus,
      );
      for (final entry in [
        (firstCustomer.accountId, '+15550105101'),
        (secondCustomer.accountId, '+15550105102'),
      ]) {
        await connection.execute(
          Sql.named(
            'UPDATE accounts SET phone_number=@phone WHERE account_id=@id',
          ),
          parameters: {'id': entry.$1, 'phone': entry.$2},
        );
      }

      final storeRows = await connection.execute(
        Sql.named('''
          INSERT INTO stores (name_ar, name_en, status, is_visible)
          VALUES ('متجر تجريبي', 'Fixture store', 'open', TRUE)
          RETURNING store_id
        '''),
      );
      final regionStoreId = storeRows.single[0] as int;
      for (final branch in [
        (
          zone: 't051-zone-active',
          visible: true,
          latitude: 33.89,
          longitude: 35.50,
        ),
        (
          zone: 't051-zone-active',
          visible: true,
          latitude: 33.9,
          longitude: 35.51,
        ),
        (
          zone: 't051-zone-east',
          visible: true,
          latitude: 34.0,
          longitude: 36.0,
        ),
        (
          zone: 't051-zone-east',
          visible: true,
          latitude: 33.8938,
          longitude: 35.5018,
        ),
        (
          zone: 't051-zone-active',
          visible: false,
          latitude: 33.89,
          longitude: 35.50,
        ),
      ]) {
        await connection.execute(
          Sql.named('''
            INSERT INTO store_branches
              (store_id, address, latitude, longitude, phone, opening_hours,
               delivery_zone, is_visible)
            VALUES (@storeId, 'Fixture address', @latitude, @longitude, '+15550105199',
                    '09:00-17:00', @deliveryZone, @visible)
          '''),
          parameters: {
            'storeId': regionStoreId,
            'deliveryZone': branch.zone,
            'visible': branch.visible,
            'latitude': branch.latitude,
            'longitude': branch.longitude,
          },
        );
      }
      final hiddenStoreRows = await connection.execute(
        Sql.named('''
          INSERT INTO stores (name_ar, name_en, status, is_visible)
          VALUES ('متجر مخفي تجريبي', 'Hidden fixture store', 'open', FALSE)
          RETURNING store_id
        '''),
      );
      await connection.execute(
        Sql.named('''
          INSERT INTO store_branches
            (store_id, address, latitude, longitude, phone, opening_hours,
             delivery_zone, is_visible)
          VALUES (@storeId, 'Hidden store branch', 33.89, 35.50, '+15550105198',
                  '09:00-17:00', 't051-zone-active', TRUE)
        '''),
        parameters: {'storeId': hiddenStoreRows.single[0] as int},
      );

      final auditEvents = AuditEventStore(connection);
      final customerPolicy = AccountEligibilityPolicy(
        eligibleStatusKeys: const {_customerStatus},
      );
      final employeePolicy = EmployeeAuthenticationPolicy(
        eligibleStatusKeys: const {_staffStatus},
        maxAttempts: 4,
        window: const Duration(minutes: 15),
        rateLimitKey: utf8.encode(_staffRateKey),
      );
      final sessions = SessionService(
        connection: connection,
        auditEvents: auditEvents,
        policy: const SessionPolicy(ttl: Duration(minutes: 10)),
        customerEligibilityPolicy: customerPolicy,
        employeeEligibilityPolicy: employeePolicy,
      );
      final firstSession = (await sessions.createSession(
        customer: VerifiedCustomerPhone(
          accountId: firstCustomer.accountId,
          phoneNumber: '+15550105101',
        ),
      ))!;
      final secondSession = (await sessions.createSession(
        customer: VerifiedCustomerPhone(
          accountId: secondCustomer.accountId,
          phoneNumber: '+15550105102',
        ),
      ))!;
      final employeeSession = (await sessions.createEmployeeSession(
        accountId: employee.accountId,
      ))!;

      final authorization = AuthorizationService(
        AuthorizationRepository(connection),
      );
      final approvals = SensitiveApprovalService(
        connection: connection,
        policy: DatabaseApprovalPolicy(
          connection: connection,
          eligibleStatusKeys: const {_staffStatus},
          accountScreenKey: 'fixture-unused.accounts',
          accountResourceKey: 'fixture-unused.account-resource',
        ),
        auditEvents: auditEvents,
      );
      final credentials = EmployeeCredentialsRepository(connection);
      final employeePolicyForAuth = employeePolicy;
      final adminAccounts = AdminAccountManagementService(
        connection: connection,
        auditEventStore: auditEvents,
        authorization: authorization,
        employeeCredentialsRepository: credentials,
        employeeAuthenticationPolicy: employeePolicyForAuth,
        passwordHasher: Argon2idPasswordHasher(),
        roleScreenKey: 'fixture-unused.roles',
        roleResourceKey: 'fixture-unused.role-resource',
        accountScreenKey: 'fixture-unused.accounts',
        accountResourceKey: 'fixture-unused.account-resource',
        sensitiveApprovalService: approvals,
      );
      final employeeAuthentication = EmployeeAuthenticationService(
        auditEvents: auditEvents,
        credentials: credentials,
        passwordHasher: Argon2idPasswordHasher(),
        policy: employeePolicy,
        sessions: sessions,
        clock: DateTime.now,
      );
      final otp = CustomerOtpService(
        auditEvents: auditEvents,
        challenges: CustomerOtpChallenges(
          connection: connection,
          auditEvents: auditEvents,
          hmacKey: utf8.encode(_otpKey),
          eligibilityPolicy: customerPolicy,
          now: DateTime.now,
        ),
        transport: _NoopOtpTransport(),
        policy: OtpPolicy.fromEnvironment(const {
          'OTP_VALIDITY_SECONDS': '120',
          'OTP_MAX_ATTEMPTS': '3',
          'OTP_CODE_LENGTH': '6',
          'OTP_RESEND_WINDOW_SECONDS': '600',
          'OTP_RESEND_MAX_REQUESTS': '5',
        }),
        codeGenerator: _FixedOtpCodeGenerator(),
      );
      server = await startApiServer(
        customerOtpService: otp,
        sessionService: sessions,
        employeeAuthenticationService: employeeAuthentication,
        adminAccountManagementService: adminAccounts,
        customerAddressesRoutes: CustomerAddressesRoutes(
          CustomerAddressService(CustomerAddressRepository(connection)),
        ),
        customerNearbyStoresRoutes: CustomerNearbyStoresRoutes(
          CustomerNearbyStoresService(
            CustomerNearbyStoresRepository(connection),
          ),
        ),
        allowInsecureHttpForTests: true,
        address: InternetAddress.loopbackIPv4,
        port: 0,
      );
      client = HttpClient();

      final unauthenticated = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/addresses',
      );
      final employeeRead = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/addresses',
        token: employeeSession.token,
      );
      expect(unauthenticated.statusCode, HttpStatus.unauthorized);
      expect(employeeRead.statusCode, HttpStatus.unauthorized);
      final unauthorizedRegions = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/addresses/regions',
        token: employeeSession.token,
      );
      expect(unauthorizedRegions.statusCode, HttpStatus.unauthorized);

      final regions = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/addresses/regions',
        token: firstSession.token,
      );
      expect(regions.statusCode, HttpStatus.ok);
      expect(regions.jsonBody['regions'], [
        't051-zone-active',
        't051-zone-east',
      ]);

      final manualCreate = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/addresses',
        token: firstSession.token,
        body: _manualBody,
      );
      final deviceCreate = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/addresses',
        token: firstSession.token,
        body: _deviceBody,
      );
      expect(manualCreate.statusCode, HttpStatus.created);
      expect(deviceCreate.statusCode, HttpStatus.created);
      final manualAddress = manualCreate.jsonBody['address'] as Map;
      final deviceAddress = deviceCreate.jsonBody['address'] as Map;
      final manualId = manualAddress['addressId'] as int;
      final deviceId = deviceAddress['addressId'] as int;
      expect(manualAddress['label'], 'home');
      expect(manualAddress['addressText'], 'Fixture street, Beirut');
      expect(manualAddress['latitude'], isNull);
      expect(manualAddress['longitude'], isNull);
      expect(manualAddress['locationSource'], 'manual');
      expect(deviceAddress['locationSource'], 'device');
      expect(deviceAddress['latitude'], 33.8938);
      expect(deviceAddress['longitude'], 35.5018);
      expect(deviceAddress['deliveryRegionKey'], 't051-zone-east');
      expect(manualAddress['deliveryRegionKey'], 't051-zone-active');
      expect(manualAddress, isNot(contains('customerAccountId')));

      final unauthenticatedNearby = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/stores/nearby?customerAddressId=$manualId',
      );
      final employeeNearby = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/stores/nearby?customerAddressId=$manualId',
        token: employeeSession.token,
      );
      final missingNearbyAddress = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/stores/nearby',
        token: firstSession.token,
      );
      final extraNearbyParameter = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/stores/nearby?customerAddressId=$manualId&region=spoofed',
        token: firstSession.token,
      );
      final foreignNearbyAddress = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/stores/nearby?customerAddressId=$manualId',
        token: secondSession.token,
      );
      final nonexistentNearbyAddress = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/stores/nearby?customerAddressId=999999',
        token: firstSession.token,
      );
      expect(unauthenticatedNearby.statusCode, HttpStatus.unauthorized);
      expect(employeeNearby.statusCode, HttpStatus.unauthorized);
      expect(missingNearbyAddress.statusCode, HttpStatus.badRequest);
      expect(extraNearbyParameter.statusCode, HttpStatus.badRequest);
      expect(foreignNearbyAddress.statusCode, HttpStatus.notFound);
      expect(nonexistentNearbyAddress.statusCode, HttpStatus.notFound);

      final manualNearby = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/stores/nearby?customerAddressId=$manualId',
        token: firstSession.token,
      );
      expect(manualNearby.statusCode, HttpStatus.ok);
      final manualStores = manualNearby.jsonBody['stores'] as List;
      expect(manualStores, hasLength(1));
      final manualStore = manualStores.single as Map<String, dynamic>;
      expect(manualStore['nameEn'], 'Fixture store');
      expect(manualStore['nameEn'], isNot('Hidden fixture store'));
      final manualBranches = manualStore['branches'] as List;
      expect(manualBranches, hasLength(2));
      expect(
        manualBranches.map((branch) => (branch as Map)['deliveryZone']),
        everyElement('t051-zone-active'),
      );
      expect(
        manualBranches.every(
          (branch) => !(branch as Map).containsKey('approximateDistanceMeters'),
        ),
        isTrue,
        reason:
            'manual address has no coordinates; no distance may be fabricated',
      );

      final coordinateNearby = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/stores/nearby?customerAddressId=$deviceId',
        token: firstSession.token,
      );
      expect(coordinateNearby.statusCode, HttpStatus.ok);
      final coordinateStores = coordinateNearby.jsonBody['stores'] as List;
      expect(coordinateStores, hasLength(1));
      final coordinateBranches =
          (coordinateStores.single as Map<String, dynamic>)['branches'] as List;
      expect(coordinateBranches, hasLength(2));
      final distances = [
        for (final branch in coordinateBranches)
          (branch as Map)['approximateDistanceMeters'] as int,
      ];
      expect(distances.first, 0);
      expect(distances, orderedEquals([...distances]..sort()));
      expect(
        coordinateNearby.jsonBody,
        isNot(contains('eta')),
        reason: 'the response has no ETA or travel-time claim',
      );

      final spoofedOwner = await _send(
        client,
        server.port,
        'POST',
        '/api/customer/addresses',
        token: firstSession.token,
        body: {..._manualBody, 'customerAccountId': secondCustomer.accountId},
      );
      expect(spoofedOwner.statusCode, HttpStatus.badRequest);

      for (final invalid in [
        {..._manualBody, 'addressText': '   '},
        {..._manualBody, 'latitude': 91, 'longitude': 30},
        {..._manualBody, 'latitude': 33.9},
        {..._manualBody, 'locationSource': 'device'},
        {..._manualBody, 'deliveryRegionKey': 't051-unknown-region'},
      ]) {
        final response = await _send(
          client,
          server.port,
          'POST',
          '/api/customer/addresses',
          token: firstSession.token,
          body: invalid,
        );
        expect(response.statusCode, HttpStatus.badRequest);
      }

      final firstList = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/addresses',
        token: firstSession.token,
      );
      final secondList = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/addresses',
        token: secondSession.token,
      );
      expect(firstList.statusCode, HttpStatus.ok);
      expect((firstList.jsonBody['addresses'] as List), hasLength(2));
      expect(secondList.statusCode, HttpStatus.ok);
      expect(secondList.jsonBody['addresses'], isEmpty);

      final updated = await _send(
        client,
        server.port,
        'PATCH',
        '/api/customer/addresses/$manualId',
        token: firstSession.token,
        body: {
          ..._manualBody,
          'label': 'work',
          'addressText': 'Fixture office',
        },
      );
      expect(updated.statusCode, HttpStatus.ok);
      expect((updated.jsonBody['address'] as Map)['label'], 'work');
      expect(
        (updated.jsonBody['address'] as Map)['addressText'],
        'Fixture office',
      );

      final foreignRead = await _send(
        client,
        server.port,
        'PATCH',
        '/api/customer/addresses/$manualId',
        token: secondSession.token,
        body: _manualBody,
      );
      final foreignDelete = await _send(
        client,
        server.port,
        'DELETE',
        '/api/customer/addresses/$manualId',
        token: secondSession.token,
      );
      final invalidStillOwned = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/addresses',
        token: firstSession.token,
      );
      expect(foreignRead.statusCode, HttpStatus.notFound);
      expect(foreignDelete.statusCode, HttpStatus.notFound);
      expect((invalidStillOwned.jsonBody['addresses'] as List), hasLength(2));

      final deleteOwned = await _send(
        client,
        server.port,
        'DELETE',
        '/api/customer/addresses/$deviceId',
        token: firstSession.token,
      );
      expect(deleteOwned.statusCode, HttpStatus.ok);
      expect(deleteOwned.jsonBody['deleted'], isTrue);
      final afterDelete = await _send(
        client,
        server.port,
        'GET',
        '/api/customer/addresses',
        token: firstSession.token,
      );
      expect((afterDelete.jsonBody['addresses'] as List), hasLength(1));
      expect(
        (afterDelete.jsonBody['addresses'] as List).single['addressId'],
        manualId,
      );
    } finally {
      client?.close(force: true);
      if (server != null) await server.close(force: true);
      if (schemaCreated)
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      await closePostgresConnection(connection);
    }
  });
}

const _manualBody = <String, Object?>{
  'label': 'home',
  'addressText': 'Fixture street, Beirut',
  'deliveryRegionKey': 't051-zone-active',
  'latitude': null,
  'longitude': null,
  'locationSource': 'manual',
};

const _deviceBody = <String, Object?>{
  'label': 'work',
  'addressText': 'Fixture office, Beirut',
  'deliveryRegionKey': 't051-zone-east',
  'latitude': 33.8938,
  'longitude': 35.5018,
  'locationSource': 'device',
};

Future<_HttpResult> _send(
  HttpClient client,
  int port,
  String method,
  String path, {
  String? token,
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(
    method,
    Uri.parse('http://127.0.0.1:$port$path'),
  );
  if (token != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final text = await utf8.decoder.bind(response).join();
  final decoded = text.isEmpty
      ? const <String, dynamic>{}
      : jsonDecode(text) as Map<String, dynamic>;
  return _HttpResult(response.statusCode, decoded);
}

final class _HttpResult {
  const _HttpResult(this.statusCode, this.jsonBody);
  final int statusCode;
  final Map<String, dynamic> jsonBody;
}

final class _NoopOtpTransport implements OtpTransport {
  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {}
}

final class _FixedOtpCodeGenerator implements OtpCodeGenerator {
  @override
  String generate({required int length}) => '1' * length;
}

Future<Connection> _connect(Map<String, String> environment) async {
  final requiredSettings = <String, String>{};
  for (final key in ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD']) {
    final value = environment[key]?.trim();
    if (value == null || value.isEmpty) {
      throw FormatException('Missing PostgreSQL setting $key.');
    }
    requiredSettings[key] = value;
  }
  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    'verify-full' => SslMode.verifyFull,
    _ => throw const FormatException('Unsupported PGSSLMODE.'),
  };
  return openPostgresConnection(
    host: requiredSettings['PGHOST']!,
    port: int.tryParse(environment['PGPORT'] ?? '5432') ?? 5432,
    database: requiredSettings['PGDATABASE']!,
    username: requiredSettings['PGUSER']!,
    password: requiredSettings['PGPASSWORD']!,
    sslMode: sslMode,
    sslRootCertFile: sslMode == SslMode.verifyFull
        ? environment['PGSSLROOTCERT_FILE']
        : null,
  );
}
