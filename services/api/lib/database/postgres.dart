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
}) {
  final endpoint = Endpoint(
    host: host,
    port: port,
    database: database,
    username: username,
    password: password,
  );
  return Connection.open(
    endpoint,
    settings: ConnectionSettings(sslMode: sslMode),
  );
}

/// Closes a PostgreSQL connection opened by [openPostgresConnection].
Future<void> closePostgresConnection(Connection connection) {
  return connection.close();
}
