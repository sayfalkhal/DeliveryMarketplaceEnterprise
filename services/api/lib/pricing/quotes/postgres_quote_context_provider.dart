import 'package:delivery_marketplace_api/loyalty/loyalty_repository.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_promotion_context.dart';
import 'package:postgres/postgres.dart';

/// Resolves customer-selected destination regions against currently visible
/// delivery zones. It never accepts a customer-supplied distance or segment.
final class PostgresQuoteContextProvider
    implements QuoteContextProvider, TransactionalQuoteContextProvider {
  PostgresQuoteContextProvider(
    dynamic connection, {
    DateTime Function()? utcNow,
    CustomerPromotionContextProvider? promotionContextProvider,
  }) : _connection = connection,
       _utcNow = utcNow ?? DateTime.now,
       _promotionContextProvider =
           promotionContextProvider ??
           PostgresCustomerPromotionContextProvider(connection);

  final dynamic _connection;
  final DateTime Function() _utcNow;
  final CustomerPromotionContextProvider _promotionContextProvider;

  @override
  Future<List<String>> listAvailableRegions() async {
    final Result rows = await _connection.execute(
      Sql.named('''
        SELECT DISTINCT branch.delivery_zone
        FROM stores store
        JOIN store_branches branch ON branch.store_id = store.store_id
        WHERE store.status = 'open' AND store.is_visible AND branch.is_visible
        ORDER BY branch.delivery_zone
      '''),
    );
    return List.unmodifiable(rows.map((row) => row[0] as String));
  }

  @override
  Future<QuoteTrustedContext> resolve({
    required int customerAccountId,
    required QuoteRequest request,
  }) async {
    if (customerAccountId <= 0) {
      throw const QuoteValidationException('customerAccountId');
    }
    final addressId = request.customerAddressId;
    if (addressId == null || addressId <= 0) {
      throw const QuoteContextUnavailableException();
    }
    final Result addressRows = await _connection.execute(
      Sql.named('''
        SELECT delivery_region_key
        FROM customer_addresses
        WHERE address_id = @addressId
          AND customer_account_id = @customerAccountId
      '''),
      parameters: {
        'addressId': addressId,
        'customerAccountId': customerAccountId,
      },
    );
    if (addressRows.length != 1) {
      throw const QuoteContextUnavailableException();
    }
    final region = addressRows.single[0] as String;
    if (region.trim().isEmpty ||
        !(await listAvailableRegions()).contains(region)) {
      throw const QuoteContextUnavailableException();
    }
    final storeCount = request.lines.map((line) => line.storeId).toSet().length;
    final quantities = <String, DeliveryFeeQuantity>{
      'storeCount': DeliveryFeeQuantity(
        unitKey: 'storeCount',
        numerator: BigInt.from(storeCount),
        denominator: BigInt.one,
      ),
      'additionalStoreCount': DeliveryFeeQuantity(
        unitKey: 'additionalStoreCount',
        numerator: BigInt.from(storeCount > 0 ? storeCount - 1 : 0),
        denominator: BigInt.one,
      ),
    };
    final atUtc = _utcNow().toUtc();
    final segmentKeys = await _promotionContextProvider.segmentKeysForCustomer(
      customerAccountId,
    );
    final Result firstOrderRows = await _connection.execute(
      Sql.named('''
        SELECT DISTINCT first_order_eligibility_key
        FROM promotion_definition_versions
        WHERE state='approved' AND enabled
          AND first_order_eligibility_key IS NOT NULL
          AND (starts_at < @atUtc OR (starts_at=@atUtc AND include_start))
          AND (ends_at IS NULL OR ends_at > @atUtc OR
               (ends_at=@atUtc AND include_end))
      '''),
      parameters: {'atUtc': atUtc},
    );
    final firstOrderKeys = firstOrderRows
        .map((row) => row[0] as String)
        .toSet();
    final firstOrderEvidence = await _promotionContextProvider
        .firstOrderEvidenceForCustomer(customerAccountId, firstOrderKeys);
    return QuoteTrustedContext(
      atUtc: atUtc,
      regionKey: region,
      feeQuantities: quantities,
      customerSegmentKeys: segmentKeys,
      firstOrderEvidenceByKey: firstOrderEvidence,
      invoiceBasisByStoreBranch: const {},
    );
  }

  @override
  Future<QuoteTrustedContext> resolveInTransaction({
    required Session session,
    required int customerAccountId,
    required QuoteRequest request,
  }) => PostgresQuoteContextProvider(
    session,
    utcNow: _utcNow,
    promotionContextProvider: PostgresCustomerPromotionContextProvider(session),
  ).resolve(customerAccountId: customerAccountId, request: request);
}

/// Read-only adapter for the customer's current points balance.
final class PostgresQuotePointsBalanceProvider
    implements
        QuotePointsBalanceProvider,
        TransactionalQuotePointsBalanceProvider {
  PostgresQuotePointsBalanceProvider(dynamic connection)
    : _loyalty = LoyaltyRepository(connection);

  final LoyaltyRepository _loyalty;

  @override
  Future<BigInt> balanceForCustomer(int customerAccountId) =>
      _loyalty.balanceForCustomer(customerAccountId);

  @override
  Future<BigInt> balanceForCustomerInTransaction({
    required Session session,
    required int customerAccountId,
  }) => LoyaltyRepository(session).balanceForCustomer(customerAccountId);
}
