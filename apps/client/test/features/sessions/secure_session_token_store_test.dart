import 'dart:convert';

import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/sessions/secure_session_token_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final platformValues = <String, String>{};
  final calls = <MethodCall>[];

  setUp(() {
    platformValues.clear();
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          final arguments = call.arguments as Map<dynamic, dynamic>;
          final key = arguments['key'] as String;
          switch (call.method) {
            case 'write':
              platformValues[key] = arguments['value'] as String;
              return null;
            case 'read':
              return platformValues[key];
            case 'delete':
              platformValues.remove(key);
              return null;
            default:
              throw MissingPluginException('Unexpected storage operation.');
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'persists and clears the complete session through secure storage',
    () async {
      final store = SecureSessionTokenStore();
      final session = StoredSessionToken(
        token: 'fixture-bearer-token',
        sessionId: 81,
        expiresAt: DateTime.utc(2030, 2, 3, 4, 5, 6),
        principalKind: SessionPrincipalKind.employee,
      );

      await store.write(session);
      final persisted = await store.read();

      expect(persisted, isNotNull);
      expect(persisted!.token, session.token);
      expect(persisted.sessionId, session.sessionId);
      expect(persisted.expiresAt, session.expiresAt);
      expect(persisted.principalKind, SessionPrincipalKind.employee);
      expect(calls.map((call) => call.method), ['write', 'read']);
      expect(jsonDecode(platformValues.values.single), {
        'token': 'fixture-bearer-token',
        'sessionId': 81,
        'expiresAt': '2030-02-03T04:05:06.000Z',
        'principalKind': 'employee',
      });

      await store.clear();

      expect(await store.read(), isNull);
      expect(platformValues, isEmpty);
      expect(calls.map((call) => call.method), [
        'write',
        'read',
        'delete',
        'read',
      ]);
    },
  );

  test('ignores malformed session records from storage', () async {
    final store = SecureSessionTokenStore();
    platformValues['delivery_marketplace.session.v1'] = '{"token":"fixture"';

    expect(await store.read(), isNull);

    platformValues['delivery_marketplace.session.v1'] = jsonEncode({
      'token': 'fixture-bearer-token',
      'sessionId': 81,
      'expiresAt': 'not-a-time',
      'principalKind': 'customer',
    });

    expect(await store.read(), isNull);
  });
}
