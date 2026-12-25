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

  final Connection _connection;

  @override
  Future<Set<String>> segmentKeysForCustomer(int customerAccountId) async {
    if (customerAccountId <= 0) return const {};
    final rows = await _connection.execute(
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
  ) async => const {};
}

const _segmentQuery = '''
  SELECT membership.segment_key
  FROM customer_promotion_segment_memberships membership
  WHERE membership.customer_account_id = @customerAccountId
  ORDER BY membership.segment_key
''';
