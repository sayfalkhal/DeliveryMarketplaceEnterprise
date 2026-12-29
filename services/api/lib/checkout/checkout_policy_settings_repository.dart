import 'dart:convert';

import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:postgres/postgres.dart';

import 'checkout_policy_settings.dart';

final class CheckoutPolicySettingsRepository {
  CheckoutPolicySettingsRepository(Connection connection)
    : _connection = connection,
      _auditEvents = AuditEventStore(connection);

  final Connection _connection;
  final AuditEventStore _auditEvents;

  Future<CheckoutPolicySettings> read() => _readFrom(_connection);

  /// Reads settings through a caller-owned transaction. `forShare` prevents
  /// an administrator update from changing the policy between validation and
  /// the caller's order/pricing transaction commit.
  Future<CheckoutPolicySettings> readInTransaction(
    dynamic transaction, {
    bool forShare = false,
  }) => _readFrom(transaction, forShare: forShare);

  Future<CheckoutPolicySettings> _readFrom(
    dynamic executor, {
    bool forShare = false,
  }) async {
    final Result rows = await executor.execute(
      Sql.named('''
        SELECT revision, settings
        FROM checkout_policy_settings
        WHERE settings_id = 1
        ${forShare ? 'FOR SHARE' : ''}
      '''),
    );
    if (rows.isEmpty) return CheckoutPolicySettings.failClosed();
    final row = rows.single;
    final revision = row[0];
    final rawSettings = row[1];
    if (revision is! int) {
      throw const CheckoutPolicySettingsUnavailableException();
    }
    final settings = CheckoutPolicySettings.fromJson(
      _jsonObject(rawSettings),
      revision: revision,
    );
    if (settings == null) {
      throw const CheckoutPolicySettingsUnavailableException();
    }
    return settings;
  }

  Future<({bool authorized, CheckoutPolicySettings? settings})>
  updateAuthorized({
    required int actorAccountId,
    required String screenKey,
    required String actionKey,
    required String resourceKey,
    required String recordKey,
    required int expectedRevision,
    required CheckoutPolicySettings settings,
  }) => _connection.runTx((transaction) async {
    // Recheck authorization in the same transaction as the setting update.
    // Row locks serialize the write against role/account/scope revocation, so
    // a request cannot rely only on an earlier service-level authorization
    // check and then update after its access has been removed.
    final Result authorizationRows = await transaction.execute(
      Sql.named('''
        SELECT a.account_id
        FROM accounts AS a
        INNER JOIN roles AS r ON r.role_id = a.role_id
        INNER JOIN role_permission_grants AS g ON g.role_id = r.role_id
        INNER JOIN permissions AS p ON p.permission_id = g.permission_id
        INNER JOIN account_resource_scopes AS scope
          ON scope.account_id = a.account_id
        WHERE a.account_id = @actorAccountId
          AND p.screen_key = @screenKey
          AND p.action_key = @actionKey
          AND scope.resource_key = @resourceKey
          AND scope.record_key = @recordKey
        FOR SHARE OF a, r, g, p, scope
      '''),
      parameters: {
        'actorAccountId': actorAccountId,
        'screenKey': screenKey,
        'actionKey': actionKey,
        'resourceKey': resourceKey,
        'recordKey': recordKey,
      },
    );
    if (authorizationRows.isEmpty) {
      await _auditEvents.appendInTransaction(
        transaction,
        actorAccountId: actorAccountId,
        operationKey: 'admin.checkout.settings.update',
        resultKey: 'denied',
      );
      return (authorized: false, settings: null);
    }

    final Result rows = await transaction.execute(
      Sql.named('''
        UPDATE checkout_policy_settings
        SET revision = revision + 1,
            settings = @settings::jsonb,
            updated_by_account_id = @actorAccountId,
            updated_at = now()
        WHERE settings_id = 1 AND revision = @expectedRevision
        RETURNING revision, settings
      '''),
      parameters: {
        'actorAccountId': actorAccountId,
        'expectedRevision': expectedRevision,
        'settings': settings.toStorageJson(),
      },
    );
    if (rows.isEmpty) return (authorized: true, settings: null);
    final row = rows.single;
    final revision = row[0];
    final stored = CheckoutPolicySettings.fromJson(
      _jsonObject(row[1]),
      revision: revision is int ? revision : null,
    );
    if (stored == null || revision is! int) {
      throw const CheckoutPolicySettingsUnavailableException();
    }
    await _auditEvents.appendInTransaction(
      transaction,
      actorAccountId: actorAccountId,
      operationKey: 'admin.checkout.settings.update',
      resultKey: 'success',
    );
    return (authorized: true, settings: stored);
  });

  Future<void> appendAudit({
    required int actorAccountId,
    required String operationKey,
    required String resultKey,
  }) => _auditEvents
      .append(
        actorAccountId: actorAccountId,
        operationKey: operationKey,
        resultKey: resultKey,
      )
      .then((_) {});

  static Object? _jsonObject(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is String) {
      try {
        return jsonDecode(value);
      } on FormatException {
        return null;
      }
    }
    return value;
  }
}

final class CheckoutPolicySettingsUnavailableException implements Exception {
  const CheckoutPolicySettingsUnavailableException();
}
