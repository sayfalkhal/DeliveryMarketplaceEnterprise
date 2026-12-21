import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:delivery_marketplace_api/cache/redis_client.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/health/server.dart';
import 'package:delivery_marketplace_api/storage/object_storage.dart';
import 'package:postgres/postgres.dart';
import 'package:redis/redis.dart';
import 'package:test/test.dart';

const _s3TestBucket = 'delivery-t020-test';

void main() {
  late HttpServer server;

  group('HTTP service', () {
    setUp(() async {
      server = await startServer(
        port: 0,
        address: InternetAddress.loopbackIPv4,
        allowInsecureHttpForTests: true,
      );
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test('GET /health returns HTTP 200 and JSON status', () async {
      final client = HttpClient();
      try {
        final request = await client.get(
          server.address.address,
          server.port,
          '/health',
        );
        final response = await request.close();
        final body = await utf8.decoder.bind(response).join();

        expect(response.statusCode, HttpStatus.ok);
        expect(response.headers.contentType?.mimeType, 'application/json');
        expect(jsonDecode(body), {'status': 'ok'});
      } catch (_) {
        throw StateError('HTTP GET /health check failed.');
      } finally {
        client.close(force: true);
      }
    });

    test('WebSocket /ws opens and closes without application events', () async {
      WebSocket? webSocket;
      try {
        webSocket = await WebSocket.connect(
          'ws://${server.address.address}:${server.port}/ws',
        );
        expect(webSocket.readyState, WebSocket.open);
        final closeHandshake = Completer<void>();
        webSocket.listen(
          (_) {},
          onDone: () {
            if (!closeHandshake.isCompleted) closeHandshake.complete();
          },
          onError: (Object error) {
            if (!closeHandshake.isCompleted) {
              closeHandshake.completeError(error);
            }
          },
        );
        await webSocket.close();
        await closeHandshake.future.timeout(const Duration(seconds: 5));
        expect(webSocket.readyState, WebSocket.closed);
        webSocket = null;
      } catch (_) {
        throw StateError('WebSocket /ws open/close check failed.');
      } finally {
        if (webSocket != null) await webSocket.close();
      }
    });
  });

  test('PostgreSQL returns one row for SELECT 1', () async {
    final settings = _postgresSettings(Platform.environment);
    Connection? connection;
    String? failure;

    try {
      connection = await openPostgresConnection(
        host: settings.host,
        port: settings.port,
        database: settings.database,
        username: settings.username,
        password: settings.password,
        sslMode: settings.sslMode,
      );
      final result = await connection.execute('SELECT 1');
      expect(result.length, 1);
      expect(result.first[0], 1);
    } catch (_) {
      failure = 'PostgreSQL SELECT 1 check failed.';
    } finally {
      if (connection != null) {
        try {
          await closePostgresConnection(connection);
        } catch (_) {
          failure ??= 'PostgreSQL connection cleanup failed.';
        }
      }
    }

    if (failure != null) throw StateError(failure);
  });

  test('Redis responds to PING', () async {
    final environment = Platform.environment;
    final host = _requiredSetting(environment, 'REDIS_HOST');
    final port = _port(environment, 'REDIS_PORT', defaultPort: 6379);
    Command? command;
    String? failure;

    try {
      command = await openRedisConnection(host: host, port: port);
      final response = await command.send_object(['PING']);
      expect(response.toString().toUpperCase(), 'PONG');
    } catch (_) {
      failure = 'Redis PING check failed.';
    } finally {
      if (command != null) {
        try {
          await closeRedisConnection(command);
        } catch (_) {
          failure ??= 'Redis connection cleanup failed.';
        }
      }
    }

    if (failure != null) throw StateError(failure);
  });

  test('S3-compatible storage round-trips synthetic bytes', () async {
    final settings = _storageSettings(Platform.environment);
    ObjectStorageClient? storage;
    String? objectKey;
    String? failure;

    try {
      storage = ObjectStorageClient(
        endpoint: settings.endpoint,
        accessKeyId: settings.accessKeyId,
        secretAccessKey: settings.secretAccessKey,
        region: settings.region,
        usePathStyle: settings.usePathStyle,
      );
      final randomPart = Random.secure().nextInt(1 << 32).toRadixString(16);
      objectKey =
          't020/foundation/${pid}_${DateTime.now().microsecondsSinceEpoch}_$randomPart.bin';
      final payload = Uint8List.fromList([0, 20, 255, 83, 3, 0, 7, 192]);
      await storage.uploadBytes(
        bucket: settings.bucket,
        key: objectKey,
        bytes: payload,
        contentType: 'application/octet-stream',
      );
      final downloaded = await storage.getObjectBytes(
        bucket: settings.bucket,
        key: objectKey,
      );
      expect(downloaded, orderedEquals(payload));
    } catch (_) {
      failure = 'S3 byte round-trip check failed.';
    } finally {
      if (storage != null) {
        if (objectKey != null) {
          try {
            await storage.deleteObject(bucket: settings.bucket, key: objectKey);
          } catch (_) {
            failure ??= 'S3 object cleanup failed.';
          }
        }
        try {
          await storage.close();
        } catch (_) {
          failure ??= 'S3 client cleanup failed.';
        }
      }
    }

    if (failure != null) throw StateError(failure);
  });
}

_PostgresSettings _postgresSettings(Map<String, String> environment) {
  final sslMode = switch (environment['PGSSLMODE'] ?? 'require') {
    'disable' => SslMode.disable,
    'require' => SslMode.require,
    _ => throw const FormatException('PGSSLMODE must be require or disable.'),
  };

  return _PostgresSettings(
    host: _requiredSetting(environment, 'PGHOST'),
    port: _port(environment, 'PGPORT', defaultPort: 5432),
    database: _requiredSetting(environment, 'PGDATABASE'),
    username: _requiredSetting(environment, 'PGUSER'),
    password: _requiredSetting(environment, 'PGPASSWORD', trim: false),
    sslMode: sslMode,
  );
}

_StorageSettings _storageSettings(Map<String, String> environment) {
  final endpointText = _requiredSetting(environment, 'S3_ENDPOINT');
  final endpoint = Uri.tryParse(endpointText);
  if (endpoint == null ||
      !{'http', 'https'}.contains(endpoint.scheme) ||
      endpoint.host.isEmpty ||
      endpoint.userInfo.isNotEmpty) {
    throw const FormatException('S3_ENDPOINT must be a valid HTTP(S) URL.');
  }

  final bucket = _requiredSetting(environment, 'S3_BUCKET');
  if (bucket != _s3TestBucket) {
    throw const FormatException(
      'S3_BUCKET must name the dedicated T020 test bucket.',
    );
  }

  final rawRegion = environment['S3_REGION'];
  final region = rawRegion == null ? 'us-east-1' : rawRegion.trim();
  if (region.isEmpty) {
    throw const FormatException('S3_REGION must not be empty.');
  }

  final usePathStyle = switch (environment['S3_USE_PATH_STYLE']) {
    null || 'true' => true,
    'false' => false,
    _ => throw const FormatException(
      'S3_USE_PATH_STYLE must be true or false.',
    ),
  };

  return _StorageSettings(
    endpoint: endpoint,
    accessKeyId: _requiredSetting(environment, 'S3_ACCESS_KEY_ID'),
    secretAccessKey: _requiredSetting(
      environment,
      'S3_SECRET_ACCESS_KEY',
      trim: false,
    ),
    bucket: bucket,
    region: region,
    usePathStyle: usePathStyle,
  );
}

String _requiredSetting(
  Map<String, String> environment,
  String name, {
  bool trim = true,
}) {
  final rawValue = environment[name];
  final value = trim ? rawValue?.trim() : rawValue;
  if (value == null || value.isEmpty) {
    throw FormatException('Required environment variable $name is missing.');
  }
  return value;
}

int _port(
  Map<String, String> environment,
  String name, {
  required int defaultPort,
}) {
  final rawPort = environment[name];
  if (rawPort == null) return defaultPort;

  final port = int.tryParse(rawPort);
  if (port == null || port < 1 || port > 65535) {
    throw FormatException('$name must be an integer from 1 to 65535.');
  }
  return port;
}

class _PostgresSettings {
  const _PostgresSettings({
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

class _StorageSettings {
  const _StorageSettings({
    required this.endpoint,
    required this.accessKeyId,
    required this.secretAccessKey,
    required this.bucket,
    required this.region,
    required this.usePathStyle,
  });

  final Uri endpoint;
  final String accessKeyId;
  final String secretAccessKey;
  final String bucket;
  final String region;
  final bool usePathStyle;
}
