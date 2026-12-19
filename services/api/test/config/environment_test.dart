import 'package:delivery_marketplace_api/config/environment.dart';
import 'package:test/test.dart';

void main() {
  group('RuntimeConfig.fromEnvironment', () {
    for (final appEnv in ['dev', 'test', 'prod']) {
      test('accepts APP_ENV=$appEnv', () {
        final config = RuntimeConfig.fromEnvironment({
          'APP_ENV': appEnv,
          'API_PORT': '8080',
        });

        expect(config.appEnv, appEnv);
        expect(config.apiPort, 8080);
      });
    }

    test('rejects a missing APP_ENV without echoing configuration values', () {
      expect(
        () => RuntimeConfig.fromEnvironment({'API_PORT': '8080'}),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects an unsupported APP_ENV without echoing its value', () {
      expect(
        () => RuntimeConfig.fromEnvironment({
          'APP_ENV': 'production-secret',
          'API_PORT': '8080',
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects a missing API_PORT', () {
      expect(
        () => RuntimeConfig.fromEnvironment({'APP_ENV': 'test'}),
        throwsA(isA<FormatException>()),
      );
    });

    for (final apiPort in ['not-a-port', '0', '65536']) {
      test('rejects invalid API_PORT=$apiPort', () {
        expect(
          () => RuntimeConfig.fromEnvironment({
            'APP_ENV': 'test',
            'API_PORT': apiPort,
          }),
          throwsA(isA<FormatException>()),
        );
      });
    }

    test('CLI --port overrides API_PORT', () {
      final config = RuntimeConfig.fromEnvironment(
        {'APP_ENV': 'test', 'API_PORT': '8080'},
        args: ['--port=9090'],
      );

      expect(config.apiPort, 9090);
    });

    test('CLI --port can supply API_PORT when it is missing', () {
      final config = RuntimeConfig.fromEnvironment(
        {'APP_ENV': 'test'},
        args: ['--port=9090'],
      );

      expect(config.apiPort, 9090);
    });

    test('rejects a malformed CLI override', () {
      expect(
        () => RuntimeConfig.fromEnvironment(
          {'APP_ENV': 'test', 'API_PORT': '8080'},
          args: ['--port=invalid-secret'],
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
