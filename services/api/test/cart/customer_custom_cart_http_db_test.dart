import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/cart/customer_cart_repository.dart';
import 'package:delivery_marketplace_api/cart/customer_custom_cart_image_repository.dart';
import 'package:delivery_marketplace_api/cart/customer_custom_cart_image_service.dart';
import 'package:delivery_marketplace_api/cart/customer_custom_cart_service.dart';
import 'package:delivery_marketplace_api/catalog/product_media/product_media_config.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/cart/customer_custom_cart_routes.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/storage/object_storage.dart';
import 'package:image/image.dart' as image;
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _bucket = 'delivery-t020-test';
final _png = Uint8List.fromList(
  image.encodePng(image.Image(width: 2, height: 2)),
);

void main() {
  test('custom cart lines and owner-only S3 image HTTP flow', () async {
    final settings = _settings(Platform.environment);
    final bucket = _required(Platform.environment, 'S3_BUCKET');
    if (bucket != _bucket) {
      throw const FormatException('Use the dedicated T020 S3Mock test bucket.');
    }
    final storage = ObjectStorageClient(
      endpoint: Uri.parse(_required(Platform.environment, 'S3_ENDPOINT')),
      accessKeyId: _required(Platform.environment, 'S3_ACCESS_KEY_ID'),
      secretAccessKey: _required(Platform.environment, 'S3_SECRET_ACCESS_KEY'),
      region: Platform.environment['S3_REGION'] ?? 'us-east-1',
      usePathStyle: Platform.environment['S3_USE_PATH_STYLE'] != 'false',
    );
    final config = ProductMediaConfig.fromEnvironment({
      ...Platform.environment,
      'PRODUCT_MEDIA_MAX_INPUT_BYTES': '524288',
      'PRODUCT_MEDIA_ALLOWED_MIME_TYPES': 'image/jpeg,image/png,image/webp',
      'PRODUCT_MEDIA_MAX_DIMENSION': '64',
      'PRODUCT_MEDIA_JPEG_QUALITY': '45',
      'PRODUCT_MEDIA_WEBP_QUALITY': '45',
      'PRODUCT_MEDIA_PNG_COMPRESSION_LEVEL': '9',
    });
    final connection = await _connect(settings);
    HttpServer? server;
    HttpClient? client;
    final schema =
        't056_custom_cart_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );
      final accounts = AccountRepository(connection);
      final owner = await accounts.createAccount(
        roleKey: 'customer',
        status: 't056-customer-active',
      );
      final other = await accounts.createAccount(
        roleKey: 'customer',
        status: 't056-customer-active',
      );
      final accountCountBefore = await _count(connection, 'accounts');
      final storeCountBefore = await _count(connection, 'stores');

      final cartRepository = CustomerCartRepository(connection);
      final imageService = CustomerCustomCartImageService(
        repository: CustomerCustomCartImageRepository(connection),
        objectStorage: storage,
        bucket: bucket,
        config: config,
      );
      final routes = CustomerCustomCartRoutes(
        customCart: CustomerCustomCartService(repository: cartRepository),
        images: imageService,
      );
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        final token = request.headers.value(HttpHeaders.authorizationHeader);
        final isOther = token == 'Bearer fixture-other';
        final isEmployee = token == 'Bearer fixture-employee';
        unawaited(
          routes.handle(
            request,
            claims: SessionClaims(
              sessionId: 1,
              accountId: isOther ? other.accountId : owner.accountId,
              deviceId: null,
              expiresAt: DateTime.utc(2030),
              principalKind: isEmployee
                  ? SessionPrincipalKind.employee
                  : SessionPrincipalKind.customer,
            ),
          ),
        );
      });
      client = HttpClient();
      final base = Uri(
        scheme: 'http',
        host: server.address.address,
        port: server.port,
      );

      expect((await cartRepository.read(owner.accountId)).version, 0);

      final upload = await _sendBytes(
        client,
        base,
        '/api/customer/cart/custom-item-images',
        _png,
        'image/png',
      );
      expect(upload.statusCode, HttpStatus.created);
      final imageId = upload.body['imageId'] as String;
      expect(imageId, matches(RegExp(r'^[0-9a-f]{32}$')));

      final fetched = await _sendRaw(
        client,
        base,
        'GET',
        '/api/customer/cart/custom-item-images/$imageId',
      );
      expect(fetched.statusCode, HttpStatus.ok);
      expect(fetched.contentType, 'image/png');
      expect(fetched.cacheControl, contains('no-store'));
      expect(fetched.bytes, isNotEmpty);

      final wrongOwnerImage = await _sendRaw(
        client,
        base,
        'GET',
        '/api/customer/cart/custom-item-images/$imageId',
        token: 'fixture-other',
      );
      expect(wrongOwnerImage.statusCode, HttpStatus.notFound);
      final employeeImage = await _sendRaw(
        client,
        base,
        'GET',
        '/api/customer/cart/custom-item-images/$imageId',
        token: 'fixture-employee',
      );
      expect(employeeImage.statusCode, HttpStatus.unauthorized);
      final otherCannotAttach = await _sendJson(
        client,
        base,
        'POST',
        '/api/customer/cart/custom-lines',
        token: 'fixture-other',
        body: {
          'expectedVersion': 0,
          'sourceStoreName': 'Requested shop',
          'imageId': imageId,
          'quantity': 1,
          'customerNote': '',
        },
      );
      expect(otherCannotAttach.statusCode, HttpStatus.notFound);

      final textLine = await _sendJson(
        client,
        base,
        'POST',
        '/api/customer/cart/custom-lines',
        body: {
          'expectedVersion': 0,
          'sourceStoreName': 'Outside shop',
          'description': 'Fresh bread',
          'quantity': 2,
          'customerNote': 'Please call first',
        },
      );
      expect(textLine.statusCode, HttpStatus.ok);
      final textCart = textLine.body;
      expect(textCart['version'], 1);
      final textLines = textCart['customLines'] as List<dynamic>;
      expect(textLines, hasLength(1));
      final text = textLines.single as Map<String, dynamic>;
      expect(text['sourceStoreName'], 'Outside shop');
      expect(text['description'], 'Fresh bread');
      expect(text['quantity'], 2);
      expect(text['customerNote'], 'Please call first');
      expect(text['pricingStatus'], 'unknown');
      expect(text.keys, isNot(contains('price')));
      expect(text.keys, isNot(contains('amount')));

      final imageLine = await _sendJson(
        client,
        base,
        'POST',
        '/api/customer/cart/custom-lines',
        body: {
          'expectedVersion': 1,
          'sourceStoreName': 'Image shop',
          'imageId': imageId,
          'quantity': 1,
          'customerNote': '',
        },
      );
      expect(imageLine.statusCode, HttpStatus.ok);
      final cart = imageLine.body;
      expect(cart['version'], 2);
      final lines = cart['customLines'] as List<dynamic>;
      expect(lines, hasLength(2));
      final imageLineJson = lines.last as Map<String, dynamic>;
      expect(imageLineJson['imageId'], imageId);
      expect(imageLineJson['sourceStoreName'], 'Image shop');
      expect(imageLineJson['pricingStatus'], 'unknown');

      final updatedImageLine = await _sendJson(
        client,
        base,
        'PATCH',
        '/api/customer/cart/custom-lines/${imageLineJson['customLineId']}',
        body: {
          'expectedVersion': 2,
          'sourceStoreName': 'Image shop updated',
          'imageId': imageId,
          'quantity': 3,
          'customerNote': 'Handle gently',
        },
      );
      expect(updatedImageLine.statusCode, HttpStatus.ok);
      expect(updatedImageLine.body['version'], 3);
      final updatedImageJson =
          (updatedImageLine.body['customLines'] as List<dynamic>).last
              as Map<String, dynamic>;
      expect(updatedImageJson['sourceStoreName'], 'Image shop updated');
      expect(updatedImageJson['quantity'], 3);
      expect(updatedImageJson['customerNote'], 'Handle gently');

      final conflict = await _sendJson(
        client,
        base,
        'POST',
        '/api/customer/cart/custom-lines',
        body: {
          'expectedVersion': 1,
          'sourceStoreName': 'Stale request',
          'description': 'stale',
          'quantity': 1,
          'customerNote': '',
        },
      );
      expect(conflict.statusCode, HttpStatus.conflict);

      final invalidImage = await _sendBytes(
        client,
        base,
        '/api/customer/cart/custom-item-images',
        Uint8List.fromList([1, 2, 3, 4]),
        'image/png',
      );
      expect(invalidImage.statusCode, HttpStatus.badRequest);
      final wrongMime = await _sendBytes(
        client,
        base,
        '/api/customer/cart/custom-item-images',
        _png,
        'application/octet-stream',
      );
      expect(wrongMime.statusCode, HttpStatus.unsupportedMediaType);
      final oversized = await _sendBytes(
        client,
        base,
        '/api/customer/cart/custom-item-images',
        Uint8List(524289),
        'image/png',
      );
      expect(oversized.statusCode, HttpStatus.requestEntityTooLarge);

      final afterInvalidUploads = await _count(
        connection,
        'customer_cart_custom_item_images',
      );
      expect(afterInvalidUploads, 1);
      expect(await _count(connection, 'accounts'), accountCountBefore);
      expect(await _count(connection, 'stores'), storeCountBefore);

      final ownerCart = await cartRepository.read(owner.accountId);
      final firstCustomLine = ownerCart.customLines.first;
      final removed = await _sendRaw(
        client,
        base,
        'DELETE',
        '/api/customer/cart/custom-lines/${firstCustomLine.customLineId}?expectedVersion=${ownerCart.version}',
        body: const {},
      );
      expect(removed.statusCode, HttpStatus.ok);
      final removedJson =
          jsonDecode(utf8.decode(removed.bytes)) as Map<String, dynamic>;
      expect(removedJson['customLines'], hasLength(1));
      expect(removedJson['version'], ownerCart.version + 1);
    } finally {
      client?.close(force: true);
      if (server != null) await server.close(force: true);
      if (schemaCreated) {
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      }
      await closePostgresConnection(connection);
      await storage.close();
    }
  });
}

Future<_RawResult> _sendRaw(
  HttpClient client,
  Uri base,
  String method,
  String path, {
  String? token = 'fixture-customer',
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(method, base.resolve(path));
  if (token != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final bytes = await response
      .fold<BytesBuilder>(
        BytesBuilder(copy: false),
        (builder, chunk) => builder..add(chunk),
      )
      .then((builder) => builder.takeBytes());
  return _RawResult(
    response.statusCode,
    response.headers.contentType?.mimeType,
    response.headers.value(HttpHeaders.cacheControlHeader),
    bytes,
  );
}

Future<_RawResult> _sendBytes(
  HttpClient client,
  Uri base,
  String path,
  List<int> bytes,
  String contentType,
) async {
  final request = await client.postUrl(base.resolve(path));
  request.headers.set(
    HttpHeaders.authorizationHeader,
    'Bearer fixture-customer',
  );
  request.headers.set(HttpHeaders.contentTypeHeader, contentType);
  request.add(bytes);
  final response = await request.close();
  final responseBytes = await response
      .fold<BytesBuilder>(
        BytesBuilder(copy: false),
        (builder, chunk) => builder..add(chunk),
      )
      .then((builder) => builder.takeBytes());
  final decoded =
      response.headers.contentType?.mimeType == 'application/json' &&
          responseBytes.isNotEmpty
      ? jsonDecode(utf8.decode(responseBytes)) as Map<String, dynamic>
      : <String, dynamic>{};
  return _RawResult(
    response.statusCode,
    response.headers.contentType?.mimeType,
    response.headers.value(HttpHeaders.cacheControlHeader),
    responseBytes,
    decoded,
  );
}

Future<_RawResult> _sendJson(
  HttpClient client,
  Uri base,
  String method,
  String path, {
  String? token = 'fixture-customer',
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(method, base.resolve(path));
  if (token != null)
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final responseText = await response.transform(utf8.decoder).join();
  final decoded = responseText.isEmpty
      ? <String, dynamic>{}
      : jsonDecode(responseText) as Map<String, dynamic>;
  return _RawResult(
    response.statusCode,
    response.headers.contentType?.mimeType,
    response.headers.value(HttpHeaders.cacheControlHeader),
    utf8.encode(responseText),
    decoded,
  );
}

Future<int> _count(Connection connection, String table) async {
  final rows = await connection.execute('SELECT count(*) FROM "$table"');
  return (rows.single[0] as int);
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

final class _RawResult {
  const _RawResult(
    this.statusCode,
    this.contentType,
    this.cacheControl,
    this.bytes, [
    this.body = const {},
  ]);
  final int statusCode;
  final String? contentType;
  final String? cacheControl;
  final List<int> bytes;
  final Map<String, dynamic> body;
}
