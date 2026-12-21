import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/http/api_server_tls_config.dart';

Future<HttpServer> startServer({
  int port = 8080,
  InternetAddress? address,
  ApiServerTlsConfig? tlsConfig,
  bool allowInsecureHttpForTests = false,
}) async {
  final bindAddress = address ?? InternetAddress.anyIPv4;
  final HttpServer server;
  if (tlsConfig != null) {
    final context = tlsConfig.createSecurityContext();
    server = await HttpServer.bindSecure(
      bindAddress,
      port,
      context,
      supportedProtocols: const ['http/1.1'],
    );
  } else {
    if (!allowInsecureHttpForTests ||
        !bindAddress.isLoopback ||
        Platform.environment['APP_ENV'] == 'prod') {
      throw const StateError(
        'Health service TLS configuration is required; HTTP is limited to isolated loopback tests.',
      );
    }
    server = await HttpServer.bind(bindAddress, port);
  }
  server.listen((request) {
    unawaited(_respond(request));
  });
  return server;
}

Future<void> _respond(HttpRequest request) async {
  final response = request.response;
  if (request.method == 'GET' && request.uri.path == '/ws') {
    try {
      final webSocket = await WebSocketTransformer.upgrade(request);
      webSocket.listen((_) {}, onError: (_) {});
    } catch (_) {
      try {
        response.statusCode = HttpStatus.badRequest;
        await response.close();
      } catch (_) {
        // The failed upgrade may already have closed the response.
      }
    }
    return;
  }

  if (request.method == 'GET' && request.uri.path == '/health') {
    response.statusCode = HttpStatus.ok;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode({'status': 'ok'}));
  } else {
    response.statusCode = HttpStatus.notFound;
  }
  await response.close();
}
