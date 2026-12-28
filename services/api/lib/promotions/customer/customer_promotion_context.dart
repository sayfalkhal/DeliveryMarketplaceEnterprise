import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';
import 'package:postgres/postgres.dart';

/// Server-owned facts used by both offer discovery and quote evaluation.
abstract interface class CustomerPromotionContextProvider {
  Future<Set<String>> segmentKeysForCustomer(int customerAccountId);

  /// Unknown remains absent until T058 supplies a trusted successful-order
  /// history source. Callers must treat absent keys as ineligible.
  Future<Map<String, PromotionFirstOrderEvidence>>
  firstOrderEvidenceForCustomer(
    int customerAccountId,
    Set<String> eligibilityKeys,
  );
}

final class PostgresCustomerPromotionContextProvider
    implements CustomerPromotionContextProvider {
  const PostgresCustomerPromotionContextProvider(this._connection);

  final Session _connection;

  @override
  Future<Set<String>> segmentKeysForCustomer(int customerAccountId) async {
    if (customerAccountId <= 0) return const {};
    final Result rows = await _connection.execute(
      // The membership table is writable only through audited employee routes.
      // Customer requests cannot submit segment keys.
      Sql.named(_segmentQuery),
      parameters: {'customerAccountId': customerAccountId},
    );
    return Set.unmodifiable(rows.map((row) => row[0] as String));
  }

  @override
  Future<Map<String, PromotionFirstOrderEvidence>>
  firstOrderEvidenceForCustomer(
    int customerAccountId,
    Set<String> eligibilityKeys,
  ) async {
    if (customerAccountId <= 0 || eligibilityKeys.isEmpty) return const {};
    try {
      final Result delivered = await _connection.execute(
        Sql.named('''
          SELECT EXISTS (
            SELECT 1 FROM customer_orders
            WHERE customer_account_id=@customerId AND status='delivered'
          )
        '''),
        parameters: {'customerId': customerAccountId},
      );
      final hasDeliveredOrder = delivered.single[0] == true;
      final Result rows = await _connection.execute(
        Sql.named('''
          SELECT eligibility_key,
                 EXISTS (
                   SELECT 1 FROM first_order_promotion_reservations reservation
                   WHERE reservation.customer_account_id=@customerId
                     AND reservation.first_order_eligibility_key=keys.eligibility_key
                     AND reservation.status IN ('reserved','consumed')
                 )
          FROM unnest(@eligibilityKeys::text[]) AS keys(eligibility_key)
        '''),
        parameters: {
          'customerId': customerAccountId,
          'eligibilityKeys': eligibilityKeys.toList(),
        },
      );
      return Map.unmodifiable({
        for (final row in rows)
          row[0] as String: hasDeliveredOrder || row[1] == true
              ? PromotionFirstOrderEvidence.ineligible
              : PromotionFirstOrderEvidence.eligible,
      });
    } catch (_) {
      return Map.unmodifiable({
        for (final key in eligibilityKeys)
          key: PromotionFirstOrderEvidence.unknown,
      });
    }
  }
}

const _segmentQuery = '''
  SELECT membership.segment_key
  FROM customer_promotion_segment_memberships membership
  WHERE membership.customer_account_id = @customerAccountId
  ORDER BY membership.segment_key
''';
