import 'dart:convert';
import 'dart:io';
import 'dart:math';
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
import 'package:delivery_marketplace_api/catalog/product_media/product_media_config.dart';
import 'package:delivery_marketplace_api/catalog/product_media/product_media_repository.dart';
import 'package:delivery_marketplace_api/catalog/product_media/product_media_service.dart';
import 'package:delivery_marketplace_api/catalog/products/product_catalog_repository.dart';
import 'package:delivery_marketplace_api/catalog/products/product_catalog_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/catalog/product_media_routes.dart';
import 'package:delivery_marketplace_api/http/catalog/product_routes.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:delivery_marketplace_api/storage/object_storage.dart';
import 'package:image/image.dart' as image;
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _bucket = 'delivery-t020-test';

void main() {
  test('S3-backed product media compresses, orders, promotes primary, hides, and enforces access', () async {
    final settings = _settings(Platform.environment);
    final endpoint = Uri.parse(_required(Platform.environment, 'S3_ENDPOINT'));
    final accessKey = _required(Platform.environment, 'S3_ACCESS_KEY_ID');
    final secretKey = _required(Platform.environment, 'S3_SECRET_ACCESS_KEY');
    final bucket = _required(Platform.environment, 'S3_BUCKET');
    if (bucket != _bucket) {
      throw const FormatException('Use the dedicated T020 S3Mock test bucket.');
    }
    final config = ProductMediaConfig.fromEnvironment({
      ...Platform.environment,
      'PRODUCT_MEDIA_MAX_INPUT_BYTES': '524288',
      'PRODUCT_MEDIA_ALLOWED_MIME_TYPES': 'image/jpeg,image/png,image/webp',
      'PRODUCT_MEDIA_MAX_DIMENSION': '64',
      'PRODUCT_MEDIA_JPEG_QUALITY': '45',
      'PRODUCT_MEDIA_WEBP_QUALITY': '45',
      'PRODUCT_MEDIA_PNG_COMPRESSION_LEVEL': '9',
    });
    expect(
      () => ProductMediaConfig.fromEnvironment(const {
        'PRODUCT_MEDIA_ALLOWED_MIME_TYPES': 'image/jpeg',
      }),
      throwsFormatException,
    );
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
    final schema = 't036_media_${pid}_${DateTime.now().microsecondsSinceEpoch}';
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
        VALUES (@key, 'T036 limited', FALSE, TRUE) RETURNING role_id
      '''),
        parameters: {'key': 't036.limited.$pid'},
      );
      final admin = await AccountRepository(connection)
          .createAccount(roleKey: 'admin', status: 'test-staff-active');
      final limitedAccount = await connection.execute(
        Sql.named('''
        INSERT INTO accounts (role_id, status)
        VALUES (@roleId, 'test-staff-active') RETURNING account_id
      '''),
        parameters: {'roleId': limitedRole.single[0]},
      );
      for (final action in ['view', 'edit']) {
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
      Future<int> createProduct(String suffix) async {
        final row = await connection.execute(
          Sql.named('''
          INSERT INTO catalog_products
            (name_ar, name_en, barcode, internal_code, category_id)
          VALUES (@nameAr, @nameEn, @barcode, @internalCode, @categoryId)
          RETURNING product_id
        '''),
          parameters: {
            'nameAr': 'منتج $suffix',
            'nameEn': 'Product $suffix',
            'barcode': 'T036-$suffix',
            'internalCode': 'T036-CODE-$suffix',
            'categoryId': categoryId,
          },
        );
        return row.single[0] as int;
      }

      final productId = await createProduct('one');
      final otherProductId = await createProduct('two');
      final audit = AuditEventStore(connection);
      final staffPolicy = EmployeeAuthenticationPolicy.fromEnvironment(const {
        'EMPLOYEE_ELIGIBLE_STATUS_KEYS': 'test-staff-active',
        'STAFF_LOGIN_MAX_ATTEMPTS': '5',
        'STAFF_LOGIN_WINDOW_SECONDS': '900',
        'STAFF_LOGIN_RATE_LIMIT_KEY': 'test-only-t036-rate-key-0123456789',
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
        roleScreenKey: 't036.roles',
        roleResourceKey: 't036.role-record',
        accountScreenKey: 't036.accounts',
        accountResourceKey: 't036.account-record',
      );
      final otp = CustomerOtpService(
        auditEvents: audit,
        challenges: CustomerOtpChallenges(
          connection: connection,
          auditEvents: audit,
          hmacKey: utf8.encode('test-only-t036-otp-hmac-key-long-enough-1234'),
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
      final media = ProductMediaService(
        repository: ProductMediaRepository(connection),
        objectStorage: storage,
        bucket: bucket,
        config: config,
        authorization: authorization,
      );
      server = await startApiServer(
        customerOtpService: otp,
        sessionService: sessions,
        employeeAuthenticationService: employeeAuth,
        adminAccountManagementService: adminApi,
        productCatalogRoutes: ProductCatalogRoutes(catalog),
        productMediaRoutes: ProductMediaRoutes(media),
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
        fail('Unable to create T036 test sessions.');
      }

      final source = _makeLargeJpeg();
      final decodedSource = image.decodeImage(source)!;
      expect(max(decodedSource.width, decodedSource.height), greaterThan(64));
      final uploadOne = await _sendRaw(
        client,
        base,
        'POST',
        '/api/admin/catalog/products/$productId/media',
        adminSession.token,
        source,
        'image/jpeg',
      );
      expect(uploadOne.statusCode, HttpStatus.created);
      final first = uploadOne.body['media'] as Map;
      final mediaId = first['mediaId'] as int;
      expect(first['isPrimary'], isTrue);
      expect(first['position'], 0);
      expect(first['sizeBytes'], lessThan(source.length));
      final storedBytes = await _sendBytes(
        client,
        base,
        'GET',
        '/api/admin/catalog/products/$productId/media/$mediaId',
        adminSession.token,
      );
      expect(storedBytes.statusCode, HttpStatus.ok);
      expect(storedBytes.contentType, 'image/jpeg');
      expect(storedBytes.bytes.length, lessThan(source.length));
      final storedImage = image.decodeImage(
        Uint8List.fromList(storedBytes.bytes),
      )!;
      expect(max(storedImage.width, storedImage.height), lessThanOrEqualTo(64));

      final uploadTwo = await _sendRaw(
        client,
        base,
        'POST',
        '/api/admin/catalog/products/$productId/media',
        adminSession.token,
        source,
        'image/jpeg',
      );
      expect(uploadTwo.statusCode, HttpStatus.created);
      final second = uploadTwo.body['media'] as Map;
      final secondId = second['mediaId'] as int;
      expect(second['isPrimary'], isFalse);
      expect(second['position'], 1);

      final moveStepOne = await _sendJson(
        client,
        base,
        'PUT',
        '/api/admin/catalog/products/$productId/media/$secondId',
        adminSession.token,
        {'position': 2, 'isPrimary': false},
      );
      expect(
        moveStepOne.statusCode,
        HttpStatus.ok,
        reason: '${moveStepOne.body}',
      );
      final moveStepTwo = await _sendJson(
        client,
        base,
        'PUT',
        '/api/admin/catalog/products/$productId/media/$mediaId',
        adminSession.token,
        {'position': 1, 'isPrimary': true},
      );
      expect(moveStepTwo.statusCode, HttpStatus.ok);
      final moveStepThree = await _sendJson(
        client,
        base,
        'PUT',
        '/api/admin/catalog/products/$productId/media/$secondId',
        adminSession.token,
        {'position': 0, 'isPrimary': false},
      );
      expect(moveStepThree.statusCode, HttpStatus.ok);
      final changedPrimary = await _sendJson(
        client,
        base,
        'PUT',
        '/api/admin/catalog/products/$productId/media/$secondId',
        adminSession.token,
        {'position': 0, 'isPrimary': true},
      );
      expect(changedPrimary.statusCode, HttpStatus.ok);
      expect((changedPrimary.body['media'] as Map)['isPrimary'], isTrue);
      final metadata = await _sendJson(
        client,
        base,
        'GET',
        '/api/admin/catalog/products/$productId/media',
        adminSession.token,
      );
      final listed = metadata.body['media'] as List;
      expect(listed, hasLength(2));
      expect(listed.map((item) => (item as Map)['position']), [0, 1]);
      expect(listed.map((item) => (item as Map)['mediaId']), [
        secondId,
        mediaId,
      ]);
      expect(
        listed.where((item) => (item as Map)['isPrimary'] == true),
        hasLength(1),
      );

      final invalidImage = await _sendRaw(
        client,
        base,
        'POST',
        '/api/admin/catalog/products/$productId/media',
        adminSession.token,
        const [1, 2, 3, 4],
        'image/jpeg',
      );
      expect(invalidImage.statusCode, HttpStatus.badRequest);
      final tooLarge = await _sendRaw(
        client,
        base,
        'POST',
        '/api/admin/catalog/products/$productId/media',
        adminSession.token,
        List<int>.filled(config.maxInputBytes + 1, 0),
        'image/jpeg',
      );
      expect(tooLarge.statusCode, HttpStatus.requestEntityTooLarge);

      final wrongLink = await _sendBytes(
        client,
        base,
        'GET',
        '/api/admin/catalog/products/$otherProductId/media/$mediaId',
        adminSession.token,
      );
      expect(wrongLink.statusCode, HttpStatus.notFound);
      final wrongUpdate = await _sendJson(
        client,
        base,
        'PUT',
        '/api/admin/catalog/products/$otherProductId/media/$mediaId',
        adminSession.token,
        {'position': 1, 'isPrimary': true},
      );
      expect(wrongUpdate.statusCode, HttpStatus.notFound);
      final wrongDelete = await _sendJson(
        client,
        base,
        'DELETE',
        '/api/admin/catalog/products/$otherProductId/media/$mediaId',
        adminSession.token,
      );
      expect(wrongDelete.statusCode, HttpStatus.notFound);
      final missingProductUpload = await _sendRaw(
        client,
        base,
        'POST',
        '/api/admin/catalog/products/999999/media',
        adminSession.token,
        source,
        'image/jpeg',
      );
      expect(missingProductUpload.statusCode, HttpStatus.notFound);

      final deniedList = await _sendJson(
        client,
        base,
        'GET',
        '/api/admin/catalog/products/$productId/media',
        limitedSession.token,
      );
      expect(deniedList.statusCode, HttpStatus.forbidden);
      final deniedUpload = await _sendRaw(
        client,
        base,
        'POST',
        '/api/admin/catalog/products/$productId/media',
        limitedSession.token,
        source,
        'image/jpeg',
      );
      expect(deniedUpload.statusCode, HttpStatus.forbidden);
      final deniedRead = await _sendBytes(
        client,
        base,
        'GET',
        '/api/admin/catalog/products/$productId/media/$mediaId',
        limitedSession.token,
      );
      expect(deniedRead.statusCode, HttpStatus.forbidden);
      final deniedUpdate = await _sendJson(
        client,
        base,
        'PUT',
        '/api/admin/catalog/products/$productId/media/$mediaId',
        limitedSession.token,
        {'position': 1, 'isPrimary': false},
      );
      expect(deniedUpdate.statusCode, HttpStatus.forbidden);
      final deniedDelete = await _sendJson(
        client,
        base,
        'DELETE',
        '/api/admin/catalog/products/$productId/media/$mediaId',
        limitedSession.token,
      );
      expect(deniedDelete.statusCode, HttpStatus.forbidden);

      final hiddenPublic = await _sendBytes(
        client,
        base,
        'GET',
        '/api/catalog/products/$productId/media/$mediaId',
      );
      expect(hiddenPublic.statusCode, HttpStatus.notFound);
      final visible = await _sendJson(
        client,
        base,
        'PATCH',
        '/api/admin/catalog/products/$productId/visibility',
        adminSession.token,
        {'isVisible': true},
      );
      expect(visible.statusCode, HttpStatus.ok);
      expect(visible.body, {'productId': productId, 'isVisible': true});
      final publicRead = await _sendBytes(
        client,
        base,
        'GET',
        '/api/catalog/products/$productId/media/$mediaId',
      );
      expect(publicRead.statusCode, HttpStatus.ok);
      expect(publicRead.contentType, 'image/jpeg');
      expect(publicRead.bytes, orderedEquals(storedBytes.bytes));

      final deletePrimary = await _sendJson(
        client,
        base,
        'DELETE',
        '/api/admin/catalog/products/$productId/media/$secondId',
        adminSession.token,
      );
      expect(deletePrimary.statusCode, HttpStatus.ok);
      final afterDelete = await _sendJson(
        client,
        base,
        'GET',
        '/api/admin/catalog/products/$productId/media',
        adminSession.token,
      );
      expect(afterDelete.body['media'], hasLength(1));
      expect((afterDelete.body['media'] as List).single['isPrimary'], isTrue);
      final deletedObject = await _sendBytes(
        client,
        base,
        'GET',
        '/api/admin/catalog/products/$productId/media/$secondId',
        adminSession.token,
      );
      expect(deletedObject.statusCode, HttpStatus.notFound);
    } finally {
      client?.close(force: true);
      await server?.close(force: true);
      await storage.close();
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

Uint8List _makeLargeJpeg() {
  final source = image.Image(width: 320, height: 240);
  for (var y = 0; y < source.height; y++) {
    for (var x = 0; x < source.width; x++) {
      final red = (x * 37 + y * 19 + x * y) % 256;
      final green = (x * 13 + y * 43 + x * y * 2) % 256;
      final blue = (x * 53 + y * 7 + x * y * 3) % 256;
      source.setPixelRgb(x, y, red, green, blue);
    }
  }
  return Uint8List.fromList(image.encodeJpg(source, quality: 100));
}

Future<_Response> _sendRaw(
  HttpClient client,
  Uri base,
  String method,
  String path,
  String token,
  List<int> bytes,
  String contentType,
) async {
  final request = await client.openUrl(method, base.resolve(path));
  if (token.isNotEmpty) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  request.headers.set(HttpHeaders.contentTypeHeader, contentType);
  request.add(bytes);
  final response = await request.close();
  final text = await response.transform(utf8.decoder).join();
  return _Response(
    response.statusCode,
    response.headers.contentType?.mimeType,
    text.isEmpty
        ? <String, Object?>{}
        : jsonDecode(text) as Map<String, Object?>,
    const [],
  );
}

Future<_Response> _sendJson(
  HttpClient client,
  Uri base,
  String method,
  String path,
  String token, [
  Map<String, Object?>? body,
]) async {
  final request = await client.openUrl(method, base.resolve(path));
  if (token.isNotEmpty) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final text = await response.transform(utf8.decoder).join();
  return _Response(
    response.statusCode,
    response.headers.contentType?.mimeType,
    text.isEmpty
        ? <String, Object?>{}
        : jsonDecode(text) as Map<String, Object?>,
    const [],
  );
}

Future<_Response> _sendBytes(
  HttpClient client,
  Uri base,
  String method,
  String path, [
  String token = '',
]) async {
  final request = await client.openUrl(method, base.resolve(path));
  if (token.isNotEmpty) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  final response = await request.close();
  final bytes = await response
      .fold<BytesBuilder>(
        BytesBuilder(copy: false),
        (builder, chunk) => builder..add(chunk),
      )
      .then((builder) => builder.takeBytes());
  final contentType = response.headers.contentType?.mimeType;
  return _Response(
    response.statusCode,
    contentType,
    contentType == 'application/json' && bytes.isNotEmpty
        ? jsonDecode(utf8.decode(bytes)) as Map<String, Object?>
        : <String, Object?>{},
    bytes,
  );
}

String _required(Map<String, String> environment, String name) {
  final value = environment[name]?.trim();
  if (value == null || value.isEmpty) throw FormatException('$name required.');
  return value;
}

_Settings _settings(Map<String, String> environment) => _Settings(
  _required(environment, 'PGHOST'),
  int.parse(environment['PGPORT'] ?? '5432'),
  _required(environment, 'PGDATABASE'),
  _required(environment, 'PGUSER'),
  _required(environment, 'PGPASSWORD'),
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
  const _Response(this.statusCode, this.contentType, this.body, this.bytes);
  final int statusCode;
  final String? contentType;
  final Map<String, Object?> body;
  final List<int> bytes;
}

final class _NoOtpDelivery implements OtpTransport {
  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {}
}
