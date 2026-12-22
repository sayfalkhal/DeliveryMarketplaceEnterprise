import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
import 'package:delivery_marketplace_api/http/stores/store_media_routes.dart';
import 'package:delivery_marketplace_api/media/store_media_config.dart';
import 'package:delivery_marketplace_api/media/store_media_repository.dart';
import 'package:delivery_marketplace_api/media/store_media_service.dart';
import 'package:delivery_marketplace_api/storage/object_storage.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _bucket = 'delivery-t020-test';
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/kKsAAAAASUVORK5CYII=',
);

void main() {
  test('S3-backed logo and cover are independent and reject invalid/unauthorized requests', () async {
    final settings = _settings(Platform.environment);
    final endpoint = Uri.parse(_required(Platform.environment, 'S3_ENDPOINT'));
    final accessKey = _required(Platform.environment, 'S3_ACCESS_KEY_ID');
    final secretKey = _required(Platform.environment, 'S3_SECRET_ACCESS_KEY');
    final bucket = _required(Platform.environment, 'S3_BUCKET');
    if (bucket != _bucket)
      throw const FormatException('Use the dedicated T020 test bucket.');
    final storage = ObjectStorageClient(
      endpoint: endpoint,
      accessKeyId: accessKey,
      secretAccessKey: secretKey,
      region: Platform.environment['S3_REGION'] ?? 'us-east-1',
      usePathStyle: Platform.environment['S3_USE_PATH_STYLE'] != 'false',
    );
    final connection = await _connect(settings);
    Connection? sessionConnection;
    HttpServer? server;
    HttpClient? client;
    final schema = 't033_media_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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

      final permissionRows = await connection.execute(
        Sql.named('''
        SELECT permission_id, action_key FROM permissions
        WHERE screen_key = 'admin.stores' AND action_key IN ('view', 'edit')
      '''),
      );
      final adminRoleRows = await connection.execute(
        "SELECT role_id FROM roles WHERE role_key='admin'",
      );
      final adminRoleId = adminRoleRows.single[0] as int;
      for (final row in permissionRows) {
        await connection.execute(
          Sql.named('''
          INSERT INTO role_permission_grants (role_id, permission_id)
          VALUES (@roleId, @permissionId) ON CONFLICT DO NOTHING
        '''),
          parameters: {'roleId': adminRoleId, 'permissionId': row[0]},
        );
      }
      final limitedRole = await connection.execute(
        Sql.named('''
        INSERT INTO roles (role_key, display_name, is_system_role, is_staff_role)
        VALUES (@key, 'T033 limited', FALSE, TRUE) RETURNING role_id
      '''),
        parameters: {'key': 't033.limited.$pid'},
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
      final storeRows = await connection.execute(
        Sql.named('''
        INSERT INTO stores (name_ar, name_en, status, is_visible)
        VALUES ('متجر اختبار', 'Fixture store', 'open', TRUE) RETURNING store_id
      '''),
      );
      final storeId = storeRows.single[0] as int;

      final audit = AuditEventStore(connection);
      final staffPolicy = EmployeeAuthenticationPolicy.fromEnvironment(const {
        'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 'test-staff-active',
        'STAFF_LOGIN_MAX_ATTEMPTS': '5',
        'STAFF_LOGIN_WINDOW_SECONDS': '900',
        'STAFF_LOGIN_RATE_LIMIT_KEY':
            'test-only-t033-login-rate-key-0123456789',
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
      final auth = EmployeeAuthenticationService(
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
        roleScreenKey: 't033.roles',
        roleResourceKey: 't033.role-record',
        accountScreenKey: 't033.accounts',
        accountResourceKey: 't033.account-record',
      );
      final otp = CustomerOtpService(
        auditEvents: audit,
        challenges: CustomerOtpChallenges(
          connection: connection,
          auditEvents: audit,
          hmacKey: utf8.encode(
            'test-only-t033-otp-hmac-key-long-enough-012345',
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
      final mediaService = StoreMediaService(
        repository: StoreMediaRepository(connection),
        objectStorage: storage,
        bucket: bucket,
        config: StoreMediaConfig.fromEnvironment(Platform.environment),
        authorization: AuthorizationService(
          AuthorizationRepository(connection),
        ),
      );
      server = await startApiServer(
        customerOtpService: otp,
        sessionService: sessions,
        employeeAuthenticationService: auth,
        adminAccountManagementService: adminApi,
        storeMediaRoutes: StoreMediaRoutes(mediaService),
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
      if (adminSession == null || limitedSession == null)
        fail('Unable to create media test sessions.');

      final logoBytes = Uint8List.fromList(_png);
      final coverBytes = Uint8List.fromList([..._png, 8, 9, 10, 11]);
      for (final kindAndBytes in [('logo', logoBytes), ('cover', coverBytes)]) {
        final upload = await _sendRaw(
          client,
          base,
          'POST',
          '/api/admin/stores/$storeId/media/${kindAndBytes.$1}',
          adminSession.token,
          bytes: kindAndBytes.$2,
          contentType: 'image/png',
        );
        expect(upload.statusCode, HttpStatus.ok);
        final body =
            jsonDecode(utf8.decode(upload.bytes)) as Map<String, dynamic>;
        expect(body, {
          'media': {
            'contentType': 'image/png',
            'sizeBytes': kindAndBytes.$2.length,
          },
        });
        expect(utf8.decode(upload.bytes), isNot(contains('objectKey')));
        expect(utf8.decode(upload.bytes), isNot(contains(accessKey)));
        expect(utf8.decode(upload.bytes), isNot(contains(secretKey)));
      }
      for (final kindAndBytes in [('logo', logoBytes), ('cover', coverBytes)]) {
        final adminRead = await _sendRaw(
          client,
          base,
          'GET',
          '/api/admin/stores/$storeId/media/${kindAndBytes.$1}',
          adminSession.token,
        );
        expect(adminRead.statusCode, HttpStatus.ok);
        expect(adminRead.contentType, 'image/png');
        expect(adminRead.bytes, orderedEquals(kindAndBytes.$2));
        final publicRead = await _sendRaw(
          client,
          base,
          'GET',
          '/api/stores/$storeId/media/${kindAndBytes.$1}',
          '',
        );
        expect(publicRead.statusCode, HttpStatus.ok);
        expect(publicRead.bytes, orderedEquals(kindAndBytes.$2));
      }

      final unsupported = await _sendRaw(
        client,
        base,
        'POST',
        '/api/admin/stores/$storeId/media/logo',
        adminSession.token,
        bytes: Uint8List.fromList([1, 2, 3]),
        contentType: 'application/octet-stream',
      );
      expect(unsupported.statusCode, HttpStatus.unsupportedMediaType);
      final invalidSignature = await _sendRaw(
        client,
        base,
        'POST',
        '/api/admin/stores/$storeId/media/logo',
        adminSession.token,
        bytes: Uint8List.fromList([1, 2, 3]),
        contentType: 'image/png',
      );
      expect(invalidSignature.statusCode, HttpStatus.badRequest);
      final maxBytes = int.parse(
        Platform.environment['STORE_MEDIA_MAX_BYTES']!,
      );
      final oversized = await _sendRaw(
        client,
        base,
        'POST',
        '/api/admin/stores/$storeId/media/logo',
        adminSession.token,
        bytes: Uint8List(maxBytes + 1),
        contentType: 'image/png',
      );
      expect(oversized.statusCode, HttpStatus.requestEntityTooLarge);
      final deniedUpload = await _sendRaw(
        client,
        base,
        'POST',
        '/api/admin/stores/$storeId/media/logo',
        limitedSession.token,
        bytes: logoBytes,
        contentType: 'image/png',
      );
      expect(deniedUpload.statusCode, HttpStatus.forbidden);
      final deniedRead = await _sendRaw(
        client,
        base,
        'GET',
        '/api/admin/stores/$storeId/media/logo',
        limitedSession.token,
      );
      expect(deniedRead.statusCode, HttpStatus.forbidden);

      await connection.execute(
        Sql.named('UPDATE stores SET is_visible=FALSE WHERE store_id=@id'),
        parameters: {'id': storeId},
      );
      final hiddenStorePublicRead = await _sendRaw(
        client,
        base,
        'GET',
        '/api/stores/$storeId/media/logo',
        '',
      );
      expect(hiddenStorePublicRead.statusCode, HttpStatus.notFound);
      final deleteLogo = await _send(
        client,
        base,
        'DELETE',
        '/api/admin/stores/$storeId/media/logo',
        adminSession.token,
      );
      expect(deleteLogo.statusCode, HttpStatus.ok);
      final deletedRead = await _sendRaw(
        client,
        base,
        'GET',
        '/api/admin/stores/$storeId/media/logo',
        adminSession.token,
      );
      expect(deletedRead.statusCode, HttpStatus.notFound);
      final coverStillExists = await _sendRaw(
        client,
        base,
        'GET',
        '/api/admin/stores/$storeId/media/cover',
        adminSession.token,
      );
      expect(coverStillExists.statusCode, HttpStatus.ok);
      expect(coverStillExists.bytes, orderedEquals(coverBytes));
      final deleteCover = await _send(
        client,
        base,
        'DELETE',
        '/api/admin/stores/$storeId/media/cover',
        adminSession.token,
      );
      expect(deleteCover.statusCode, HttpStatus.ok);
    } finally {
      client?.close(force: true);
      await server?.close(force: true);
      await storage.close();
      try {
        if (schemaCreated)
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
      } finally {
        await closePostgresConnection(connection);
        if (sessionConnection != null)
          await closePostgresConnection(sessionConnection);
      }
    }
  });
}

Future<_Response> _sendRaw(
  HttpClient client,
  Uri base,
  String method,
  String path,
  String token, {
  List<int> bytes = const <int>[],
  String contentType = 'application/json',
}) async {
  final request = await client.openUrl(method, base.resolve(path));
  if (token.isNotEmpty)
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  request.headers.contentType = ContentType.parse(contentType);
  request.add(bytes);
  final response = await request.close();
  final responseBytes = await response.fold<BytesBuilder>(
    BytesBuilder(),
    (builder, chunk) => builder..add(chunk),
  );
  return _Response(
    response.statusCode,
    response.headers.contentType?.mimeType,
    Uint8List.fromList(responseBytes.takeBytes()),
  );
}

Future<_Response> _send(
  HttpClient client,
  Uri base,
  String method,
  String path,
  String token,
) async => _sendRaw(client, base, method, path, token);

final class _Response {
  const _Response(this.statusCode, this.contentType, this.bytes);
  final int statusCode;
  final String? contentType;
  final Uint8List bytes;
}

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

_Settings _settings(Map<String, String> env) => _Settings(
  _required(env, 'PGHOST'),
  int.parse(env['PGPORT'] ?? '5432'),
  _required(env, 'PGDATABASE'),
  _required(env, 'PGUSER'),
  _required(env, 'PGPASSWORD'),
  env['PGSSLMODE'] == 'disable' ? SslMode.disable : SslMode.require,
);

Future<Connection> _connect(_Settings s) => openPostgresConnection(
  host: s.host,
  port: s.port,
  database: s.database,
  username: s.username,
  password: s.password,
  sslMode: s.sslMode,
);

String _required(Map<String, String> env, String key) {
  final value = env[key]?.trim();
  if (value == null || value.isEmpty)
    throw FormatException('$key is required.');
  return value;
}

final class _NoOtpDelivery implements OtpTransport {
  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {}
}
