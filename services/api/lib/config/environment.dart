class RuntimeConfig {
  const RuntimeConfig({required this.appEnv, required this.apiPort});

  final String appEnv;
  final int apiPort;

  factory RuntimeConfig.fromEnvironment(
    Map<String, String> environment, {
    List<String> args = const [],
  }) {
    const supportedEnvironments = {'dev', 'test', 'prod'};
    final appEnv = environment['APP_ENV'];
    if (appEnv == null || !supportedEnvironments.contains(appEnv)) {
      throw const FormatException('APP_ENV must be dev, test, or prod.');
    }

    final overridePort = _portOverrideFromArgs(args);
    final configuredPort = overridePort ?? environment['API_PORT'];
    final apiPort = int.tryParse(configuredPort ?? '');
    if (apiPort == null || apiPort < 1 || apiPort > 65535) {
      throw const FormatException(
        'API_PORT or --port must be an integer from 1 to 65535.',
      );
    }

    return RuntimeConfig(appEnv: appEnv, apiPort: apiPort);
  }
}

String? _portOverrideFromArgs(List<String> args) {
  const prefix = '--port=';
  if (args.length > 1 || (args.isNotEmpty && !args.single.startsWith(prefix))) {
    throw const FormatException('Expected zero or one --port=<port> argument.');
  }
  if (args.isEmpty) return null;

  return args.single.substring(prefix.length);
}
