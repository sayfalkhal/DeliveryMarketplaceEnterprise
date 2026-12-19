import 'package:redis/redis.dart';

/// Opens a Redis connection using the supplied host and port.
Future<Command> openRedisConnection({required String host, int port = 6379}) {
  return RedisConnection().connect(host, port);
}

/// Closes the Redis connection associated with [command].
Future<void> closeRedisConnection(Command command) async {
  await command.get_connection().close();
}
