import 'package:delivery_marketplace_client/config/environment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EnvironmentConfig', () {
    for (final environment in ['dev', 'test', 'prod']) {
      test('accepts $environment', () {
        final config = EnvironmentConfig.fromMap({
          EnvironmentConfig.appEnvKey: environment,
          EnvironmentConfig.apiBaseUrlKey: 'https://api.example.test/v1',
        });

        expect(config.appEnv, environment);
        expect(config.apiBaseUrl, Uri.parse('https://api.example.test/v1'));
      });
    }

    test('uses safe local defaults for compile-time values', () {
      final config = EnvironmentConfig.current;

      expect(config.appEnv, EnvironmentConfig.defaultAppEnv);
      expect(config.apiBaseUrl.toString(), EnvironmentConfig.defaultApiBaseUrl);
    });

    test('rejects a missing APP_ENV', () {
      expect(
        () => EnvironmentConfig.fromMap({
          EnvironmentConfig.apiBaseUrlKey: 'http://localhost:8080',
        }),
        throwsFormatException,
      );
    });

    test('rejects a missing API_BASE_URL', () {
      expect(
        () => EnvironmentConfig.fromMap({EnvironmentConfig.appEnvKey: 'dev'}),
        throwsFormatException,
      );
    });

    test('rejects an unsupported APP_ENV value', () {
      expect(
        () =>
            EnvironmentConfig.fromMap({EnvironmentConfig.appEnvKey: 'staging'}),
        throwsFormatException,
      );
    });

    test('rejects an invalid API_BASE_URL', () {
      expect(
        () => EnvironmentConfig.fromMap({
          EnvironmentConfig.apiBaseUrlKey: 'not-a-url',
        }),
        throwsFormatException,
      );
    });

    test('rejects an HTTP API_BASE_URL in production', () {
      expect(
        () => EnvironmentConfig.fromMap({
          EnvironmentConfig.appEnvKey: 'prod',
          EnvironmentConfig.apiBaseUrlKey: 'http://api.example.test',
        }),
        throwsFormatException,
      );
    });

    test('accepts an HTTPS API_BASE_URL in production', () {
      final config = EnvironmentConfig.fromMap({
        EnvironmentConfig.appEnvKey: 'prod',
        EnvironmentConfig.apiBaseUrlKey: 'https://api.example.test',
      });

      expect(config.apiBaseUrl, Uri.parse('https://api.example.test'));
    });
  });
}
