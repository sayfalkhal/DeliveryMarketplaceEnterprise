import 'dart:io';

import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test('migration CLI names missing settings without echoing values', () async {
    const host = 'fixture-host-value';
    const database = 'fixture-database-value';
    const username = 'fixture-username-value';
    final missingHost = await _runMigrationCli({
      'APP_ENV': 'test',
      'PGSSLMODE': 'disable',
    });
    final missingHostOutput = '${missingHost.stdout}\n${missingHost.stderr}';
    expect(missingHost.exitCode, isNot(0));
    expect(missingHostOutput, contains('PGHOST'));

    final missingPassword = await _runMigrationCli({
      'APP_ENV': 'test',
      'PGSSLMODE': 'disable',
      'PGHOST': host,
      'PGDATABASE': database,
      'PGUSER': username,
      'PGPORT': '5432',
    });
    final missingPasswordOutput =
        '${missingPassword.stdout}\n${missingPassword.stderr}';

    expect(missingPassword.exitCode, isNot(0));
    expect(missingPasswordOutput, contains('PGPASSWORD'));
    expect(missingPasswordOutput, isNot(contains(host)));
    expect(missingPasswordOutput, isNot(contains(database)));
    expect(missingPasswordOutput, isNot(contains(username)));
  });

  test(
    'concurrent first run records baseline once and is idempotent',
    () async {
      final settings = _connectionSettingsFromEnvironment({
        ...Platform.environment,
        'PGSSLMODE': 'disable',
      });
      final firstConnection = await _connectOrFail(settings);
      Connection? secondConnection;
      final schema =
          't015_migrations_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      var schemaCreated = false;

      try {
        secondConnection = await _connectOrFail(settings);
        await firstConnection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await firstConnection.execute('SET search_path TO "$schema"');
        await secondConnection.execute('SET search_path TO "$schema"');

        final migrationsDirectory = Directory('lib/database/migrations');
        await Future.wait([
          applyMigrations(
            connection: firstConnection,
            migrationsDirectory: migrationsDirectory,
          ),
          applyMigrations(
            connection: secondConnection,
            migrationsDirectory: migrationsDirectory,
          ),
        ]);

        final approvalPermission = await firstConnection.execute(
          Sql.named('''
            SELECT permission_id
            FROM permissions
            WHERE screen_key = @screenKey AND action_key = @actionKey
          '''),
          parameters: {'screenKey': 'admin.approvals', 'actionKey': 'approve'},
        );
        final approvalPermissionGrants = await firstConnection.execute(
          Sql.named('''
            SELECT COUNT(*)
            FROM role_permission_grants
            WHERE permission_id = @permissionId
          '''),
          parameters: {'permissionId': approvalPermission.single[0]},
        );
        expect(approvalPermissionGrants.single[0], 0);

        final firstRunVersions = await _readVersions(firstConnection);
        expect(firstRunVersions, [
          '0001_baseline.sql',
          '0002_accounts_and_roles.sql',
          '0003_permissions_and_grants.sql',
          '0004_customer_otp_challenges.sql',
          '0005_account_sessions.sql',
          '0006_customer_otp_request_time.sql',
          '0007_employee_authentication.sql',
          '0008_audit_events.sql',
          '0009_sensitive_approval_requests.sql',
          '0010_approval_permission_action.sql',
          '0011_credential_versions.sql',
          '0012_stores.sql',
          '0013_store_branches.sql',
          '0014_store_media.sql',
          '0015_catalog_products.sql',
          '0016_catalog_product_variants.sql',
          '0017_catalog_product_media.sql',
          '0018_branch_items.sql',
          '0019_bulk_price_history_context.sql',
          '0020_fx_rate_versions.sql',
          '0021_delivery_fee_versions.sql',
          '0022_merchant_agreement_versions.sql',
          '0023_promotion_definition_versions.sql',
          '0024_promotion_evaluation_policies.sql',
          '0025_promotion_coupons.sql',
          '0026_loyalty_points.sql',
          '0027_quote_snapshots.sql',
          '0028_customer_addresses.sql',
          '0029_customer_favorites.sql',
          '0031_customer_offer_segments.sql',
        ]);

        final tablesAfterFirstRun = await _readCurrentSchemaTables(
          firstConnection,
        );
        expect(tablesAfterFirstRun, [
          'account_credentials',
          'account_resource_scopes',
          'account_sessions',
          'accounts',
          'audit_events',
          'branch_item_price_history',
          'branch_item_prices',
          'branch_items',
          'catalog_categories',
          'catalog_product_media',
          'catalog_product_variants',
          'catalog_products',
          'customer_addresses',
          'customer_favorites',
          'customer_otp_challenges',
          'customer_promotion_segment_membership_events',
          'customer_promotion_segment_memberships',
          'customer_promotion_segments',
          'delivery_fee_rules',
          'delivery_fee_versions',
          'fx_rate_versions',
          'loyalty_customer_balances',
          'loyalty_ledger_entries',
          'loyalty_program_versions',
          'merchant_agreement_versions',
          'merchant_subscription_versions',
          'permissions',
          'promotion_coupon_uses',
          'promotion_coupons',
          'promotion_definition_versions',
          'promotion_definitions',
          'quote_snapshots',
          'role_permission_grants',
          'roles',
          'schema_migrations',
          'sensitive_approval_requests',
          'staff_login_attempts',
          'store_branches',
          'store_categories',
          'store_category_links',
          'store_media',
          'stores',
        ]);

        await applyMigrations(
          connection: firstConnection,
          migrationsDirectory: migrationsDirectory,
        );

        final secondRunVersions = await _readVersions(firstConnection);
        expect(secondRunVersions, [
          '0001_baseline.sql',
          '0002_accounts_and_roles.sql',
          '0003_permissions_and_grants.sql',
          '0004_customer_otp_challenges.sql',
          '0005_account_sessions.sql',
          '0006_customer_otp_request_time.sql',
          '0007_employee_authentication.sql',
          '0008_audit_events.sql',
          '0009_sensitive_approval_requests.sql',
          '0010_approval_permission_action.sql',
          '0011_credential_versions.sql',
          '0012_stores.sql',
          '0013_store_branches.sql',
          '0014_store_media.sql',
          '0015_catalog_products.sql',
          '0016_catalog_product_variants.sql',
          '0017_catalog_product_media.sql',
          '0018_branch_items.sql',
          '0019_bulk_price_history_context.sql',
          '0020_fx_rate_versions.sql',
          '0021_delivery_fee_versions.sql',
          '0022_merchant_agreement_versions.sql',
          '0023_promotion_definition_versions.sql',
          '0024_promotion_evaluation_policies.sql',
          '0025_promotion_coupons.sql',
          '0026_loyalty_points.sql',
          '0027_quote_snapshots.sql',
          '0028_customer_addresses.sql',
          '0029_customer_favorites.sql',
          '0031_customer_offer_segments.sql',
        ]);
        expect(await _readCurrentSchemaTables(firstConnection), [
          'account_credentials',
          'account_resource_scopes',
          'account_sessions',
          'accounts',
          'audit_events',
          'branch_item_price_history',
          'branch_item_prices',
          'branch_items',
          'catalog_categories',
          'catalog_product_media',
          'catalog_product_variants',
          'catalog_products',
          'customer_addresses',
          'customer_favorites',
          'customer_otp_challenges',
          'customer_promotion_segment_membership_events',
          'customer_promotion_segment_memberships',
          'customer_promotion_segments',
          'delivery_fee_rules',
          'delivery_fee_versions',
          'fx_rate_versions',
          'loyalty_customer_balances',
          'loyalty_ledger_entries',
          'loyalty_program_versions',
          'merchant_agreement_versions',
          'merchant_subscription_versions',
          'permissions',
          'promotion_coupon_uses',
          'promotion_coupons',
          'promotion_definition_versions',
          'promotion_definitions',
          'quote_snapshots',
          'role_permission_grants',
          'roles',
          'schema_migrations',
          'sensitive_approval_requests',
          'staff_login_attempts',
          'store_branches',
          'store_categories',
          'store_category_links',
          'store_media',
          'stores',
        ]);
      } finally {
        try {
          if (schemaCreated) {
            await firstConnection.execute('DROP SCHEMA "$schema" CASCADE');
          }
        } finally {
          await closePostgresConnection(firstConnection);
          if (secondConnection != null) {
            await closePostgresConnection(secondConnection);
          }
        }
      }
    },
  );
}

class _ConnectionSettings {
  const _ConnectionSettings({
    required this.host,
    required this.port,
    required this.database,
    required this.username,
    required this.password,
    required this.sslMode,
  });

  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
  final SslMode sslMode;
}

_ConnectionSettings _connectionSettingsFromEnvironment(
  Map<String, String> environment,
) {
  const requiredNames = ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD'];
  final missingNames = requiredNames.where((name) {
    return !environment.containsKey(name) || environment[name]!.trim().isEmpty;
  }).toList();
  if (missingNames.isNotEmpty) {
    throw FormatException(
      'Missing required PostgreSQL settings: ${missingNames.join(', ')}.',
    );
  }

  const defaultPort = 5432;
  final rawPort = environment['PGPORT'];
  final port = rawPort == null ? defaultPort : int.tryParse(rawPort);
  if (port == null || port < 1 || port > 65535) {
    throw const FormatException('PGPORT must be an integer from 1 to 65535.');
  }

  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    _ => throw const FormatException('PGSSLMODE must be require or disable.'),
  };

  return _ConnectionSettings(
    host: environment['PGHOST']!.trim(),
    port: port,
    database: environment['PGDATABASE']!.trim(),
    username: environment['PGUSER']!.trim(),
    password: environment['PGPASSWORD']!,
    sslMode: sslMode,
  );
}

Future<ProcessResult> _runMigrationCli(Map<String, String> environment) {
  return Process.run(
    Platform.resolvedExecutable,
    ['run', 'bin/migrate.dart'],
    workingDirectory: Directory.current.path,
    environment: environment,
    includeParentEnvironment: false,
  );
}

Future<Connection> _connectOrFail(_ConnectionSettings settings) async {
  try {
    return await openPostgresConnection(
      host: settings.host,
      port: settings.port,
      database: settings.database,
      username: settings.username,
      password: settings.password,
      sslMode: settings.sslMode,
    );
  } catch (_) {
    throw StateError(
      'PostgreSQL connection failed; verify PGHOST, PGPORT, PGDATABASE, '
      'PGUSER, and PGPASSWORD. Connection values are redacted.',
    );
  }
}

Future<List<String>> _readVersions(Connection connection) async {
  final rows = await connection.execute(
    'SELECT version FROM schema_migrations ORDER BY version',
  );
  return rows.map((row) => row[0] as String).toList();
}

Future<List<String>> _readCurrentSchemaTables(Connection connection) async {
  final rows = await connection.execute('''
    SELECT table_name
    FROM information_schema.tables
    WHERE table_schema = current_schema() AND table_type = 'BASE TABLE'
    ORDER BY table_name
  ''');
  return rows.map((row) => row[0] as String).toList();
}
