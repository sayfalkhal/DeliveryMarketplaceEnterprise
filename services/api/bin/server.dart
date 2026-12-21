import 'dart:io';

import 'package:delivery_marketplace_api/config/environment.dart';
import 'package:delivery_marketplace_api/health/server.dart';
import 'package:delivery_marketplace_api/http/api_server_tls_config.dart';

Future<void> main(List<String> args) async {
  final config = RuntimeConfig.fromEnvironment(
    Platform.environment,
    args: args,
  );
  final tlsConfig = ApiServerTlsConfig.fromEnvironment(Platform.environment);
  final server = await startServer(port: config.apiPort, tlsConfig: tlsConfig);

  stdout.writeln(
    'Health service listening on ${server.address.address}:${server.port}',
  );
}
