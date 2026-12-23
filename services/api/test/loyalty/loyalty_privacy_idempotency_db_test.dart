import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/loyalty/loyalty_routes.dart';
import 'package:delivery_marketplace_api/loyalty/loyalty_repository.dart';
import 'package:delivery_marketplace_api/loyalty/loyalty_service.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _staffStatus = 't047-test-staff-active';
const _customerStatus = 't047-test-customer-active';

void main() {
  test(
    'loyalty privacy, approval grant, idempotency, and balance concurrency',
    () async {
      final connection = await _connect(Platform.environment);
      final schema =
          't047_loyalty_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      var schemaCreated = false;
      HttpServer? server;
      HttpClient? client;
      Connection? competingConnection;
      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');
        await applyMigrations(
          connection: connection,
          migrationsDirectory: Directory('lib/database/migrations'),
        );

        final accounts = AccountRepository(connection);
        final admin = await accounts.createAccount(
          roleKey: 'admin',
          status: _staffStatus,
        );
        final viewer = await accounts.createAccount(
          roleKey: 'supervisor',
          status: _staffStatus,
        );
        final unprivileged = await accounts.createAccount(
          roleKey: 'delivery',
          status: _staffStatus,
        );
        final customerA = await accounts.createAccount(
          roleKey: 'customer',
          status: _customerStatus,
        );
        final customerB = await accounts.createAccount(
          roleKey: 'customer',
          status: _customerStatus,
        );
        await _grant(connection, admin.accountId, 'view');
        await _grant(connection, admin.accountId, 'add');
        await _grant(connection, admin.accountId, 'edit');
        await _grant(connection, admin.accountId, 'approve');
        await _grant(connection, viewer.accountId, 'view');

        final audit = AuditEventStore(connection);
        final authorization = AuthorizationService(
          AuthorizationRepository(connection),
        );
        final repository = LoyaltyRepository(connection);
        final service = LoyaltyService(
          repository: repository,
          authorization: authorization,
          auditEvents: audit,
        );
        const configuration = <String, Object?>{
          'fixturePolicyVersion': 't047-synthetic-v1',
          'fixtureEnabledRules': ['trusted-event-only'],
        };
        final program = await service.createProgram(
          admin.accountId,
          const LoyaltyProgramTerms(configuration: configuration),
        );
        expect(program.enabled, isFalse);
        expect(program.configuration, configuration);
        expect(program.createdByAccountId, admin.accountId);
        await _expectDatabaseReject(
          connection.execute(
            Sql.named('''
              UPDATE loyalty_program_versions
              SET configuration='{"tampered":true}'::jsonb
              WHERE program_version_id=@programId
            '''),
            parameters: {'programId': program.programVersionId},
          ),
        );
        await _expectDatabaseReject(
          connection.execute(
            Sql.named('''
              UPDATE loyalty_program_versions SET version_number=@nextNumber
              WHERE program_version_id=@programId
            '''),
            parameters: {
              'programId': program.programVersionId,
              'nextNumber': program.versionNumber + 1000,
            },
          ),
        );
        await _expectDatabaseReject(
          connection.execute(
            Sql.named('''
              UPDATE loyalty_program_versions SET created_by_account_id=@actor
              WHERE program_version_id=@programId
            '''),
            parameters: {
              'programId': program.programVersionId,
              'actor': viewer.accountId,
            },
          ),
        );
        await _expectDatabaseReject(
          connection.execute(
            Sql.named('''
              UPDATE loyalty_program_versions SET created_at=created_at + interval '1 second'
              WHERE program_version_id=@programId
            '''),
            parameters: {'programId': program.programVersionId},
          ),
        );
        await _expectDatabaseReject(
          connection.execute(
            Sql.named('''
              DELETE FROM loyalty_program_versions
              WHERE program_version_id=@programId
            '''),
            parameters: {'programId': program.programVersionId},
          ),
        );
        await _expectDatabaseReject(
          connection.execute('TRUNCATE loyalty_program_versions'),
        );
        expect(
          (await service.listPrograms(viewer.accountId)).any(
            (version) => version.programVersionId == program.programVersionId,
          ),
          isTrue,
        );
        await expectLater(
          service.listPrograms(unprivileged.accountId),
          throwsA(isA<LoyaltyAuthorizationException>()),
        );
        await expectLater(
          service.createProgram(
            unprivileged.accountId,
            const LoyaltyProgramTerms(configuration: configuration),
          ),
          throwsA(isA<LoyaltyAuthorizationException>()),
        );
        await expectLater(
          service.setEnabled(viewer.accountId, program.programVersionId, true),
          throwsA(isA<LoyaltyAuthorizationException>()),
        );
        expect(
          (await service.getProgram(
            admin.accountId,
            program.programVersionId,
          )).enabled,
          isFalse,
        );
        expect(
          await _auditCount(
            connection,
            operationKey: 'admin.loyalty.programs.setEnabled',
          ),
          0,
        );
        final at = DateTime.utc(2026, 12, 23, 12);
        await expectLater(
          service.applyTrustedEvent(
            customerAccountId: customerA.accountId,
            programVersionId: program.programVersionId,
            sourceKey: 'trusted.order.completed',
            sourceReference: 'fixture-before-enable',
            kind: LoyaltyEventKind.earn,
            pointsDelta: BigInt.from(100),
            occurredAtUtc: at,
          ),
          throwsA(isA<LoyaltyProgramInactiveException>()),
        );
        expect(
          (await service.getOwnBalance(customerA.accountId)).points,
          BigInt.zero,
        );

        final enabled = await service.setEnabled(
          admin.accountId,
          program.programVersionId,
          true,
        );
        expect(enabled.enabled, isTrue);
        expect(
          await _auditCount(
            connection,
            operationKey: 'admin.loyalty.programs.setEnabled',
            resultKey: 'approved',
            actorAccountId: admin.accountId,
          ),
          1,
        );
        // A no-op enable must not produce another approval audit event.
        await service.setEnabled(
          admin.accountId,
          program.programVersionId,
          true,
        );
        expect(
          await _auditCount(
            connection,
            operationKey: 'admin.loyalty.programs.setEnabled',
          ),
          1,
        );

        final earned = await service.applyTrustedEvent(
          customerAccountId: customerA.accountId,
          programVersionId: program.programVersionId,
          sourceKey: 'trusted.order.completed',
          sourceReference: 'fixture-order-001',
          kind: LoyaltyEventKind.earn,
          pointsDelta: BigInt.from(100),
          occurredAtUtc: at,
        );
        expect(earned.pointsDelta, BigInt.from(100));
        expect(earned.balanceAfter, BigInt.from(100));
        await _expectDatabaseReject(
          connection.execute(
            Sql.named('''
              UPDATE loyalty_ledger_entries SET balance_after=balance_after + 1
              WHERE loyalty_entry_id=@entryId
            '''),
            parameters: {'entryId': earned.loyaltyEntryId},
          ),
        );
        await _expectDatabaseReject(
          connection.execute(
            Sql.named('''
              DELETE FROM loyalty_ledger_entries
              WHERE loyalty_entry_id=@entryId
            '''),
            parameters: {'entryId': earned.loyaltyEntryId},
          ),
        );
        await _expectDatabaseReject(
          connection.execute('TRUNCATE loyalty_ledger_entries'),
        );
        final exactReplay = await service.applyTrustedEvent(
          customerAccountId: customerA.accountId,
          programVersionId: program.programVersionId,
          sourceKey: 'trusted.order.completed',
          sourceReference: 'fixture-order-001',
          kind: LoyaltyEventKind.earn,
          pointsDelta: BigInt.from(100),
          occurredAtUtc: at,
        );
        expect(exactReplay.loyaltyEntryId, earned.loyaltyEntryId);
        await expectLater(
          service.applyTrustedEvent(
            customerAccountId: customerA.accountId,
            programVersionId: program.programVersionId,
            sourceKey: 'trusted.order.completed',
            sourceReference: 'fixture-order-001',
            kind: LoyaltyEventKind.earn,
            pointsDelta: BigInt.from(101),
            occurredAtUtc: at,
          ),
          throwsA(isA<LoyaltyEventConflictException>()),
        );
        await expectLater(
          service.applyTrustedEvent(
            customerAccountId: customerA.accountId,
            programVersionId: program.programVersionId,
            sourceKey: 'trusted.order.completed',
            sourceReference: 'fixture-order-001',
            kind: LoyaltyEventKind.earn,
            pointsDelta: BigInt.from(100),
            occurredAtUtc: at.add(const Duration(seconds: 1)),
          ),
          throwsA(isA<LoyaltyEventConflictException>()),
        );
        await expectLater(
          service.applyTrustedEvent(
            customerAccountId: customerA.accountId,
            programVersionId: program.programVersionId,
            sourceKey: 'trusted.order.completed',
            sourceReference: 'fixture-order-002',
            kind: LoyaltyEventKind.redeem,
            pointsDelta: BigInt.from(-101),
            occurredAtUtc: at,
          ),
          throwsA(isA<LoyaltyInsufficientBalanceException>()),
        );
        expect(
          (await service.getOwnBalance(customerA.accountId)).points,
          BigInt.from(100),
        );

        await expectLater(
          service.applyTrustedEvent(
            customerAccountId: admin.accountId,
            programVersionId: program.programVersionId,
            sourceKey: 'trusted.order.completed',
            sourceReference: 'fixture-non-customer',
            kind: LoyaltyEventKind.earn,
            pointsDelta: BigInt.one,
            occurredAtUtc: at,
          ),
          throwsA(isA<LoyaltyCustomerNotFoundException>()),
        );
        await expectLater(
          service.applyTrustedEvent(
            customerAccountId: customerA.accountId,
            programVersionId: program.programVersionId,
            sourceKey: ' ',
            sourceReference: 'fixture-blank-key',
            kind: LoyaltyEventKind.earn,
            pointsDelta: BigInt.one,
            occurredAtUtc: at,
          ),
          throwsA(isA<LoyaltyValidationException>()),
        );

        competingConnection = await _connect(Platform.environment);
        await competingConnection.execute('SET search_path TO "$schema"');
        final competingService = LoyaltyService(
          repository: LoyaltyRepository(competingConnection),
          authorization: AuthorizationService(
            AuthorizationRepository(competingConnection),
          ),
          auditEvents: AuditEventStore(competingConnection),
        );
        final concurrentResults = await Future.wait([
          _captureEvent(
            service,
            customerAccountId: customerA.accountId,
            programVersionId: program.programVersionId,
            sourceReference: 'fixture-redeem-a',
            kind: LoyaltyEventKind.redeem,
            pointsDelta: BigInt.from(-70),
            at: at.add(const Duration(minutes: 1)),
          ),
          _captureEvent(
            competingService,
            customerAccountId: customerA.accountId,
            programVersionId: program.programVersionId,
            sourceReference: 'fixture-redeem-b',
            kind: LoyaltyEventKind.redeem,
            pointsDelta: BigInt.from(-70),
            at: at.add(const Duration(minutes: 1)),
          ),
        ]);
        expect(concurrentResults.whereType<LoyaltyLedgerEntry>(), hasLength(1));
        expect(
          concurrentResults.whereType<LoyaltyInsufficientBalanceException>(),
          hasLength(1),
        );
        final customerABalance = await service.getOwnBalance(
          customerA.accountId,
        );
        expect(customerABalance.points, BigInt.from(30));
        expect(
          (await service.getOwnBalance(customerB.accountId)).points,
          BigInt.zero,
        );

        final maxValue = BigInt.parse('9223372036854775807');
        final topUp = await service.applyTrustedEvent(
          customerAccountId: customerA.accountId,
          programVersionId: program.programVersionId,
          sourceKey: 'trusted.support.adjustment',
          sourceReference: 'fixture-max-top-up',
          kind: LoyaltyEventKind.refund,
          pointsDelta: maxValue - customerABalance.points,
          occurredAtUtc: at.add(const Duration(minutes: 2)),
        );
        expect(topUp.balanceAfter, maxValue);
        await expectLater(
          service.applyTrustedEvent(
            customerAccountId: customerA.accountId,
            programVersionId: program.programVersionId,
            sourceKey: 'trusted.support.adjustment',
            sourceReference: 'fixture-overflow',
            kind: LoyaltyEventKind.refund,
            pointsDelta: BigInt.one,
            occurredAtUtc: at.add(const Duration(minutes: 3)),
          ),
          throwsA(isA<LoyaltyBalanceOverflowException>()),
        );

        final entries = await service.listOwnEntries(customerA.accountId);
        expect(entries, hasLength(3));
        expect(entries.first.balanceAfter, maxValue);
        expect(
          entries.any((entry) => entry.sourceReference == 'fixture-order-001'),
          isTrue,
        );
        expect(
          await _auditCount(
            connection,
            operationKey: 'loyalty.trusted_event.apply',
            subjectAccountId: customerA.accountId,
          ),
          3,
        );

        final claimsByToken = <String, SessionClaims>{
          'fixture-customer-a': _claims(
            customerA.accountId,
            SessionPrincipalKind.customer,
          ),
          'fixture-customer-b': _claims(
            customerB.accountId,
            SessionPrincipalKind.customer,
          ),
          'fixture-employee-viewer': _claims(
            viewer.accountId,
            SessionPrincipalKind.employee,
          ),
          'fixture-employee-admin': _claims(
            admin.accountId,
            SessionPrincipalKind.employee,
          ),
          'fixture-employee-unprivileged': _claims(
            unprivileged.accountId,
            SessionPrincipalKind.employee,
          ),
          'fixture-bad-customer': _claims(-1, SessionPrincipalKind.customer),
        };
        final routes = LoyaltyRoutes(service);
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          final token = request.headers.value(HttpHeaders.authorizationHeader);
          final claims = token == null
              ? _claims(-1, SessionPrincipalKind.customer)
              : claimsByToken[token.replaceFirst('Bearer ', '')] ??
                    _claims(-1, SessionPrincipalKind.customer);
          await routes.handle(request, claims: claims);
        });
        client = HttpClient();

        final ownBalance = await _request(
          client,
          server.port,
          'GET',
          '/api/loyalty/me',
          token: 'fixture-customer-a',
        );
        expect(ownBalance.$1, HttpStatus.ok);
        final ownBalanceBody =
            jsonDecode(ownBalance.$2) as Map<String, dynamic>;
        final ownBalanceFields =
            ownBalanceBody['balance'] as Map<String, dynamic>;
        expect(ownBalanceFields['customerAccountId'], customerA.accountId);
        expect(ownBalanceFields['points'], maxValue.toString());
        expect(
          ownBalanceFields['customerAccountId'],
          isNot(customerB.accountId),
        );
        final ownEntries = await _request(
          client,
          server.port,
          'GET',
          '/api/loyalty/me/entries?limit=2',
          token: 'fixture-customer-a',
        );
        expect(ownEntries.$1, HttpStatus.ok);
        expect(ownEntries.$2, contains('fixture-max-top-up'));
        expect(ownEntries.$2, isNot(contains('fixture-order-001')));
        final otherCustomer = await _request(
          client,
          server.port,
          'GET',
          '/api/loyalty/me',
          token: 'fixture-customer-b',
        );
        expect(otherCustomer.$1, HttpStatus.ok);
        expect(otherCustomer.$2, contains('"points":"0"'));
        final otherCustomerEntries = await _request(
          client,
          server.port,
          'GET',
          '/api/loyalty/me/entries',
          token: 'fixture-customer-b',
        );
        expect(otherCustomerEntries.$1, HttpStatus.ok);
        expect(
          (jsonDecode(otherCustomerEntries.$2)
              as Map<String, dynamic>)['entries'],
          isEmpty,
        );
        expect(otherCustomerEntries.$2, isNot(contains('fixture-order-001')));
        final nonCustomerRead = await _request(
          client,
          server.port,
          'GET',
          '/api/loyalty/me',
          token: 'fixture-employee-admin',
        );
        expect(nonCustomerRead.$1, HttpStatus.unauthorized);
        final badCustomerRead = await _request(
          client,
          server.port,
          'GET',
          '/api/loyalty/me',
          token: 'fixture-bad-customer',
        );
        expect(badCustomerRead.$1, HttpStatus.unauthorized);
        final accountOverride = await _request(
          client,
          server.port,
          'GET',
          '/api/loyalty/me?accountId=${customerB.accountId}',
          token: 'fixture-customer-a',
        );
        expect(accountOverride.$1, HttpStatus.badRequest);
        final deniedPrograms = await _request(
          client,
          server.port,
          'GET',
          '/api/admin/loyalty/programs',
          token: 'fixture-employee-unprivileged',
        );
        expect(deniedPrograms.$1, HttpStatus.forbidden);
        final deniedEnable = await _request(
          client,
          server.port,
          'PATCH',
          '/api/admin/loyalty/programs/${program.programVersionId}',
          token: 'fixture-employee-viewer',
          body: const {'enabled': true},
        );
        expect(deniedEnable.$1, HttpStatus.forbidden);
        expect(
          (await service.getProgram(
            admin.accountId,
            program.programVersionId,
          )).enabled,
          isTrue,
        );
        final visiblePrograms = await _request(
          client,
          server.port,
          'GET',
          '/api/admin/loyalty/programs',
          token: 'fixture-employee-viewer',
        );
        expect(visiblePrograms.$1, HttpStatus.ok);
        final customerAdmin = await _request(
          client,
          server.port,
          'GET',
          '/api/admin/loyalty/programs',
          token: 'fixture-customer-a',
        );
        expect(customerAdmin.$1, HttpStatus.unauthorized);
        final disabledProgram = await _request(
          client,
          server.port,
          'PATCH',
          '/api/admin/loyalty/programs/${program.programVersionId}',
          token: 'fixture-employee-admin',
          body: const {'enabled': false},
        );
        expect(disabledProgram.$1, HttpStatus.ok);
        expect(disabledProgram.$2, contains('"enabled":false'));
        expect(
          await _auditCount(
            connection,
            operationKey: 'admin.loyalty.programs.setEnabled',
            resultKey: 'success',
            actorAccountId: admin.accountId,
          ),
          1,
        );
        await expectLater(
          service.applyTrustedEvent(
            customerAccountId: customerA.accountId,
            programVersionId: program.programVersionId,
            sourceKey: 'trusted.order.completed',
            sourceReference: 'fixture-after-disable',
            kind: LoyaltyEventKind.earn,
            pointsDelta: BigInt.one,
            occurredAtUtc: at.add(const Duration(minutes: 4)),
          ),
          throwsA(isA<LoyaltyProgramInactiveException>()),
        );
        for (final path in ['/api/loyalty/me', '/api/loyalty/me/entries']) {
          final noCustomerWrite = await _request(
            client,
            server.port,
            'POST',
            path,
            token: 'fixture-customer-a',
            body: const {'pointsDelta': 1000000},
          );
          expect(noCustomerWrite.$1, HttpStatus.notFound);
        }
        expect(
          (await service.getOwnBalance(customerA.accountId)).points,
          maxValue,
        );
      } finally {
        client?.close(force: true);
        await server?.close(force: true);
        if (competingConnection != null) {
          await closePostgresConnection(competingConnection);
        }
        if (schemaCreated) {
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        }
        await closePostgresConnection(connection);
      }
    },
  );
}

Future<(int, String)> _request(
  HttpClient client,
  int port,
  String method,
  String path, {
  required String token,
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(
    method,
    Uri.parse('http://${InternetAddress.loopbackIPv4.address}:$port$path'),
  );
  request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  return (response.statusCode, await response.transform(utf8.decoder).join());
}

SessionClaims _claims(int accountId, SessionPrincipalKind principalKind) =>
    SessionClaims(
      sessionId: accountId > 0 ? accountId : 1,
      accountId: accountId,
      deviceId: 't047-synthetic-fixture',
      expiresAt: DateTime.utc(2030),
      principalKind: principalKind,
    );

Future<void> _grant(Connection connection, int accountId, String action) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT a.role_id, p.permission_id
      FROM accounts a CROSS JOIN permissions p
      WHERE a.account_id=@accountId
        AND p.screen_key='admin.loyalty.programs'
        AND p.action_key=@action
    '''),
    parameters: {'accountId': accountId, 'action': action},
  );
  expect(rows, hasLength(1));
  await connection.execute(
    Sql.named('''
      INSERT INTO role_permission_grants(role_id,permission_id)
      VALUES(@roleId,@permissionId) ON CONFLICT DO NOTHING
    '''),
    parameters: {'roleId': rows.single[0], 'permissionId': rows.single[1]},
  );
}

Future<void> _expectDatabaseReject(Future<Object?> operation) async {
  await expectLater(operation, throwsA(isA<ServerException>()));
}

Future<int> _auditCount(
  Connection connection, {
  required String operationKey,
  String? resultKey,
  int? actorAccountId,
  int? subjectAccountId,
}) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT COUNT(*) FROM audit_events
      WHERE operation_key=@operationKey
        AND (@resultKey::TEXT IS NULL OR result_key=@resultKey)
        AND (@actorAccountId::BIGINT IS NULL OR actor_account_id=@actorAccountId)
        AND (@subjectAccountId::BIGINT IS NULL OR subject_account_id=@subjectAccountId)
    '''),
    parameters: {
      'operationKey': operationKey,
      'resultKey': resultKey,
      'actorAccountId': actorAccountId,
      'subjectAccountId': subjectAccountId,
    },
  );
  return rows.single[0] as int;
}

Future<Object> _captureEvent(
  LoyaltyService service, {
  required int customerAccountId,
  required int programVersionId,
  required String sourceReference,
  required LoyaltyEventKind kind,
  required BigInt pointsDelta,
  required DateTime at,
}) async {
  try {
    return await service.applyTrustedEvent(
      customerAccountId: customerAccountId,
      programVersionId: programVersionId,
      sourceKey: 'trusted.concurrent.redeem',
      sourceReference: sourceReference,
      kind: kind,
      pointsDelta: pointsDelta,
      occurredAtUtc: at,
    );
  } catch (error) {
    return error;
  }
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
