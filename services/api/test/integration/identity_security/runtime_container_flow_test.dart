import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/auth/password/password_hasher.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _staffStatus = 'b03-runtime-test-staff-active';
const _accountResource = 'b03-runtime-test.accounts';
const _roleResource = 'b03-runtime-test.roles';
const _requesterUsername = 'b03.runtime.requester';
const _reviewerUsername = 'b03.runtime.reviewer';
const _requestPassword = 'test-only-b03-runtime-requester-password';
const _reviewPassword = 'test-only-b03-runtime-reviewer-password';
const _newEmployeeUsername = 'b03.runtime.new.employee';
const _newEmployeePassword = 'test-only-b03-runtime-approved-password';

void main() {
  test('compiled API container serves TLS identity, scoped account and approval routes', () async {
    final image = Platform.environment['B03_API_RUNTIME_IMAGE'];
    if (image == null || image.trim().isEmpty) {
      throw StateError(
        'B03_API_RUNTIME_IMAGE is required by the runtime gate.',
      );
    }
    final pg = _pgSettings(Platform.environment);
    final setup = await openPostgresConnection(
      host: pg.host,
      port: pg.port,
      database: pg.database,
      username: pg.username,
      password: pg.password,
      sslMode: pg.sslMode,
    );
    final schema =
        'b03_runtime_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    final temp = Directory(
      '${Directory.current.path}/.b03-runtime-test-$pid-${DateTime.now().microsecondsSinceEpoch}',
    );
    await temp.create();
    final certificate = File('${temp.path}/server.pem');
    final privateKey = File('${temp.path}/server.key');
    final containerName = 'dme-b03-runtime-$pid';
    final port = await _freePort();
    HttpClient? client;
    Process? container;
    var schemaCreated = false;
    var roleSearchPathSet = false;
    String? databaseRole;
    String? databaseName;

    try {
      await setup.execute('CREATE SCHEMA ${_quoteIdentifier(schema)}');
      schemaCreated = true;
      await setup.execute('SET search_path TO ${_quoteIdentifier(schema)}');
      await applyMigrations(
        connection: setup,
        migrationsDirectory: Directory('lib/database/migrations'),
      );
      final identity = await setup.execute(
        'SELECT current_user, current_database()',
      );
      databaseRole = identity.single[0] as String;
      databaseName = identity.single[1] as String;

      final requesterRole = await _insertStaffRole(setup, 'requester');
      final reviewerRole = await _insertStaffRole(setup, 'reviewer');
      final targetRole = await _insertStaffRole(setup, 'target');
      final requester = await _insertAccount(setup, requesterRole);
      final reviewer = await _insertAccount(setup, reviewerRole);

      final accountView = await _insertPermission(
        setup,
        'admin.accounts',
        'view',
      );
      final accountAdd = await _insertPermission(
        setup,
        'admin.accounts',
        'add',
      );
      final accountEdit = await _insertPermission(
        setup,
        'admin.accounts',
        'edit',
      );
      final roleView = await _insertPermission(setup, 'admin.roles', 'view');
      final approvalView = await _insertPermission(
        setup,
        'admin.approvals',
        'view',
      );
      final approvalApprove = await _insertPermission(
        setup,
        'admin.approvals',
        'approve',
      );
      for (final permission in [
        accountView,
        accountAdd,
        accountEdit,
        roleView,
      ]) {
        await _grant(setup, requesterRole, permission);
      }
      await _grant(setup, targetRole, accountView);
      await _grant(setup, reviewerRole, approvalView);
      await _grant(setup, reviewerRole, approvalApprove);
      await _insertScope(setup, requester, _roleResource, targetRole);

      final credentials = EmployeeCredentialsRepository(setup);
      final hasher = Argon2idPasswordHasher();
      for (final row in [
        (requester, _requesterUsername, _requestPassword),
        (reviewer, _reviewerUsername, _reviewPassword),
      ]) {
        final inserted = await credentials.createForAccount(
          accountId: row.$1,
          username: row.$2,
          passwordHash: await hasher.hash(row.$3),
        );
        expect(inserted, isTrue);
      }

      final alterRoleSql = await setup.execute(
        Sql.named('''
            SELECT format(
              'ALTER ROLE %I IN DATABASE %I SET search_path TO %I',
              current_user, current_database(), @schema::text
            )
          '''),
        parameters: {'schema': schema},
      );
      await setup.execute(alterRoleSql.single[0] as String);
      roleSearchPathSet = true;

      final cert = await Process.run('openssl', [
        'req',
        '-x509',
        '-newkey',
        'rsa:2048',
        '-nodes',
        '-days',
        '2',
        '-keyout',
        privateKey.path,
        '-out',
        certificate.path,
        '-subj',
        '/CN=127.0.0.1',
        '-addext',
        'subjectAltName=IP:127.0.0.1,DNS:localhost',
      ]);
      expect(cert.exitCode, 0, reason: 'test TLS certificate generation');
      // Docker's non-root runtime user needs traversal permission to the
      // temporary test mount; the synthetic key itself stays read-only.
      await Process.run('chmod', ['0755', temp.path]);
      await Process.run('chmod', ['0444', certificate.path, privateKey.path]);

      // Missing external TLS must fail before any API listener is opened.
      final invalid = await Process.run('docker', [
        'run',
        '--rm',
        '--network',
        'host',
        '--env',
        'APP_ENV=test',
        '--env',
        'API_PORT=$port',
        image,
      ], runInShell: false);
      expect(invalid.exitCode, 64);
      expect(
        '${invalid.stdout}${invalid.stderr}',
        isNot(contains('PGPASSWORD')),
      );

      container = await Process.start('docker', [
        'run',
        '--rm',
        '--network',
        'host',
        '--name',
        containerName,
        '--mount',
        'type=bind,src=${certificate.path},dst=/run/api-server.pem,readonly',
        '--mount',
        'type=bind,src=${privateKey.path},dst=/run/test-only-api-server.key,readonly',
        '--env',
        'APP_ENV=test',
        '--env',
        'API_PORT=$port',
        '--env',
        'API_TLS_CERTIFICATE_CHAIN_FILE=/run/api-server.pem',
        '--env',
        'API_TLS_PRIVATE_KEY_FILE=/run/test-only-api-server.key',
        '--env',
        'PGHOST=${pg.host}',
        '--env',
        'PGPORT=${pg.port}',
        '--env',
        'PGDATABASE=${pg.database}',
        '--env',
        'PGUSER=${pg.username}',
        '--env',
        'PGPASSWORD=${pg.password}',
        '--env',
        'PGSSLMODE=${pg.sslMode == SslMode.disable ? 'disable' : 'require'}',
        '--env',
        'CUSTOMER_ELIGIBLE_STATUS_KEYS=b03-runtime-test-customer-active',
        '--env',
        'EMPLOYEE_ELIGIBLE_STATUS_KEYS=$_staffStatus',
        '--env',
        'STAFF_LOGIN_MAX_ATTEMPTS=4',
        '--env',
        'STAFF_LOGIN_WINDOW_SECONDS=600',
        '--env',
        'STAFF_LOGIN_RATE_LIMIT_KEY=test-only-b03-runtime-rate-limit-key-32bytes',
        '--env',
        'SESSION_TTL_SECONDS=600',
        '--env',
        'OTP_DELIVERY_MODE=disabled',
        '--env',
        'OTP_HMAC_KEY=test-only-b03-runtime-otp-hmac-key-32bytes',
        '--env',
        'OTP_VALIDITY_SECONDS=120',
        '--env',
        'OTP_MAX_ATTEMPTS=3',
        '--env',
        'OTP_CODE_LENGTH=6',
        '--env',
        'OTP_RESEND_WINDOW_SECONDS=600',
        '--env',
        'OTP_RESEND_MAX_REQUESTS=3',
        '--env',
        'SUSPICIOUS_AUDIT_OPERATION_KEYS=admin.account.create,admin.account.list,admin.approval.review',
        '--env',
        'API_ACCOUNT_RESOURCE_KEY=$_accountResource',
        '--env',
        'API_ROLE_RESOURCE_KEY=$_roleResource',
        '--env',
        'API_AUDIT_EVENT_RESOURCE_KEY=b03-runtime-test.audit',
        image,
      ], runInShell: false);
      unawaited(container.stdout.drain<void>());
      unawaited(container.stderr.drain<void>());

      final trustedContext = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificates(certificate.path);
      client = HttpClient(context: trustedContext);
      final base = Uri(scheme: 'https', host: '127.0.0.1', port: port);
      await _waitForHealth(client, base);
      expect((await _send(client, base, 'GET', '/health')).statusCode, 200);

      final socket = await WebSocket.connect(
        'wss://127.0.0.1:$port/ws',
        customClient: client,
      );
      expect(socket.readyState, WebSocket.open);
      await socket.close();

      final unauthenticated = await _send(
        client,
        base,
        'GET',
        '/api/admin/accounts/creation-options',
      );
      expect(unauthenticated.statusCode, HttpStatus.unauthorized);
      final resultFile = File('${temp.path}/manager-flow.json');
      await _runFlutterStage(
        stage: 'managerCreate',
        base: base,
        certificate: certificate,
        resultFile: resultFile,
      );
      final managerResult =
          jsonDecode(await resultFile.readAsString()) as Map<String, dynamic>;
      final createdAccountId = managerResult['accountId'] as int;
      final approvalId = managerResult['approvalId'] as int;
      final creatorScope = await setup.execute(
        Sql.named('''
            SELECT account_id, resource_key, record_key
            FROM account_resource_scopes
            WHERE account_id = @creatorId
              AND resource_key = @resourceKey
              AND record_key = @recordKey
          '''),
        parameters: {
          'creatorId': requester,
          'resourceKey': _accountResource,
          'recordKey': createdAccountId.toString(),
        },
      );
      expect(creatorScope, hasLength(1));
      final newEmployeeScopes = await setup.execute(
        Sql.named('''
            SELECT 1 FROM account_resource_scopes WHERE account_id = @accountId
          '''),
        parameters: {'accountId': createdAccountId},
      );
      expect(newEmployeeScopes, isEmpty);
      final createdCredentials = await setup.execute(
        Sql.named('''
            SELECT 1 FROM account_credentials WHERE account_id = @accountId
          '''),
        parameters: {'accountId': createdAccountId},
      );
      expect(createdCredentials, isEmpty);
      // Reviewer access is explicit Super Admin fixture setup under T027's
      // existing authorization-table policy. It targets only this new account.
      await _insertScope(setup, reviewer, _accountResource, createdAccountId);
      await _runFlutterStage(
        stage: 'reviewerApprove',
        base: base,
        certificate: certificate,
        resultFile: resultFile,
      );
      await _runFlutterStage(
        stage: 'requesterFinish',
        base: base,
        certificate: certificate,
        resultFile: resultFile,
      );
      final ownRequest = await setup.execute(
        Sql.named('''
            SELECT status, requester_account_id, target_record_key
            FROM sensitive_approval_requests WHERE approval_id = @approvalId
          '''),
        parameters: {'approvalId': approvalId},
      );
      // The requester completed the approved one-time operation in the final
      // Flutter stage, so the durable approval record must now be consumed.
      expect(ownRequest.single[0], 'consumed');
      expect(ownRequest.single[1], requester);
      expect(ownRequest.single[2], createdAccountId.toString());
      final credentialRow = await setup.execute(
        Sql.named('''
            SELECT username FROM account_credentials WHERE account_id = @accountId
          '''),
        parameters: {'accountId': createdAccountId},
      );
      expect(credentialRow.single[0], _newEmployeeUsername);
    } finally {
      client?.close(force: true);
      if (container != null) {
        await Process.run('docker', ['rm', '--force', containerName]);
      }
      if (roleSearchPathSet && databaseRole != null && databaseName != null) {
        final reset = await setup.execute(
          Sql.named('''
              SELECT format(
                'ALTER ROLE %I IN DATABASE %I RESET search_path',
                @role::text, @database::text
              )
            '''),
          parameters: {'role': databaseRole, 'database': databaseName},
        );
        await setup.execute(reset.single[0] as String);
      }
      if (schemaCreated) {
        await setup.execute('DROP SCHEMA ${_quoteIdentifier(schema)} CASCADE');
      }
      await closePostgresConnection(setup);
      await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}

final class _PgSettings {
  const _PgSettings({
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

_PgSettings _pgSettings(Map<String, String> environment) {
  for (final name in ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD']) {
    if ((environment[name] ?? '').trim().isEmpty) {
      throw FormatException('Missing test PostgreSQL setting $name.');
    }
  }
  final port = int.tryParse(environment['PGPORT'] ?? '5432');
  if (port == null || port < 1 || port > 65535) {
    throw const FormatException('PGPORT must be from 1 to 65535.');
  }
  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    _ => throw const FormatException('PGSSLMODE must be require or disable.'),
  };
  return _PgSettings(
    host: environment['PGHOST']!.trim(),
    port: port,
    database: environment['PGDATABASE']!.trim(),
    username: environment['PGUSER']!.trim(),
    password: environment['PGPASSWORD']!,
    sslMode: sslMode,
  );
}

String _quoteIdentifier(String value) => '"${value.replaceAll('"', '""')}"';

Future<int> _insertStaffRole(Connection connection, String suffix) async {
  final rows = await connection.execute(
    Sql.named('''
      INSERT INTO roles (role_key, display_name, is_system_role, is_staff_role)
      VALUES (@roleKey, @displayName, FALSE, TRUE)
      RETURNING role_id
    '''),
    parameters: {
      'roleKey':
          'b03.runtime.$suffix.${pid}_${DateTime.now().microsecondsSinceEpoch}',
      'displayName': 'B03 runtime test $suffix',
    },
  );
  return rows.single[0] as int;
}

Future<int> _insertAccount(Connection connection, int roleId) async {
  final rows = await connection.execute(
    Sql.named('''
      INSERT INTO accounts (role_id, status) VALUES (@roleId, @status)
      RETURNING account_id
    '''),
    parameters: {'roleId': roleId, 'status': _staffStatus},
  );
  return rows.single[0] as int;
}

Future<int> _insertPermission(
  Connection connection,
  String screenKey,
  String actionKey,
) async {
  await connection.execute(
    Sql.named('''
      INSERT INTO permissions (screen_key, action_key)
      VALUES (@screenKey, @actionKey)
      ON CONFLICT (screen_key, action_key) DO NOTHING
    '''),
    parameters: {'screenKey': screenKey, 'actionKey': actionKey},
  );
  final rows = await connection.execute(
    Sql.named('''
      SELECT permission_id FROM permissions
      WHERE screen_key = @screenKey AND action_key = @actionKey
    '''),
    parameters: {'screenKey': screenKey, 'actionKey': actionKey},
  );
  return rows.single[0] as int;
}

Future<void> _grant(Connection connection, int roleId, int permissionId) async {
  await connection.execute(
    Sql.named('''
      INSERT INTO role_permission_grants (role_id, permission_id)
      VALUES (@roleId, @permissionId)
    '''),
    parameters: {'roleId': roleId, 'permissionId': permissionId},
  );
}

Future<void> _insertScope(
  Connection connection,
  int accountId,
  String resourceKey,
  int recordId,
) async {
  await connection.execute(
    Sql.named('''
      INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
      VALUES (@accountId, @resourceKey, @recordKey)
    '''),
    parameters: {
      'accountId': accountId,
      'resourceKey': resourceKey,
      'recordKey': recordId.toString(),
    },
  );
}

Future<int> _freePort() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = server.port;
  await server.close();
  return port;
}

Future<void> _waitForHealth(HttpClient client, Uri base) async {
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  Object? lastError;
  while (DateTime.now().isBefore(deadline)) {
    try {
      final response = await _send(client, base, 'GET', '/health');
      if (response.statusCode == HttpStatus.ok) return;
      lastError = StateError('Health returned ${response.statusCode}.');
    } on Object catch (error) {
      lastError = error;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  throw StateError('Runtime container did not become healthy: $lastError');
}

Future<_HttpResult> _send(
  HttpClient client,
  Uri base,
  String method,
  String path, {
  String? token,
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(method, base.resolve(path));
  request.headers.contentType = ContentType.json;
  if (token != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (body != null) request.write(jsonEncode(body));
  final response = await request.close();
  final text = await utf8.decoder.bind(response).join();
  final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Expected a JSON object response.');
  }
  return _HttpResult(response.statusCode, text, decoded);
}

final class _HttpResult {
  const _HttpResult(this.statusCode, this.responseText, this.jsonBody);
  final int statusCode;
  final String responseText;
  final Map<String, dynamic> jsonBody;
}

Future<void> _runFlutterStage({
  required String stage,
  required Uri base,
  required File certificate,
  required File resultFile,
}) async {
  final repositoryRoot = Directory.current.parent.parent.path;
  final clientDirectory = '$repositoryRoot/apps/client';
  final runner = 'test/identity_security_operational_runner_test.dart';
  if (!await File('$clientDirectory/$runner').exists()) {
    throw StateError('Missing real API Flutter integration runner: $runner');
  }
  if (stage == 'managerCreate' && await resultFile.exists()) {
    await resultFile.delete();
  }
  final process = await Process.start(
    'flutter',
    ['test', '--concurrency=1', runner, '--reporter', 'expanded'],
    workingDirectory: clientDirectory,
    environment: {
      ...Platform.environment,
      'B03_OPERATIONAL_STAGE': stage,
      'B03_OPERATIONAL_API_URL': base.toString(),
      'B03_RUNTIME_TLS_CERT': certificate.path,
      'B03_OPERATIONAL_RESULT_FILE': resultFile.path,
      'B03_OPERATIONAL_MANAGER_USERNAME': _requesterUsername,
      'B03_OPERATIONAL_MANAGER_PASSWORD': _requestPassword,
      'B03_OPERATIONAL_REVIEWER_USERNAME': _reviewerUsername,
      'B03_OPERATIONAL_REVIEWER_PASSWORD': _reviewPassword,
      'B03_OPERATIONAL_NEW_EMPLOYEE_USERNAME': _newEmployeeUsername,
      'B03_OPERATIONAL_NEW_EMPLOYEE_PASSWORD': _newEmployeePassword,
    },
    runInShell: false,
  );
  final standardOutput = StringBuffer();
  final standardError = StringBuffer();
  final outputDone = process.stdout.transform(utf8.decoder).listen((chunk) {
    standardOutput.write(chunk);
    stdout.write('[$stage] $chunk');
  }).asFuture<void>();
  final errorDone = process.stderr.transform(utf8.decoder).listen((chunk) {
    standardError.write(chunk);
    stderr.write('[$stage] $chunk');
  }).asFuture<void>();
  final int exitCode;
  try {
    exitCode = await process.exitCode.timeout(const Duration(seconds: 90));
  } on TimeoutException {
    process.kill(ProcessSignal.sigterm);
    await process.exitCode;
    await Future.wait([outputDone, errorDone]);
    throw StateError(
      'Flutter operational stage $stage exceeded 90 seconds:\n'
      '${standardOutput.toString()}\n${standardError.toString()}',
    );
  }
  await Future.wait([outputDone, errorDone]);
  expect(
    exitCode,
    0,
    reason:
        'Flutter operational stage $stage failed:\n'
        '${standardOutput.toString()}\n${standardError.toString()}',
  );
}
