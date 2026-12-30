import 'package:postgres/postgres.dart';

/// One immutable audit fact. It intentionally has no payload/details field.
final class AuditEvent {
  const AuditEvent({
    required this.eventId,
    required this.actorAccountId,
    required this.subjectAccountId,
    required this.operationKey,
    required this.occurredAt,
    required this.resultKey,
  });

  final int eventId;
  final int? actorAccountId;
  final int? subjectAccountId;
  final String operationKey;
  final DateTime occurredAt;
  final String resultKey;
}

/// Appends immutable audit facts using only account references and safe keys.
///
/// Callers must pass allowlisted application-defined keys. Never pass request
/// bodies, usernames, phone numbers, credentials, OTPs, tokens, headers, or
/// other user-supplied values. Read access belongs behind authorization and
/// record-scope checks at the API boundary.
final class AuditEventStore {
  const AuditEventStore(this._connection);

  static const allowedOperationKeys = <String>{
    'auth.customer.otp.request',
    'auth.customer.otp.verify',
    'auth.employee.login',
    'auth.session.rotate',
    'admin.role.list',
    'admin.role.permissions.list',
    'admin.role.create',
    'admin.role.rename',
    'admin.role.delete',
    'admin.role.permissions.replace',
    'admin.account.role.assign',
    'admin.account.create',
    'admin.account.list',
    'admin.account.credentials.set',
    'admin.audit.suspicious_events.list',
    'admin.approval.request',
    'admin.approval.list',
    'admin.approval.review',
    'admin.pricing.fx.list',
    'admin.pricing.fx.create',
    'admin.pricing.fx.approval.request',
    'admin.pricing.fx.activate',
    'admin.pricing.fx.convert',
    'admin.pricing.fees.list',
    'admin.pricing.fees.create',
    'admin.pricing.fees.approval.request',
    'admin.pricing.fees.activate',
    'admin.pricing.fees.quote',
    'admin.pricing.merchant_agreements.list',
    'admin.pricing.merchant_agreements.get',
    'admin.pricing.merchant_agreements.create',
    'admin.pricing.merchant_agreements.approval.request',
    'admin.pricing.merchant_agreements.activate',
    'admin.pricing.merchant_agreements.fx.scope',
    'admin.pricing.merchant_agreements.calculate.reference',
    'admin.pricing.merchant_subscriptions.list',
    'admin.pricing.merchant_subscriptions.create',
    'admin.pricing.merchant_subscriptions.approval.request',
    'admin.pricing.merchant_subscriptions.activate',
    'admin.checkout.settings.list',
    'admin.checkout.settings.update',
    'admin.delivery_unit.split.settings.list',
    'admin.delivery_unit.split.settings.update',
    'admin.delivery_unit.split.preview',
    'admin.delivery_unit.split.execute',
    'admin.checkout.custom_item_prices.list',
    'admin.checkout.custom_item_prices.set',
    'customer.checkout.pricing_requests.create',
    'customer.checkout.pricing_requests.read',
    'customer.orders.confirm',
    'delivery.orders.available.list',
    'promotion.first_order.reserve',
    'promotion.first_order.consume',
    'promotion.first_order.release',
    'admin.promotions.definitions.list',
    'admin.promotions.definitions.listEffective',
    'admin.promotions.definitions.get',
    'admin.promotions.definitions.create',
    'admin.promotions.definitions.approval.request',
    'admin.promotions.definitions.activate',
    'admin.promotions.coupons.create',
    'admin.promotions.coupons.setEnabled',
    'admin.customer_promotion_segments.create',
    'admin.customer_promotion_segments.assign',
    'admin.customer_promotion_segments.remove',
    'admin.loyalty.programs.create',
    'admin.loyalty.programs.setEnabled',
    'loyalty.trusted_event.apply',
  };

  static const allowedResultKeys = <String>{
    'success',
    'failure',
    'denied',
    'approved',
    'rejected',
  };

  final dynamic _connection;

  Future<AuditEvent> append({
    int? actorAccountId,
    int? subjectAccountId,
    required String operationKey,
    required String resultKey,
  }) => _append(
    _connection,
    actorAccountId: actorAccountId,
    subjectAccountId: subjectAccountId,
    operationKey: operationKey,
    resultKey: resultKey,
  );

  /// Appends within an existing transaction so a protected mutation/session
  /// and its audit fact commit or roll back together.
  Future<AuditEvent> appendInTransaction(
    TxSession transaction, {
    int? actorAccountId,
    int? subjectAccountId,
    required String operationKey,
    required String resultKey,
  }) => _append(
    transaction,
    actorAccountId: actorAccountId,
    subjectAccountId: subjectAccountId,
    operationKey: operationKey,
    resultKey: resultKey,
  );

  Future<AuditEvent> _append(
    Session session, {
    int? actorAccountId,
    int? subjectAccountId,
    required String operationKey,
    required String resultKey,
  }) async {
    if (actorAccountId != null && actorAccountId <= 0) {
      throw ArgumentError.value(
        actorAccountId,
        'actorAccountId',
        'must be a positive account ID',
      );
    }
    if (subjectAccountId != null && subjectAccountId <= 0) {
      throw ArgumentError.value(
        subjectAccountId,
        'subjectAccountId',
        'must be a positive account ID',
      );
    }
    if (!allowedOperationKeys.contains(operationKey)) {
      throw ArgumentError('operationKey is not allowed.');
    }
    if (!allowedResultKeys.contains(resultKey)) {
      throw ArgumentError('resultKey is not allowed.');
    }

    final rows = await session.execute(
      Sql.named('''
        INSERT INTO audit_events
          (actor_account_id, subject_account_id, operation_key, result_key)
        VALUES
          (@actorAccountId, @subjectAccountId, @operationKey, @resultKey)
        RETURNING event_id, actor_account_id, subject_account_id,
                  operation_key, occurred_at, result_key
      '''),
      parameters: {
        'actorAccountId': actorAccountId,
        'subjectAccountId': subjectAccountId,
        'operationKey': operationKey,
        'resultKey': resultKey,
      },
    );

    final row = rows.single;
    return AuditEvent(
      eventId: row[0] as int,
      actorAccountId: row[1] as int?,
      subjectAccountId: row[2] as int?,
      operationKey: row[3] as String,
      occurredAt: (row[4] as DateTime).toUtc(),
      resultKey: row[5] as String,
    );
  }
}
