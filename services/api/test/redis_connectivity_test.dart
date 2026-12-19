import 'dart:io';
import 'dart:math';

import 'package:delivery_marketplace_api/cache/redis_client.dart';
import 'package:redis/redis.dart';
import 'package:test/test.dart';

void main() {
  test('Redis supports ping and a temporary expiring key', () async {
    final environment = Platform.environment;
    final host = environment['REDIS_HOST']?.trim();
    if (host == null || host.isEmpty) {
      throw StateError('Required environment variable REDIS_HOST is missing.');
    }

    final port = _redisPort(environment);
    final Command command;
    try {
      command = await openRedisConnection(host: host, port: port);
    } catch (_) {
      throw StateError(
        'Redis connection failed; check REDIS_HOST and REDIS_PORT.',
      );
    }

    final randomPart = Random.secure().nextInt(1 << 32).toRadixString(16);
    final key =
        't016:connectivity:${pid}_${DateTime.now().microsecondsSinceEpoch}_$randomPart';
    const value = 'redis-connectivity-fixture';

    try {
      final ping = await command.send_object(['PING']);
      expect(ping.toString().toUpperCase(), 'PONG');

      final setResult = await command.send_object([
        'SET',
        key,
        value,
        'EX',
        '60',
      ]);
      expect(setResult.toString().toUpperCase(), 'OK');
      expect((await command.get(key)).toString(), value);

      final ttl = int.tryParse(
        (await command.send_object(['TTL', key])).toString(),
      );
      expect(ttl, isNotNull);
      expect(ttl, greaterThan(0));
    } finally {
      try {
        await command.send_object(['DEL', key]);
      } finally {
        await closeRedisConnection(command);
      }
    }
  });
}

int _redisPort(Map<String, String> environment) {
  final rawPort = environment['REDIS_PORT'];
  if (rawPort == null) return 6379;

  final port = int.tryParse(rawPort);
  if (port == null || port < 1 || port > 65535) {
    throw const FormatException(
      'REDIS_PORT must be an integer from 1 to 65535.',
    );
  }
  return port;
}
