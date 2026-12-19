import 'dart:io';

import 'package:delivery_marketplace_api/health/server.dart';

Future<void> main(List<String> args) async {
  final port = _portFromArgs(args);
  final server = await startServer(port: port);

  stdout.writeln(
    'Health service listening on ${server.address.address}:${server.port}',
  );
}

int _portFromArgs(List<String> args) {
  const prefix = '--port=';
  if (args.length > 1 || (args.isNotEmpty && !args.single.startsWith(prefix))) {
    throw const FormatException('Expected zero or one --port=<port> argument.');
  }
  if (args.isEmpty) return 8080;

  final port = int.tryParse(args.single.substring(prefix.length));
  if (port == null || port < 0 || port > 65535) {
    throw const FormatException('Port must be an integer between 0 and 65535.');
  }
  return port;
}
