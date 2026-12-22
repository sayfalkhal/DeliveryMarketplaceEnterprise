import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/health/server.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer server;
  late HttpClient client;

  setUp(() async {
    server = await startServer(
      port: 0,
      address: InternetAddress.loopbackIPv4,
      allowInsecureHttpForTests: true,
    );
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
  });

  test('GET /health returns the service health response', () async {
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
  });

  test('unknown paths return 404', () async {
    final request = await client.get(
      server.address.address,
      server.port,
      '/unknown',
    );
    final response = await request.close();

    expect(response.statusCode, HttpStatus.notFound);
    await response.drain<void>();
  });
}
