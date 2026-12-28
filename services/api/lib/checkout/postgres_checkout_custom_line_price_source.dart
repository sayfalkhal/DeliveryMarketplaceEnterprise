import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:postgres/postgres.dart';

/// Loads only staff-entered prices for custom lines still owned by the
/// requesting customer and present in the exact cart snapshot that was priced.
final class PostgresCheckoutCustomLinePriceSource
    implements
        QuoteCustomLinePriceSourceProvider,
        TransactionalQuoteCustomLinePriceSourceProvider {
  PostgresCheckoutCustomLinePriceSource(dynamic connection)
    : _connection = connection;

  final dynamic _connection;

  @override
  Future<QuoteCustomLinePriceBundle> load({
    required int customerAccountId,
    required QuoteRequest request,
  }) async {
    final pricingRequestId = request.pricingRequestId;
    final revision = request.pricingRequestRevision;
    final addressId = request.customerAddressId;
    if (customerAccountId <= 0 ||
        pricingRequestId == null ||
        pricingRequestId <= 0 ||
        revision == null ||
        revision <= 0 ||
        addressId == null ||
        addressId <= 0 ||
        request.customLineIds.isEmpty ||
        request.customLineIds.toSet().length != request.customLineIds.length) {
      throw const QuoteValidationException('pricingRequest');
    }

    final Result result = await _connection.execute(
      Sql.named('''
        SELECT pr.pricing_request_id, pr.revision,
               pr.customer_cart_version, pr.customer_address_id,
               pr.report_currency, pr.status,
               i.custom_line_id, i.status, i.unit_price_minor, i.currency,
               i.price_revision, cl.source_store_name, cl.item_description,
               cl.image_id, cl.quantity
        FROM customer_checkout_pricing_requests pr
        JOIN customer_carts cart
          ON cart.customer_account_id = pr.customer_account_id
         AND cart.version = pr.customer_cart_version
        JOIN customer_checkout_pricing_request_items i
          ON i.pricing_request_id = pr.pricing_request_id
        JOIN customer_cart_custom_lines cl
          ON cl.custom_line_id = i.custom_line_id
         AND cl.cart_id = cart.cart_id
         AND cl.customer_account_id = pr.customer_account_id
        WHERE pr.pricing_request_id = @requestId
          AND pr.customer_account_id = @customerId
          AND pr.customer_address_id = @addressId
          AND pr.revision = @revision
          AND pr.report_currency = @reportCurrency
          AND pr.status = 'priced_waiting_for_customer_quote'
          AND (SELECT count(*)
                 FROM customer_checkout_pricing_request_items all_items
                WHERE all_items.pricing_request_id = pr.pricing_request_id)
                = @lineCount
          AND i.status = 'priced'
          AND i.unit_price_minor > 0
        ORDER BY i.custom_line_id
      '''),
      parameters: {
        'requestId': pricingRequestId,
        'customerId': customerAccountId,
        'addressId': addressId,
        'revision': revision,
        'reportCurrency': request.reportCurrency.name,
        'lineCount': request.customLineIds.length,
      },
    );
    if (result.length != request.customLineIds.length) {
      throw const QuotePricingException(QuoteError.conflict);
    }

    final ids = <int>{};
    final lines = <QuotePricedCustomLine>[];
    for (final row in result) {
      final customLineId = row[6] as int;
      final sourceCurrency = FxCurrency.values.where(
        (currency) => currency.name == row[9],
      );
      if (!request.customLineIds.contains(customLineId) ||
          !ids.add(customLineId) ||
          row[5] != 'priced_waiting_for_customer_quote' ||
          sourceCurrency.isEmpty) {
        throw const QuoteSourceUnavailableException();
      }
      lines.add(
        QuotePricedCustomLine(
          customLineId: customLineId,
          sourceStoreName: row[11] as String,
          description: row[12] as String?,
          imageId: row[13] as String?,
          quantity: row[14] as int,
          unitPriceMinor: BigInt.from(row[8] as int),
          currency: sourceCurrency.first,
          priceRevision: row[10] as int,
        ),
      );
    }
    return QuoteCustomLinePriceBundle(
      pricingRequestId: pricingRequestId,
      pricingRequestRevision: revision,
      lines: lines,
    );
  }

  @override
  Future<QuoteCustomLinePriceBundle> loadInTransaction({
    required Session session,
    required int customerAccountId,
    required QuoteRequest request,
  }) =>
      PostgresCheckoutCustomLinePriceSource(session)
          .load(customerAccountId: customerAccountId, request: request);
}
