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

  Future<CheckoutPolicySettings> read() async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT revision, settings
        FROM checkout_policy_settings
        WHERE settings_id = 1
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

  Future<CheckoutPolicySettings?> update({
    required int actorAccountId,
    required int expectedRevision,
    required CheckoutPolicySettings settings,
  }) => _connection.runTx((transaction) async {
    final rows = await transaction.execute(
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
    if (rows.isEmpty) return null;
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
    return stored;
  });

  Future<void> appendAudit({
    required int actorAccountId,
    required String operationKey,
    required String resultKey,
  }) => _auditEvents.append(
    actorAccountId: actorAccountId,
    operationKey: operationKey,
    resultKey: resultKey,
  ).then((_) {});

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
