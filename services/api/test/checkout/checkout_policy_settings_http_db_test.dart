import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/checkout/checkout_policy_settings.dart';
import 'package:delivery_marketplace_api/checkout/checkout_policy_settings_repository.dart';
import 'package:delivery_marketplace_api/checkout/checkout_policy_settings_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/checkout/admin_checkout_settings_routes.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test('admin checkout settings are scoped, versioned, audited, and fail closed', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't057_checkout_settings_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    HttpServer? server;
    HttpClient? client;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );

      final accounts = AccountRepository(connection);
      final allowedAdmin = await accounts.createAccount(
        roleKey: 'admin',
        status: 't057-test-staff-active',
      );
      final missingPermissionAdmin = await accounts.createAccount(
        roleKey: 'admin',
        status: 't057-test-staff-active',
      );
      final missingScopeAdmin = await accounts.createAccount(
        roleKey: 'admin',
        status: 't057-test-staff-active',
      );
      final customer = await accounts.createAccount(
        roleKey: 'customer',
        status: 't057-test-customer-active',
      );
      await _grant(
        connection,
        allowedAdmin.role!.roleId,
        screenKey: CheckoutPolicySettings.screenKey,
        actionKey: 'view',
      );
      await _grant(
        connection,
        allowedAdmin.role!.roleId,
        screenKey: CheckoutPolicySettings.screenKey,
        actionKey: 'edit',
      );
      await _grant(
        connection,
        missingScopeAdmin.role!.roleId,
        screenKey: CheckoutPolicySettings.screenKey,
        actionKey: 'view',
      );
      await _grant(
        connection,
        missingScopeAdmin.role!.roleId,
        screenKey: CheckoutPolicySettings.screenKey,
        actionKey: 'edit',
      );
      await _insertScope(
        connection,
        allowedAdmin.accountId,
        CheckoutPolicySettings.resourceKey,
        CheckoutPolicySettings.recordKey,
      );

      final service = CheckoutPolicySettingsService(
        repository: CheckoutPolicySettingsRepository(connection),
        authorization: AuthorizationService(
          AuthorizationRepository(connection),
        ),
      );
      final routes = AdminCheckoutSettingsRoutes(service);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        final token = request.headers.value(HttpHeaders.authorizationHeader);
        final actorAccountId = switch (token) {
          'Bearer fixture-allowed-admin' => allowedAdmin.accountId,
          'Bearer fixture-no-permission-admin' =>
            missingPermissionAdmin.accountId,
          'Bearer fixture-no-scope-admin' => missingScopeAdmin.accountId,
          'Bearer fixture-customer' => customer.accountId,
          _ => 0,
        };
        unawaited(routes.handle(request, actorAccountId: actorAccountId));
      });
      client = HttpClient();
      final base = Uri(
        scheme: 'http',
        host: server.address.address,
        port: server.port,
      );

      final noPermission = await _send(
        client,
        base,
        'GET',
        '/api/admin/checkout/settings',
        token: 'fixture-no-permission-admin',
      );
      final noScope = await _send(
        client,
        base,
        'GET',
        '/api/admin/checkout/settings',
        token: 'fixture-no-scope-admin',
      );
      final customerCannotManage = await _send(
        client,
        base,
        'GET',
        '/api/admin/checkout/settings',
        token: 'fixture-customer',
      );
      expect(noPermission.statusCode, HttpStatus.forbidden);
      expect(noScope.statusCode, HttpStatus.forbidden);
      expect(customerCannotManage.statusCode, HttpStatus.forbidden);

      final initial = await _send(
        client,
        base,
        'GET',
        '/api/admin/checkout/settings',
        token: 'fixture-allowed-admin',
      );
      expect(initial.statusCode, HttpStatus.ok);
      expect(initial.body['settings'], {
        'revision': 0,
        'payment': {'cashOnDeliveryCurrencies': []},
        'delivery': {
          'immediateEnabled': false,
          'scheduledEnabled': false,
          'timezone': 'Asia/Beirut',
          'windows': [],
          'minimumLeadMinutes': null,
          'maximumBookingDays': null,
        },
        'customItemPricingPolicy': 'block_confirmation',
      });

      // Payment can be enabled independently, with an explicit currency.
      final paymentOnly = await _send(
        client,
        base,
        'PUT',
        '/api/admin/checkout/settings',
        token: 'fixture-allowed-admin',
        body: _settingsBody(expectedRevision: 0, currencies: const ['USD']),
      );
      expect(paymentOnly.statusCode, HttpStatus.ok);
      expect(paymentOnly.body['settings']['revision'], 1);
      final paymentOptions = await service.readCustomerOptions();
      expect(paymentOptions.settingsRevision, 1);
      expect(paymentOptions.paymentMethods, ['cash_on_delivery']);
      expect(paymentOptions.paymentCurrencies, ['USD']);
      expect(paymentOptions.deliveryTimingModes, isEmpty);
      expect(paymentOptions.toJson()['confirmationAvailable'], isFalse);

      final stale = await _send(
        client,
        base,
        'PUT',
        '/api/admin/checkout/settings',
        token: 'fixture-allowed-admin',
        body: _settingsBody(
          expectedRevision: 0,
          immediateEnabled: true,
          currencies: const ['USD', 'LBP'],
        ),
      );
      expect(stale.statusCode, HttpStatus.conflict);
      expect(stale.body['error'], 'revision_conflict');
      expect(
        (await service.list(actorAccountId: allowedAdmin.accountId)).revision,
        1,
      );

      // Scheduling can be enabled on its own after all temporal bounds are explicit.
      final scheduledOnly = await _send(
        client,
        base,
        'PUT',
        '/api/admin/checkout/settings',
        token: 'fixture-allowed-admin',
        body: _settingsBody(
          expectedRevision: 1,
          scheduledEnabled: true,
          windows: const [
            {'weekday': 1, 'startLocal': '09:00', 'endLocal': '12:00'},
            {'weekday': 1, 'startLocal': '14:00', 'endLocal': '17:30'},
            {'weekday': 5, 'startLocal': '10:00', 'endLocal': '16:00'},
          ],
          minimumLeadMinutes: 45,
          maximumBookingDays: 14,
          customItemPricingPolicy: 'pending_pricing',
        ),
      );
      expect(scheduledOnly.statusCode, HttpStatus.ok);
      expect(scheduledOnly.body['settings']['revision'], 2);
      final scheduledOptions = await service.readCustomerOptions();
      expect(scheduledOptions.paymentMethods, isEmpty);
      expect(scheduledOptions.paymentCurrencies, isEmpty);
      expect(scheduledOptions.deliveryTimingModes, ['scheduled']);
      expect(scheduledOptions.deliverySchedule['timezone'], 'Asia/Beirut');
      expect(
        scheduledOptions.customItemPricingPolicy,
        CheckoutCustomItemPricingPolicy.block_confirmation,
      );
      expect(
        (await service.list(actorAccountId: allowedAdmin.accountId))
            .customItemPricingPolicy,
        CheckoutCustomItemPricingPolicy.pending_pricing,
        reason: 'The admin setting is stored without activating an unavailable workflow.',
      );

      final invalidBodies = [
        _settingsBody(expectedRevision: 2, currencies: const ['EUR']),
        _settingsBody(expectedRevision: 2, timezone: 'UTC'),
        _settingsBody(
          expectedRevision: 2,
          scheduledEnabled: true,
          windows: const [
            {'weekday': 1, 'startLocal': '09:00', 'endLocal': '12:00'},
            {'weekday': 1, 'startLocal': '11:59', 'endLocal': '14:00'},
          ],
          minimumLeadMinutes: 30,
          maximumBookingDays: 7,
        ),
        _settingsBody(
          expectedRevision: 2,
          scheduledEnabled: true,
          windows: const [
            {'weekday': 1, 'startLocal': '09:00', 'endLocal': '12:00'},
          ],
          minimumLeadMinutes: null,
          maximumBookingDays: 7,
        ),
      ];
      for (final body in invalidBodies) {
        final invalid = await _send(
          client,
          base,
          'PUT',
          '/api/admin/checkout/settings',
          token: 'fixture-allowed-admin',
          body: body,
        );
        expect(invalid.statusCode, HttpStatus.badRequest);
      }
      final extraField = await _send(
        client,
        base,
        'PUT',
        '/api/admin/checkout/settings',
        token: 'fixture-allowed-admin',
        body: {
          ..._settingsBody(expectedRevision: 2),
          'confirmationAvailable': true,
        },
      );
      expect(extraField.statusCode, HttpStatus.badRequest);
      expect(
        (await service.list(actorAccountId: allowedAdmin.accountId)).revision,
        2,
      );

      // Independent payment and delivery groups can also be enabled together.
      final combined = await _send(
        client,
        base,
        'PUT',
        '/api/admin/checkout/settings',
        token: 'fixture-allowed-admin',
        body: _settingsBody(
          expectedRevision: 2,
          currencies: const ['USD', 'LBP'],
          immediateEnabled: true,
          scheduledEnabled: true,
          windows: const [
            {'weekday': 1, 'startLocal': '09:00', 'endLocal': '12:00'},
            {'weekday': 1, 'startLocal': '14:00', 'endLocal': '17:30'},
          ],
          minimumLeadMinutes: 45,
          maximumBookingDays: 14,
          customItemPricingPolicy: 'pending_pricing',
        ),
      );
      expect(combined.statusCode, HttpStatus.ok);
      expect(combined.body['settings']['revision'], 3);
      final combinedOptions = await service.readCustomerOptions();
      expect(combinedOptions.paymentCurrencies, ['USD', 'LBP']);
      expect(combinedOptions.deliveryTimingModes, ['immediate', 'scheduled']);
      expect(
        combinedOptions.customItemPricingPolicy,
        CheckoutCustomItemPricingPolicy.block_confirmation,
      );
      expect(combinedOptions.toJson()['confirmationAvailable'], isFalse);

      final auditRows = await connection.execute(
        Sql.named('''
            SELECT operation_key, result_key
            FROM audit_events
            WHERE actor_account_id = @actorAccountId
              AND operation_key IN (
                'admin.checkout.settings.list',
                'admin.checkout.settings.update'
              )
            ORDER BY event_id
          '''),
        parameters: {'actorAccountId': allowedAdmin.accountId},
      );
      expect(
        auditRows.map((row) => '${row[0]}:${row[1]}').toList(),
        containsAll([
          'admin.checkout.settings.list:success',
          'admin.checkout.settings.update:success',
          'admin.checkout.settings.update:failure',
        ]),
      );
      final deniedAuditCount = await connection.execute(
        Sql.named('''
            SELECT COUNT(*) FROM audit_events
            WHERE operation_key IN (
              'admin.checkout.settings.list',
              'admin.checkout.settings.update'
            ) AND result_key = 'denied'
          '''),
      );
      expect(deniedAuditCount.single[0], greaterThanOrEqualTo(3));

      // Revoke both edit and global record scope immediately after the
      // service's initial authorization check. The repository must repeat the
      // check in the settings transaction before persisting the update.
      final revocationConnection = await _connect(Platform.environment);
      await revocationConnection.execute('SET search_path TO "$schema"');
      final revokingAuthorization = _RevokingAuthorizationService(
        AuthorizationRepository(connection),
        onFirstAllowed: () async {
          await revocationConnection.execute(
            Sql.named('''
              DELETE FROM role_permission_grants
              WHERE role_id = @roleId
                AND permission_id = (
                  SELECT permission_id FROM permissions
                  WHERE screen_key = @screenKey AND action_key = 'edit'
                )
            '''),
            parameters: {
              'roleId': allowedAdmin.role!.roleId,
              'screenKey': CheckoutPolicySettings.screenKey,
            },
          );
          await revocationConnection.execute(
            Sql.named('''
              DELETE FROM account_resource_scopes
              WHERE account_id = @accountId
                AND resource_key = @resourceKey AND record_key = @recordKey
            '''),
            parameters: {
              'accountId': allowedAdmin.accountId,
              'resourceKey': CheckoutPolicySettings.resourceKey,
              'recordKey': CheckoutPolicySettings.recordKey,
            },
          );
        },
      );
      final revocationRoutes = AdminCheckoutSettingsRoutes(
        CheckoutPolicySettingsService(
          repository: CheckoutPolicySettingsRepository(connection),
          authorization: revokingAuthorization,
        ),
      );
      final revocationServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      revocationServer.listen((request) {
        unawaited(
          revocationRoutes.handle(
            request,
            actorAccountId: allowedAdmin.accountId,
          ),
        );
      });
      final revocationBase = Uri(
        scheme: 'http',
        host: revocationServer.address.address,
        port: revocationServer.port,
      );
      try {
        final racedResult = await _send(
          client,
          revocationBase,
          'PUT',
          '/api/admin/checkout/settings',
          token: 'fixture-allowed-admin',
          body: _settingsBody(
            expectedRevision: 3,
            currencies: const ['USD'],
            immediateEnabled: true,
          ),
        );
        expect(
          racedResult.statusCode,
          HttpStatus.forbidden,
          reason: 'Permission/scope revocation must win before the write.',
        );
        final persistedRevision = await connection.execute(
          'SELECT revision FROM checkout_policy_settings WHERE settings_id = 1',
        );
        expect(persistedRevision.single[0], 3);
        final raceAudit = await connection.execute(
          Sql.named('''
            SELECT result_key FROM audit_events
            WHERE actor_account_id = @actorId
              AND operation_key = 'admin.checkout.settings.update'
            ORDER BY event_id DESC LIMIT 1
          '''),
          parameters: {'actorId': allowedAdmin.accountId},
        );
        expect(raceAudit.single[0], 'denied');
      } finally {
        await revocationServer.close(force: true);
        await closePostgresConnection(revocationConnection);
      }
    } finally {
      client?.close(force: true);
      if (server != null) await server.close(force: true);
      if (schemaCreated) {
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      }
      await closePostgresConnection(connection);
    }
  });

  test('absent settings record is read as disabled customer options', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't057_checkout_missing_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );
      await connection.execute('DELETE FROM checkout_policy_settings');
      final service = CheckoutPolicySettingsService(
        repository: CheckoutPolicySettingsRepository(connection),
        authorization: AuthorizationService(
          AuthorizationRepository(connection),
        ),
      );
      final options = await service.readCustomerOptions();
      expect(options.paymentMethods, isEmpty);
      expect(options.paymentCurrencies, isEmpty);
      expect(options.deliveryTimingModes, isEmpty);
      expect(options.toJson()['confirmationAvailable'], isFalse);
    } finally {
      if (schemaCreated) {
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      }
      await closePostgresConnection(connection);
    }
  });
}

final class _RevokingAuthorizationService extends AuthorizationService {
  _RevokingAuthorizationService(
    super.repository, {
    required this.onFirstAllowed,
  });

  final Future<void> Function() onFirstAllowed;
  bool _revoked = false;

  @override
  Future<bool> allowsRecordAction({
    required int accountId,
    required String screenKey,
    required AuthorizationAction action,
    required String resourceKey,
    required String recordKey,
  }) async {
    final allowed = await super.allowsRecordAction(
      accountId: accountId,
      screenKey: screenKey,
      action: action,
      resourceKey: resourceKey,
      recordKey: recordKey,
    );
    if (allowed && action == AuthorizationAction.edit && !_revoked) {
      _revoked = true;
      await onFirstAllowed();
    }
    return allowed;
  }
}

Map<String, Object?> _settingsBody({
  required int expectedRevision,
  List<String> currencies = const [],
  bool immediateEnabled = false,
  bool scheduledEnabled = false,
  String timezone = 'Asia/Beirut',
  List<Map<String, Object?>> windows = const [],
  int? minimumLeadMinutes,
  int? maximumBookingDays,
  String customItemPricingPolicy = 'block_confirmation',
}) => {
  'expectedRevision': expectedRevision,
  'settings': {
    'payment': {'cashOnDeliveryCurrencies': currencies},
    'delivery': {
      'immediateEnabled': immediateEnabled,
      'scheduledEnabled': scheduledEnabled,
      'timezone': timezone,
      'windows': windows,
      'minimumLeadMinutes': minimumLeadMinutes,
      'maximumBookingDays': maximumBookingDays,
    },
    'customItemPricingPolicy': customItemPricingPolicy,
  },
};

Future<void> _grant(
  Connection connection,
  int roleId, {
  required String screenKey,
  required String actionKey,
}) async {
  await connection.execute(
    Sql.named('''
      INSERT INTO role_permission_grants (role_id, permission_id)
      SELECT @roleId, permission_id
      FROM permissions
      WHERE screen_key = @screenKey AND action_key = @actionKey
      ON CONFLICT DO NOTHING
    '''),
    parameters: {
      'roleId': roleId,
      'screenKey': screenKey,
      'actionKey': actionKey,
    },
  );
}

Future<void> _insertScope(
  Connection connection,
  int accountId,
  String resourceKey,
  String recordKey,
) async {
  await connection.execute(
    Sql.named('''
      INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
      VALUES (@accountId, @resourceKey, @recordKey)
    '''),
    parameters: {
      'accountId': accountId,
      'resourceKey': resourceKey,
      'recordKey': recordKey,
    },
  );
}

Future<_HttpResult> _send(
  HttpClient client,
  Uri base,
  String method,
  String path, {
  required String token,
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(method, base.resolve(path));
  request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final responseText = await response.transform(utf8.decoder).join();
  return _HttpResult(
    response.statusCode,
    responseText.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(responseText) as Map<String, dynamic>,
  );
}

final class _HttpResult {
  const _HttpResult(this.statusCode, this.body);

  final int statusCode;
  final Map<String, dynamic> body;
}

Future<Connection> _connect(Map<String, String> environment) async {
  final required = <String, String>{};
  for (final key in ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD']) {
    final value = environment[key]?.trim();
    if (value == null || value.isEmpty) throw FormatException('Missing $key.');
    required[key] = value;
  }
  final sslMode = environment['PGSSLMODE'] == 'disable'
      ? SslMode.disable
      : SslMode.require;
  return openPostgresConnection(
    host: required['PGHOST']!,
    port: int.parse(environment['PGPORT'] ?? '5432'),
    database: required['PGDATABASE']!,
    username: required['PGUSER']!,
    password: required['PGPASSWORD']!,
    sslMode: sslMode,
  );
}
