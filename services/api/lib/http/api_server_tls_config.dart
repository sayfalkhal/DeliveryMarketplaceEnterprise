import 'dart:io';

/// External PEM file locations used to create the API server's TLS context.
/// Certificate material stays outside the repository and is loaded at startup.
final class ApiServerTlsConfig {
  ApiServerTlsConfig({
    required this.certificateChainFile,
    required this.privateKeyFile,
  }) {
    if (certificateChainFile.trim().isEmpty || privateKeyFile.trim().isEmpty) {
      throw const FormatException(
        'API TLS certificate chain and private key files are required.',
      );
    }
  }

  static const certificateChainEnvironmentKey =
      'API_TLS_CERTIFICATE_CHAIN_FILE';
  static const privateKeyEnvironmentKey = 'API_TLS_PRIVATE_KEY_FILE';

  final String certificateChainFile;
  final String privateKeyFile;

  factory ApiServerTlsConfig.fromEnvironment(Map<String, String> environment) {
    final certificate = environment[certificateChainEnvironmentKey]?.trim();
    final privateKey = environment[privateKeyEnvironmentKey]?.trim();
    if (certificate == null ||
        certificate.isEmpty ||
        privateKey == null ||
        privateKey.isEmpty) {
      throw const FormatException(
        'API_TLS_CERTIFICATE_CHAIN_FILE and API_TLS_PRIVATE_KEY_FILE are required.',
      );
    }
    return ApiServerTlsConfig(
      certificateChainFile: certificate,
      privateKeyFile: privateKey,
    );
  }

  SecurityContext createSecurityContext() {
    final certificate = File(certificateChainFile);
    final privateKey = File(privateKeyFile);
    if (!certificate.existsSync() || !privateKey.existsSync()) {
      throw const FormatException('API TLS files are missing or unreadable.');
    }

    _validateCertificateAndKey();

    final context = SecurityContext();
    context.minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2;
    context.useCertificateChain(certificateChainFile);
    context.usePrivateKey(privateKeyFile);
    return context;
  }

  void _validateCertificateAndKey() {
    try {
      final dates = _runOpenSsl([
        'x509',
        '-in',
        certificateChainFile,
        '-noout',
        '-startdate',
        '-enddate',
        '-dateopt',
        'iso_8601',
      ]);
      final notBefore = _certificateDate(dates, 'notBefore');
      final notAfter = _certificateDate(dates, 'notAfter');
      final now = DateTime.now().toUtc();
      if (!now.isAfter(notBefore) || !now.isBefore(notAfter)) {
        throw const FormatException();
      }

      final certificatePublicKey = _runOpenSsl([
        'x509',
        '-in',
        certificateChainFile,
        '-pubkey',
        '-noout',
      ]).trim();
      final privateKeyPublicKey = _runOpenSsl([
        'pkey',
        '-in',
        privateKeyFile,
        '-pubout',
      ]).trim();
      if (certificatePublicKey.isEmpty ||
          certificatePublicKey != privateKeyPublicKey) {
        throw const FormatException();
      }
    } on Object {
      // Do not surface OpenSSL output because it may contain local paths or
      // key parsing details. Startup fails before any listener is opened.
      throw const FormatException(
        'API TLS certificate is invalid, expired, not yet valid, or does not match its private key.',
      );
    }
  }

  static String _runOpenSsl(List<String> arguments) {
    final result = Process.runSync('openssl', arguments, runInShell: false);
    if (result.exitCode != 0 || result.stdout is! String) {
      throw const FormatException();
    }
    return result.stdout as String;
  }

  static DateTime _certificateDate(String output, String field) {
    final match = RegExp(
      '^${RegExp.escape(field)}=(.+)\$',
      multiLine: true,
    ).firstMatch(output);
    if (match == null) throw const FormatException();
    final date = match.group(1)!.trim().replaceFirst(' ', 'T');
    return DateTime.parse(date).toUtc();
  }
}
