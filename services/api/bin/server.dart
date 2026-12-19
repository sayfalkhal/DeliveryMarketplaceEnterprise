import 'dart:io';

import 'package:delivery_marketplace_api/config/environment.dart';
import 'package:delivery_marketplace_api/health/server.dart';

Future<void> main(List<String> args) async {
  final config = RuntimeConfig.fromEnvironment(
    Platform.environment,
    args: args,
  );
  final server = await startServer(port: config.apiPort);

  stdout.writeln(
    'Health service listening on ${server.address.address}:${server.port}',
  );
}
