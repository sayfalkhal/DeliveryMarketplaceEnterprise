import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<HttpServer> startServer({
  int port = 8080,
  InternetAddress? address,
}) async {
  final server = await HttpServer.bind(
    address ?? InternetAddress.anyIPv4,
    port,
  );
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
