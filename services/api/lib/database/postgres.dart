import 'dart:io';

import 'package:postgres/postgres.dart';

/// Opens a PostgreSQL connection using the supplied connection fields.
///
/// Credentials are passed directly to the driver and are not logged.
Future<Connection> openPostgresConnection({
  required String host,
  int port = 5432,
  required String database,
  required String username,
  required String password,
  SslMode sslMode = SslMode.require,
  String? sslRootCertFile,
}) {
  final SecurityContext? securityContext;
  if (sslMode == SslMode.verifyFull) {
    if (sslRootCertFile == null || sslRootCertFile.trim().isEmpty) {
      throw const FormatException(
        'PGSSLROOTCERT_FILE is required when PostgreSQL TLS uses verify-full.',
      );
    }
    final caFile = File(sslRootCertFile);
    if (!caFile.existsSync()) {
      throw const FormatException(
        'PGSSLROOTCERT_FILE must point to a readable CA certificate file.',
      );
    }
    try {
      caFile.readAsBytesSync();
      securityContext = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificates(sslRootCertFile);
    } on Object {
      throw const FormatException(
        'PGSSLROOTCERT_FILE must point to a readable CA certificate file.',
      );
    }
  } else {
    if (sslRootCertFile != null) {
      throw const FormatException(
        'PGSSLROOTCERT_FILE is only valid with PostgreSQL TLS verify-full.',
      );
    }
    securityContext = null;
  }

  final endpoint = Endpoint(
    host: host,
    port: port,
    database: database,
    username: username,
    password: password,
  );
  return Connection.open(
    endpoint,
    settings: ConnectionSettings(
      sslMode: sslMode,
      securityContext: securityContext,
    ),
  );
}

/// Closes a PostgreSQL connection opened by [openPostgresConnection].
Future<void> closePostgresConnection(Connection connection) {
  return connection.close();
}
