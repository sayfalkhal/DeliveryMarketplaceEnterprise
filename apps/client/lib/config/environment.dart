class EnvironmentConfig {
  static const appEnvKey = 'APP_ENV';
  static const apiBaseUrlKey = 'API_BASE_URL';
  static const defaultAppEnv = 'dev';
  static const defaultApiBaseUrl = 'http://localhost:8080';

  static const _compileTimeAppEnv = String.fromEnvironment(
    appEnvKey,
    defaultValue: defaultAppEnv,
  );
  static const _compileTimeApiBaseUrl = String.fromEnvironment(
    apiBaseUrlKey,
    defaultValue: defaultApiBaseUrl,
  );

  static final current = EnvironmentConfig.fromMap({
    appEnvKey: _compileTimeAppEnv,
    apiBaseUrlKey: _compileTimeApiBaseUrl,
  });

  final String appEnv;
  final Uri apiBaseUrl;

  const EnvironmentConfig._({required this.appEnv, required this.apiBaseUrl});

  factory EnvironmentConfig.fromMap(Map<String, String> values) {
    final appEnv = values[appEnvKey];
    if (appEnv == null) {
      throw const FormatException('APP_ENV is required.');
    }
    if (!const {'dev', 'test', 'prod'}.contains(appEnv)) {
      throw const FormatException('APP_ENV must be dev, test, or prod.');
    }

    final rawApiBaseUrl = values[apiBaseUrlKey];
    if (rawApiBaseUrl == null) {
      throw const FormatException('API_BASE_URL is required.');
    }
    final apiBaseUrl = Uri.tryParse(rawApiBaseUrl);
    if (apiBaseUrl == null ||
        !apiBaseUrl.hasScheme ||
        !const {'http', 'https'}.contains(apiBaseUrl.scheme) ||
        apiBaseUrl.host.isEmpty ||
        apiBaseUrl.userInfo.isNotEmpty) {
      throw const FormatException(
        'API_BASE_URL must be an absolute HTTP or HTTPS URL without credentials.',
      );
    }
    if (appEnv == 'prod' && apiBaseUrl.scheme != 'https') {
      throw const FormatException(
        'API_BASE_URL must use HTTPS when APP_ENV is prod.',
      );
    }

    return EnvironmentConfig._(appEnv: appEnv, apiBaseUrl: apiBaseUrl);
  }
}
