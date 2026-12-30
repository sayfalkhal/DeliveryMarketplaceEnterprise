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

        final checkoutSettingsPermissions = await firstConnection.execute(
          """SELECT action_key FROM permissions
            WHERE screen_key = 'admin.checkout.settings'
            ORDER BY action_key""",
        );
        expect(checkoutSettingsPermissions.map((row) => row[0]).toList(), [
          'edit',
          'view',
        ]);
        final checkoutSettingsGrants = await firstConnection.execute(
          """SELECT role_row.role_key, permission_row.action_key
            FROM role_permission_grants grant_row
            JOIN roles role_row ON role_row.role_id = grant_row.role_id
            JOIN permissions permission_row
              ON permission_row.permission_id = grant_row.permission_id
            WHERE permission_row.screen_key = 'admin.checkout.settings'""",
        );
        expect(
          checkoutSettingsGrants.map((row) => '${row[0]}:${row[1]}').toSet(),
          {'super_admin:edit', 'super_admin:view'},
        );

        final orderRelations = await firstConnection.execute(
          """SELECT tablename FROM pg_tables
            WHERE schemaname = current_schema()
              AND tablename IN (
                'customer_orders', 'delivery_units', 'customer_order_events',
                'first_order_promotion_reservations',
                'first_order_promotion_reservation_events',
                'customer_checkout_pricing_requests',
                'customer_checkout_pricing_request_items',
                'customer_checkout_pricing_request_item_price_history'
              )""",
        );
        expect(orderRelations.map((row) => row[0]).toSet(), {
          'customer_orders',
          'delivery_units',
          'customer_order_events',
          'first_order_promotion_reservations',
          'first_order_promotion_reservation_events',
          'customer_checkout_pricing_requests',
          'customer_checkout_pricing_request_items',
          'customer_checkout_pricing_request_item_price_history',
        });
        final appendOnlyTriggers = await firstConnection.execute(
          """SELECT tgname FROM pg_trigger
            WHERE tgrelid IN (
              'customer_checkout_pricing_request_item_price_history'::regclass,
              'customer_order_events'::regclass
            ) AND NOT tgisinternal""",
        );
        expect(appendOnlyTriggers.map((row) => row[0]).toSet(), {
          'checkout_custom_price_history_append_only_guard',
          'checkout_custom_price_history_no_truncate',
          'customer_order_events_append_only_guard',
          'customer_order_events_no_truncate',
        });
        final orderIndexes = await firstConnection.execute(
          """SELECT indexname FROM pg_indexes
            WHERE schemaname = current_schema()
              AND indexname IN (
                'customer_orders_quote_id_key',
                'customer_orders_customer_account_id_idempotency_key_key',
                'customer_orders_one_checkout_per_cart_version',
                'first_order_promotion_reservations_active_unique',
                'delivery_units_order_unit_number_unique',
                'delivery_units_event_reference_unique'
              )""",
        );
        expect(orderIndexes.map((row) => row[0]).toSet(), {
          'customer_orders_quote_id_key',
          'customer_orders_customer_account_id_idempotency_key_key',
          'customer_orders_one_checkout_per_cart_version',
          'first_order_promotion_reservations_active_unique',
          'delivery_units_order_unit_number_unique',
          'delivery_units_event_reference_unique',
        });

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
          '0030_customer_cart.sql',
          '0031_customer_offer_segments.sql',
          '0032_customer_custom_cart_items.sql',
          '0033_customer_checkout_quote_context.sql',
          '0034_checkout_policy_settings.sql',
          '0035_customer_checkout_orders.sql',
          '0036_t058_checkout_atomicity.sql',
          '0037_t061_order_execution_timeline.sql',
          '0038_t062_manual_delivery_unit_splitting.sql',
          '0039_t063_delivery_assignment.sql',
          '0040_t064_purchase_progress.sql',
          '0041_t065_customer_purchase_change_approval.sql',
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
          'checkout_policy_settings',
          'customer_addresses',
          'customer_cart_custom_item_images',
          'customer_cart_custom_lines',
          'customer_cart_lines',
          'customer_carts',
          'customer_checkout_pricing_request_item_price_history',
          'customer_checkout_pricing_request_items',
          'customer_checkout_pricing_requests',
          'customer_checkout_quote_context',
          'customer_favorites',
          'customer_order_events',
          'customer_orders',
          'customer_otp_challenges',
          'customer_promotion_segment_membership_events',
          'customer_promotion_segment_memberships',
          'customer_promotion_segments',
          'customer_purchase_change_decision_events',
          'customer_purchase_change_proposals',
          'delivery_assignment_setting_events',
          'delivery_assignment_settings',
          'delivery_fee_rules',
          'delivery_fee_versions',
          'delivery_unit_lines',
          'delivery_unit_purchase_progress_events',
          'delivery_unit_split_operations',
          'delivery_unit_split_settings',
          'delivery_units',
          'first_order_promotion_reservation_events',
          'first_order_promotion_reservations',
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
          '0030_customer_cart.sql',
          '0031_customer_offer_segments.sql',
          '0032_customer_custom_cart_items.sql',
          '0033_customer_checkout_quote_context.sql',
          '0034_checkout_policy_settings.sql',
          '0035_customer_checkout_orders.sql',
          '0036_t058_checkout_atomicity.sql',
          '0037_t061_order_execution_timeline.sql',
          '0038_t062_manual_delivery_unit_splitting.sql',
          '0039_t063_delivery_assignment.sql',
          '0040_t064_purchase_progress.sql',
          '0041_t065_customer_purchase_change_approval.sql',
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
          'checkout_policy_settings',
          'customer_addresses',
          'customer_cart_custom_item_images',
          'customer_cart_custom_lines',
          'customer_cart_lines',
          'customer_carts',
          'customer_checkout_pricing_request_item_price_history',
          'customer_checkout_pricing_request_items',
          'customer_checkout_pricing_requests',
          'customer_checkout_quote_context',
          'customer_favorites',
          'customer_order_events',
          'customer_orders',
          'customer_otp_challenges',
          'customer_promotion_segment_membership_events',
          'customer_promotion_segment_memberships',
          'customer_promotion_segments',
          'customer_purchase_change_decision_events',
          'customer_purchase_change_proposals',
          'delivery_assignment_setting_events',
          'delivery_assignment_settings',
          'delivery_fee_rules',
          'delivery_fee_versions',
          'delivery_unit_lines',
          'delivery_unit_purchase_progress_events',
          'delivery_unit_split_operations',
          'delivery_unit_split_settings',
          'delivery_units',
          'first_order_promotion_reservation_events',
          'first_order_promotion_reservations',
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

  test(
    'applies 0030 then 0032 after existing 0031 without data loss',
    () async {
      final settings = _connectionSettingsFromEnvironment({
        ...Platform.environment,
        'PGSSLMODE': 'disable',
      });
      final connection = await _connectOrFail(settings);
      final schema =
          't055_late_cart_${pid}_${DateTime.now().microsecondsSinceEpoch}';
      final temporaryMigrations = await Directory.systemTemp.createTemp(
        't055-migrations-',
      );
      var schemaCreated = false;

      try {
        await connection.execute('CREATE SCHEMA "$schema"');
        schemaCreated = true;
        await connection.execute('SET search_path TO "$schema"');
        final sourceMigrations = Directory('lib/database/migrations');
        await for (final entity in sourceMigrations.list()) {
          if (entity is! File ||
              !entity.path.endsWith('.sql') ||
              const {
                '0030_customer_cart.sql',
                '0032_customer_custom_cart_items.sql',
              }.contains(entity.uri.pathSegments.last)) {
            continue;
          }
          await entity.copy(
            '${temporaryMigrations.path}/${entity.uri.pathSegments.last}',
          );
        }

        await applyMigrations(
          connection: connection,
          migrationsDirectory: temporaryMigrations,
        );
        expect(
          await _readVersions(connection),
          contains('0031_customer_offer_segments.sql'),
        );
        expect(
          await _readVersions(connection),
          isNot(contains('0030_customer_cart.sql')),
        );
        expect(
          await _readVersions(connection),
          isNot(contains('0032_customer_custom_cart_items.sql')),
        );

        final customerRole = await connection.execute(
          "SELECT role_id FROM roles WHERE role_key='customer'",
        );
        final adminRole = await connection.execute(
          "SELECT role_id FROM roles WHERE role_key='admin'",
        );
        final customerRows = await connection.execute(
          Sql.named(
            'INSERT INTO accounts(role_id,status) VALUES (@roleId,\'active\') RETURNING account_id',
          ),
          parameters: {'roleId': customerRole.single[0]},
        );
        final actorRows = await connection.execute(
          Sql.named(
            'INSERT INTO accounts(role_id,status) VALUES (@roleId,\'active\') RETURNING account_id',
          ),
          parameters: {'roleId': adminRole.single[0]},
        );
        final customerAccountId = customerRows.single[0] as int;
        final actorAccountId = actorRows.single[0] as int;
        await connection.execute(
          Sql.named('''
          INSERT INTO customer_promotion_segments(segment_key,created_by_account_id)
          VALUES ('fixture-upgrade',@actorAccountId)
        '''),
          parameters: {'actorAccountId': actorAccountId},
        );
        await connection.execute(
          Sql.named('''
          INSERT INTO customer_promotion_segment_memberships
            (segment_key,customer_account_id,assigned_by_account_id)
          VALUES ('fixture-upgrade',@customerAccountId,@actorAccountId)
        '''),
          parameters: {
            'customerAccountId': customerAccountId,
            'actorAccountId': actorAccountId,
          },
        );

        await File('lib/database/migrations/0030_customer_cart.sql')
            .copy('${temporaryMigrations.path}/0030_customer_cart.sql');
        await File(
          'lib/database/migrations/0032_customer_custom_cart_items.sql',
        ).copy(
          '${temporaryMigrations.path}/0032_customer_custom_cart_items.sql',
        );
        await applyMigrations(
          connection: connection,
          migrationsDirectory: temporaryMigrations,
        );
        expect(
          await _readVersions(connection),
          contains('0030_customer_cart.sql'),
        );
        expect(
          await _readVersions(connection),
          contains('0031_customer_offer_segments.sql'),
        );
        expect(
          await _readVersions(connection),
          contains('0032_customer_custom_cart_items.sql'),
        );
        expect(
          (await connection.execute('''
          SELECT COUNT(*) FROM customer_promotion_segment_memberships
          WHERE segment_key='fixture-upgrade'
        ''')).single[0],
          1,
        );
        expect(
          (await connection.execute("SELECT to_regclass('customer_carts')"))
              .single[0],
          isNotNull,
        );
        expect(
          (await connection.execute(
            "SELECT to_regclass('customer_cart_custom_lines')",
          )).single[0],
          isNotNull,
        );

        await applyMigrations(
          connection: connection,
          migrationsDirectory: temporaryMigrations,
        );
        final cartVersionRows = await connection.execute(
          Sql.named('''
          SELECT COUNT(*) FROM schema_migrations
          WHERE version='0030_customer_cart.sql'
        '''),
        );
        expect(cartVersionRows.single[0], 1);
        final customCartVersionRows = await connection.execute(
          Sql.named('''
          SELECT COUNT(*) FROM schema_migrations
          WHERE version='0032_customer_custom_cart_items.sql'
        '''),
        );
        expect(customCartVersionRows.single[0], 1);
        expect(
          (await connection.execute('''
          SELECT COUNT(*) FROM customer_promotion_segment_memberships
          WHERE segment_key='fixture-upgrade'
        ''')).single[0],
          1,
        );
      } finally {
        if (schemaCreated) {
          await connection.execute('DROP SCHEMA "$schema" CASCADE');
        }
        await closePostgresConnection(connection);
        await temporaryMigrations.delete(recursive: true);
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
