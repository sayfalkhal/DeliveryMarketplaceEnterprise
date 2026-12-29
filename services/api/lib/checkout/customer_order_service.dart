import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/checkout/checkout_policy_settings_repository.dart';
import 'package:delivery_marketplace_api/checkout/checkout_policy_settings.dart';
import 'package:delivery_marketplace_api/checkout/customer_checkout_repository.dart';
import 'package:delivery_marketplace_api/checkout/order_confirmation_models.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_service.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_service.dart';
import 'package:postgres/postgres.dart';

/// Validates the customer-approved quote and delegates the atomic order,
/// delivery-unit, and immutable event write to the database transaction.
final class CustomerOrderService {
  CustomerOrderService({
    required Connection connection,
    required CustomerCheckoutRepository checkoutRepository,
    required QuoteService quoteService,
    required CheckoutPolicySettingsRepository settingsRepository,
    PromotionCouponService? couponService,
    Future<void> Function()? afterPreflightValidation,
  }) : _connection = connection,
       _checkoutRepository = checkoutRepository,
       _quoteService = quoteService,
       _settingsRepository = settingsRepository,
       _couponService = couponService,
       _afterPreflightValidation = afterPreflightValidation,
       _audit = AuditEventStore(connection);

  final Connection _connection;
  final CustomerCheckoutRepository _checkoutRepository;
  final QuoteService _quoteService;
  final CheckoutPolicySettingsRepository _settingsRepository;
  final PromotionCouponService? _couponService;
  final Future<void> Function()? _afterPreflightValidation;
  final AuditEventStore _audit;

  Future<CustomerOrderConfirmationResult> confirmCustomerOrder(
    int customerAccountId,
    CustomerOrderConfirmationRequest request,
  ) async {
    _validate(customerAccountId, request);
    final requestHash = sha256
        .convert(utf8.encode(jsonEncode(request.toCanonicalJson())))
        .toString();
    final replay = await _findReplay(
      customerAccountId,
      request.idempotencyKey,
      requestHash,
    );
    if (replay != null) return replay;
    final Result alreadyConfirmed = await _connection.execute(
      Sql.named('''
        SELECT order_id FROM customer_orders
        WHERE quote_id=@quoteId AND customer_account_id=@customerId
      '''),
      parameters: {'quoteId': request.quoteId, 'customerId': customerAccountId},
    );
    if (alreadyConfirmed.isNotEmpty) {
      throw const CustomerOrderConflictException('quote_already_confirmed');
    }

    final settings = await _settingsRepository.read();
    if (settings.revision != request.settingsRevision ||
        !settings.cashOnDeliveryCurrencies.contains(
          request.paymentCurrency.name,
        )) {
      throw const CustomerOrderConflictException('settings_changed');
    }
    if ((request.deliveryTiming.mode == CustomerDeliveryTimingMode.immediate &&
            !settings.immediateEnabled) ||
        (request.deliveryTiming.mode == CustomerDeliveryTimingMode.scheduled &&
            !settings.effectiveScheduledEnabled)) {
      throw const CustomerOrderConflictException('delivery_timing_unavailable');
    }
    late final QuoteSnapshot quote;
    late final QuoteValidationResult quoteValidation;
    try {
      quote = await _quoteService.getQuote(
        customerAccountId: customerAccountId,
        quoteId: request.quoteId,
      );
      quoteValidation = await _quoteService.validateQuote(
        customerAccountId: customerAccountId,
        quoteId: request.quoteId,
      );
    } on QuoteNotFoundException {
      throw const CustomerOrderNotFoundException('quote_not_found');
    }
    if (quoteValidation.status != QuoteValidationStatus.current ||
        quote.publicSnapshot.currency != request.paymentCurrency) {
      throw const CustomerOrderConflictException('quote_changed');
    }
    final context = await _checkoutRepository.loadOwnedCart(
      customerAccountId: customerAccountId,
      customerAddressId: request.customerAddressId,
    );
    if (context.cart.version != request.expectedCartVersion ||
        quote.request.customerAddressId != request.customerAddressId) {
      throw const CustomerOrderConflictException('cart_or_address_changed');
    }
    if (context.cart.customLines.isNotEmpty &&
        (request.pricingRequestId == null ||
            request.pricingRequestRevision == null ||
            quote.request.pricingRequestId != request.pricingRequestId ||
            quote.request.pricingRequestRevision !=
                request.pricingRequestRevision ||
            context.cart.customLines
                    .map((line) => line.customLineId)
                    .toSet()
                    .length !=
                quote.request.customLineIds.toSet().length ||
            !context.cart.customLines.every(
              (line) => quote.request.customLineIds.contains(line.customLineId),
            ))) {
      throw const CustomerOrderConflictException('custom_price_changed');
    }
    if (context.cart.customLines.isEmpty && request.pricingRequestId != null) {
      throw const CustomerOrderValidationException('pricing_request_invalid');
    }
    await _afterPreflightValidation?.call();
    try {
      return await _connection.runTx(
        (tx) async {
          // Establish all source locks before the first snapshot-bearing
          // SELECT. SERIALIZABLE fixes its snapshot at that first read.
          await _lockQuoteSources(tx);
          final duplicate = await tx.execute(
            Sql.named('''
          SELECT request_hash, snapshot FROM customer_orders
          WHERE customer_account_id=@customer AND idempotency_key=@key
          FOR UPDATE
        '''),
            parameters: {
              'customer': customerAccountId,
              'key': request.idempotencyKey,
            },
          );
          if (duplicate.isNotEmpty) {
            if (duplicate.single[0] != requestHash) {
              throw const CustomerOrderConflictException(
                'idempotency_key_conflict',
              );
            }
            return _loadReplay(
              tx,
              customerAccountId,
              request.idempotencyKey,
              duplicate.single[1],
            );
          }
          final lockedSettings = await _settingsRepository.readInTransaction(
            tx,
            forShare: true,
          );
          if (lockedSettings.revision != request.settingsRevision ||
              !lockedSettings.cashOnDeliveryCurrencies.contains(
                request.paymentCurrency.name,
              ) ||
              (request.deliveryTiming.mode ==
                      CustomerDeliveryTimingMode.immediate &&
                  !lockedSettings.immediateEnabled) ||
              (request.deliveryTiming.mode ==
                      CustomerDeliveryTimingMode.scheduled &&
                  !lockedSettings.effectiveScheduledEnabled)) {
            throw const CustomerOrderConflictException('settings_changed');
          }
          final cartCheck = await tx.execute(
            Sql.named('''
          SELECT version FROM customer_carts
          WHERE customer_account_id=@customer FOR UPDATE
        '''),
            parameters: {'customer': customerAccountId},
          );
          if (cartCheck.isEmpty ||
              cartCheck.single[0] != request.expectedCartVersion) {
            throw const CustomerOrderConflictException('cart_version_conflict');
          }
          final addressCheck = await tx.execute(
            Sql.named('''
          SELECT address_id, updated_at FROM customer_addresses
          WHERE address_id=@addressId AND customer_account_id=@customer
          FOR SHARE
        '''),
            parameters: {
              'addressId': request.customerAddressId,
              'customer': customerAccountId,
            },
          );
          if (addressCheck.isEmpty) {
            throw const CustomerOrderConflictException('address_changed');
          }
          final contextRow = await tx.execute(
            Sql.named('''
          SELECT customer_cart_version, customer_address_id,
                 checkout_settings_revision, customer_address_updated_at,
                 pricing_request_id, pricing_request_revision
          FROM customer_checkout_quote_context
          WHERE quote_id=@quote AND customer_account_id=@customer
        '''),
            parameters: {
              'quote': request.quoteId,
              'customer': customerAccountId,
            },
          );
          if (contextRow.isEmpty ||
              contextRow.single[0] != request.expectedCartVersion ||
              contextRow.single[1] != request.customerAddressId ||
              contextRow.single[2] != request.settingsRevision ||
              contextRow.single[3] != addressCheck.single[1] ||
              contextRow.single[4] != request.pricingRequestId ||
              contextRow.single[5] != request.pricingRequestRevision) {
            throw const CustomerOrderConflictException('quote_context_changed');
          }
          if (request.pricingRequestId != null &&
              lockedSettings.customItemPricingPolicy.name !=
                  'pending_pricing') {
            throw const CustomerOrderConflictException(
              'custom_pricing_settings_changed',
            );
          }
          if (request.pricingRequestId != null) {
            final pricingRequest = await tx.execute(
              Sql.named('''
              SELECT pricing_request_id FROM customer_checkout_pricing_requests
              WHERE pricing_request_id=@requestId
                AND customer_account_id=@customer
                AND revision=@revision
                AND settings_revision=@settingsRevision
                AND status='priced_waiting_for_customer_quote'
              FOR SHARE
            '''),
              parameters: {
                'requestId': request.pricingRequestId,
                'customer': customerAccountId,
                'revision': request.pricingRequestRevision,
                'settingsRevision': request.settingsRevision,
              },
            );
            if (pricingRequest.isEmpty) {
              throw const CustomerOrderConflictException(
                'custom_pricing_settings_changed',
              );
            }
            await tx.execute(
              Sql.named('''
              SELECT pricing_request_item_id
              FROM customer_checkout_pricing_request_items
              WHERE pricing_request_id=@requestId
              FOR SHARE
            '''),
              parameters: {'requestId': request.pricingRequestId},
            );
          }
          final finalQuoteValidation = await _quoteService
              .validateQuoteInTransaction(
                session: tx,
                customerAccountId: customerAccountId,
                quoteId: request.quoteId,
              );
          if (finalQuoteValidation.status != QuoteValidationStatus.current) {
            throw const CustomerOrderConflictException('quote_changed');
          }
          final couponDraft = await _quoteService
              .couponReservationDraftInTransaction(
                session: tx,
                customerAccountId: customerAccountId,
                quoteId: request.quoteId,
              );
          if (couponDraft != null && _couponService == null) {
            throw const CustomerOrderConflictException('coupon_unavailable');
          }
          final couponUse = couponDraft == null
              ? null
              : await _couponService!.reserveCalculatedUseInTransaction(
                  session: tx,
                  code: couponDraft.code,
                  atUtc: couponDraft.atUtc,
                  idempotencyKey:
                      'customer:$customerAccountId:${request.idempotencyKey}',
                  operationReference:
                      'customer-order:$customerAccountId:${request.idempotencyKey}',
                  promotionVersionId: couponDraft.promotionVersionId,
                  discountByCurrency: couponDraft.discountByCurrency,
                );
          final confirmedCartVersion = await tx.execute(
            Sql.named('''
            SELECT order_id FROM customer_orders
            WHERE customer_account_id=@customer
              AND customer_cart_version=@cartVersion
            LIMIT 1
          '''),
            parameters: {
              'customer': customerAccountId,
              'cartVersion': request.expectedCartVersion,
            },
          );
          if (confirmedCartVersion.isNotEmpty) {
            throw const CustomerOrderConflictException(
              'cart_version_already_confirmed',
            );
          }
          final deliveryTiming = await _resolveTiming(
            request,
            lockedSettings,
            tx,
          );
          final snapshot = <String, Object?>{
            'quote': quote.toJson(),
            'cart': context.cart.toJson(),
            'address': context.address.toJson(),
            'settingsRevision': lockedSettings.revision,
            'paymentMethod': request.paymentMethod.name,
            'paymentCurrency': request.paymentCurrency.name,
            'deliveryTiming': deliveryTiming,
            if (couponUse != null)
              'couponReservation': {
                ...couponUse.toJson(),
                'code': couponDraft!.code,
              },
          };
          final orderRows = await tx.execute(
            Sql.named('''
          INSERT INTO customer_orders
            (customer_account_id, quote_id, idempotency_key, request_hash,
             settings_revision, customer_cart_version, customer_address_id,
             pricing_request_id, pricing_request_revision, snapshot,
             payment_method, payment_currency, payment_status, delivery_mode,
             delivery_at_utc, delivery_at_local, delivery_timezone, status)
          VALUES (@customer, @quote, @key, @hash, @settingsRevision, @cartVersion,
                  @addressId, @pricingRequestId, @pricingRevision, @snapshot::jsonb,
                  @paymentMethod, @currency, 'unpaid', @deliveryMode,
                  @deliveryAtUtc, @deliveryAtLocal, @timezone, 'confirmed')
          RETURNING order_id, created_at
        '''),
            parameters: {
              'customer': customerAccountId,
              'quote': request.quoteId,
              'key': request.idempotencyKey,
              'hash': requestHash,
              'settingsRevision': lockedSettings.revision,
              'cartVersion': request.expectedCartVersion,
              'addressId': request.customerAddressId,
              'pricingRequestId': request.pricingRequestId,
              'pricingRevision': request.pricingRequestRevision,
              'snapshot': jsonEncode(snapshot),
              'paymentMethod': request.paymentMethod.name,
              'currency': request.paymentCurrency.name,
              'deliveryMode': request.deliveryTiming.mode.name,
              'deliveryAtUtc': deliveryTiming['scheduledAtUtc'],
              'deliveryAtLocal': request.deliveryTiming.scheduledAtLocal,
              'timezone': lockedSettings.timezone,
            },
          );
          final orderId = orderRows.single[0] as int;
          final reservedEligibilityKeys = <String>{};
          for (final promotion in quote.publicSnapshot.promotions) {
            final rawKey = promotion['firstOrderEligibilityKey'];
            if (rawKey is! String ||
                rawKey.trim().isEmpty ||
                !reservedEligibilityKeys.add(rawKey)) {
              continue;
            }
            final priorSuccess = await tx.execute(
              Sql.named('''
            SELECT 1 FROM customer_orders
            WHERE customer_account_id=@customer AND status='delivered'
            LIMIT 1
          '''),
              parameters: {'customer': customerAccountId},
            );
            if (priorSuccess.isNotEmpty) {
              throw const CustomerOrderConflictException(
                'first_order_ineligible',
              );
            }
            final priorReservation = await tx.execute(
              Sql.named('''
            SELECT 1 FROM first_order_promotion_reservations
            WHERE customer_account_id=@customer
              AND order_id<>@orderId
              AND status IN ('reserved', 'consumed')
            LIMIT 1
          '''),
              parameters: {'customer': customerAccountId, 'orderId': orderId},
            );
            if (priorReservation.isNotEmpty) {
              throw const CustomerOrderConflictException(
                'first_order_reserved',
              );
            }
            final reserved = await tx.execute(
              Sql.named('''
            INSERT INTO first_order_promotion_reservations
              (customer_account_id, first_order_eligibility_key, order_id)
            VALUES (@customer, @eligibilityKey, @orderId)
            ON CONFLICT DO NOTHING
            RETURNING reservation_id
          '''),
              parameters: {
                'customer': customerAccountId,
                'eligibilityKey': rawKey,
                'orderId': orderId,
              },
            );
            if (reserved.isEmpty) {
              throw const CustomerOrderConflictException(
                'first_order_reserved',
              );
            }
            await tx.execute(
              Sql.named('''
            INSERT INTO first_order_promotion_reservation_events
              (reservation_id, event_key, event_kind, trusted_source)
            VALUES (@reservationId, @eventKey, 'reserved', 'customer_checkout')
          '''),
              parameters: {
                'reservationId': reserved.single[0],
                'eventKey': 'reserve:$orderId:$rawKey',
              },
            );
            await _audit.appendInTransaction(
              tx,
              actorAccountId: customerAccountId,
              operationKey: 'promotion.first_order.reserve',
              resultKey: 'success',
            );
          }
          if (request.pricingRequestId != null) {
            final converted = await tx.execute(
              Sql.named('''
            UPDATE customer_checkout_pricing_requests
            SET status='converted_to_order', converted_order_id=@orderId,
                revision=revision+1, updated_at=now()
            WHERE pricing_request_id=@requestId
              AND customer_account_id=@customer
              AND revision=@revision
              AND status='priced_waiting_for_customer_quote'
              AND NOT EXISTS (
                SELECT 1 FROM customer_checkout_pricing_request_items
                WHERE pricing_request_id=@requestId AND status <> 'priced'
              )
            RETURNING pricing_request_id
          '''),
              parameters: {
                'requestId': request.pricingRequestId,
                'customer': customerAccountId,
                'revision': request.pricingRequestRevision,
                'orderId': orderId,
              },
            );
            if (converted.isEmpty) {
              throw const CustomerOrderConflictException(
                'custom_price_changed',
              );
            }
          }
          final unitRows = await tx.execute(
            Sql.named('''
          INSERT INTO delivery_units (order_id, unit_number, status, snapshot)
          VALUES (@orderId, 1, 'available', @snapshot::jsonb)
          RETURNING delivery_unit_id
        '''),
            parameters: {'orderId': orderId, 'snapshot': jsonEncode(snapshot)},
          );
          await tx.execute(
            Sql.named('''
          INSERT INTO customer_order_events
            (order_id, event_key, event_kind, actor_account_id, event_snapshot)
          VALUES (@orderId, @eventKey, 'confirmed', @customer, @snapshot::jsonb)
        '''),
            parameters: {
              'orderId': orderId,
              'eventKey': 'customer-confirm:$requestHash',
              'customer': customerAccountId,
              'snapshot': jsonEncode({'quoteId': request.quoteId}),
            },
          );
          await _audit.appendInTransaction(
            tx,
            actorAccountId: customerAccountId,
            operationKey: 'customer.orders.confirm',
            resultKey: 'success',
          );
          final order = ConfirmedCustomerOrder(
            orderId: orderId,
            customerAccountId: customerAccountId,
            quoteId: request.quoteId,
            deliveryUnitId: unitRows.single[0] as int,
            status: CustomerOrderStatus.confirmed,
            amountMinor: quote.publicSnapshot.totalMinor.toString(),
            currency: request.paymentCurrency,
            paymentMethod: request.paymentMethod,
            paymentStatus: 'unpaid',
            deliveryTiming: deliveryTiming,
            createdAtUtc: (orderRows.single[1] as DateTime).toUtc(),
            snapshot: snapshot,
          );
          return CustomerOrderConfirmationResult(
            order: order,
            idempotentReplay: false,
          );
        },
        settings: TransactionSettings(
          isolationLevel: IsolationLevel.serializable,
        ),
      );
    } on ServerException catch (error) {
      if (error.code == '40001') {
        final concurrentReplay = await _findReplay(
          customerAccountId,
          request.idempotencyKey,
          requestHash,
        );
        if (concurrentReplay != null) return concurrentReplay;
        throw const CustomerOrderConflictException('quote_changed');
      }
      if (error.code == '23505') {
        final concurrentReplay = await _findReplay(
          customerAccountId,
          request.idempotencyKey,
          requestHash,
        );
        if (concurrentReplay != null) return concurrentReplay;
        final Result confirmedIntent = await _connection.execute(
          Sql.named('''
            SELECT quote_id FROM customer_orders
            WHERE customer_account_id=@customer
              AND customer_cart_version=@cartVersion
          '''),
          parameters: {
            'customer': customerAccountId,
            'cartVersion': request.expectedCartVersion,
          },
        );
        if (confirmedIntent.isNotEmpty &&
            confirmedIntent.single[0] == request.quoteId) {
          throw const CustomerOrderConflictException('quote_already_confirmed');
        }
        if (confirmedIntent.isNotEmpty) {
          throw const CustomerOrderConflictException(
            'cart_version_already_confirmed',
          );
        }
        throw const CustomerOrderConflictException('quote_already_confirmed');
      }
      rethrow;
    }
  }

  Future<void> _lockQuoteSources(dynamic transaction) async {
    // First-order eligibility reads delivered orders as a predicate, including
    // the case where no delivered row exists yet. Serialize that predicate
    // with order writes so it cannot become stale before reservation/commit.
    await transaction.execute(
      'LOCK TABLE customer_orders IN SHARE ROW EXCLUSIVE MODE',
    );
    await transaction.execute('''
      LOCK TABLE
        checkout_policy_settings,
        stores,
        store_branches,
        branch_items,
        catalog_products,
        branch_item_prices,
        delivery_fee_versions,
        fx_rate_versions,
        promotion_definition_versions,
        customer_promotion_segments,
        customer_promotion_segment_memberships,
        loyalty_program_versions,
        loyalty_customer_balances,
        loyalty_ledger_entries,
        merchant_agreement_versions,
        merchant_subscription_versions,
        first_order_promotion_reservations
      IN SHARE MODE
    ''');
    // Acquire both coupon tables before any coupon row lock or transaction
    // snapshot. EXCLUSIVE conflicts with admin reserveUse's ROW SHARE lock, so
    // the admin path cannot hold the coupon row and then block inserting behind
    // this checkout lock (which would deadlock). Once acquired, the next
    // checkout's serializable snapshot starts after the previous reservation.
    await transaction.execute('''
      LOCK TABLE promotion_coupons, promotion_coupon_uses
      IN EXCLUSIVE MODE
    ''');
  }

  Future<CustomerOrderConfirmationResult?> _findReplay(
    int customerId,
    String key,
    String requestHash,
  ) async {
    final Result rows = await _connection.execute(
      Sql.named('''
        SELECT request_hash, snapshot FROM customer_orders
        WHERE customer_account_id=@customer AND idempotency_key=@key
      '''),
      parameters: {'customer': customerId, 'key': key},
    );
    if (rows.isEmpty) return null;
    if (rows.single[0] != requestHash) {
      throw const CustomerOrderConflictException('idempotency_key_conflict');
    }
    return _loadReplay(_connection, customerId, key, rows.single[1]);
  }

  Future<CustomerOrderConfirmationResult> _loadReplay(
    dynamic executor,
    int customerId,
    String key,
    Object? rawSnapshot,
  ) async {
    final Result rows = await executor.execute(
      Sql.named('''
        SELECT order_id, quote_id, payment_currency, payment_method,
               payment_status, delivery_mode, delivery_at_utc, delivery_at_local,
               delivery_timezone, created_at, snapshot
        FROM customer_orders
        WHERE customer_account_id=@customer AND idempotency_key=@key
      '''),
      parameters: {'customer': customerId, 'key': key},
    );
    if (rows.isEmpty) throw const CustomerOrderNotFoundException('not_found');
    final row = rows.single;
    final Result unit = await executor.execute(
      Sql.named('''
        SELECT delivery_unit_id FROM delivery_units WHERE order_id=@orderId
      '''),
      parameters: {'orderId': row[0]},
    );
    if (unit.isEmpty)
      throw const CustomerOrderConflictException('order_corrupt');
    final snapshot = _jsonObject(row[10]);
    final quoteJson = _jsonObject(snapshot['quote']);
    final quote = _jsonObject(quoteJson['quote']);
    final amount = quote['totalMinor'];
    if (amount is! String)
      throw const CustomerOrderConflictException('order_corrupt');
    final timing = <String, Object?>{'mode': row[5]};
    if (row[5] == 'scheduled') {
      timing.addAll({
        'scheduledAtUtc': (row[6] as DateTime).toUtc().toIso8601String(),
        'scheduledAtLocal': row[7],
        'timezone': row[8],
      });
    }
    return CustomerOrderConfirmationResult(
      order: ConfirmedCustomerOrder(
        orderId: row[0] as int,
        customerAccountId: customerId,
        quoteId: row[1] as int,
        deliveryUnitId: unit.single[0] as int,
        status: CustomerOrderStatus.confirmed,
        amountMinor: amount,
        currency: FxCurrency.values.byName(row[2] as String),
        paymentMethod: CustomerPaymentMethod.values.byName(row[3] as String),
        paymentStatus: row[4] as String,
        deliveryTiming: timing,
        createdAtUtc: (row[9] as DateTime).toUtc(),
        snapshot: snapshot,
      ),
      idempotentReplay: true,
    );
  }

  static Map<String, Object?> _jsonObject(Object? value) {
    final decoded = value is String ? jsonDecode(value) : value;
    return decoded is Map ? Map<String, Object?>.from(decoded) : const {};
  }

  Future<Map<String, Object?>> _resolveTiming(
    CustomerOrderConfirmationRequest request,
    CheckoutPolicySettings settings,
    dynamic transaction,
  ) async {
    if (request.deliveryTiming.mode == CustomerDeliveryTimingMode.immediate) {
      return const {'mode': 'immediate'};
    }
    final local = request.deliveryTiming.scheduledAtLocal;
    if (local == null ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$').hasMatch(local) ||
        request.deliveryTiming.timezone != 'Asia/Beirut') {
      throw const CustomerOrderValidationException('invalid_delivery_time');
    }
    final localDateTime = DateTime.tryParse('$local:00');
    if (localDateTime == null) {
      throw const CustomerOrderValidationException('invalid_delivery_time');
    }
    final minuteOfDay = localDateTime.hour * 60 + localDateTime.minute;
    final allowedWindow = settings.windows.any((window) {
      final start = window.startLocal.split(':');
      final end = window.endLocal.split(':');
      final startMinute = int.parse(start[0]) * 60 + int.parse(start[1]);
      final endMinute = int.parse(end[0]) * 60 + int.parse(end[1]);
      return window.weekday == localDateTime.weekday &&
          minuteOfDay >= startMinute &&
          minuteOfDay < endMinute;
    });
    if (!allowedWindow ||
        settings.minimumLeadMinutes == null ||
        settings.maximumBookingDays == null) {
      throw const CustomerOrderConflictException('delivery_window_unavailable');
    }
    final Result rows = await transaction.execute(
      Sql.named('''
        WITH candidates AS (
          SELECT instant
          FROM generate_series(
            (@local::timestamp AT TIME ZONE 'Asia/Beirut') - interval '4 hours',
            (@local::timestamp AT TIME ZONE 'Asia/Beirut') + interval '4 hours',
            interval '1 minute'
          ) AS instant
          WHERE instant AT TIME ZONE 'Asia/Beirut' = @local::timestamp
        )
        SELECT count(*)::INT, min(instant),
               min(instant) >= now() + (@leadMinutes * interval '1 minute'),
               min(instant) <= now() + (@maximumDays * interval '1 day')
        FROM candidates
      '''),
      parameters: {
        'local': local,
        'leadMinutes': settings.minimumLeadMinutes,
        'maximumDays': settings.maximumBookingDays,
      },
    );
    if (rows.isEmpty ||
        rows.single[0] != 1 ||
        rows.single[1] is! DateTime ||
        rows.single[2] != true ||
        rows.single[3] != true) {
      throw const CustomerOrderConflictException('invalid_delivery_time');
    }
    return {
      'mode': 'scheduled',
      'scheduledAtUtc': (rows.single[1] as DateTime).toUtc().toIso8601String(),
      'scheduledAtLocal': local,
      'timezone': 'Asia/Beirut',
    };
  }

  static void _validate(
    int customerId,
    CustomerOrderConfirmationRequest request,
  ) {
    if (customerId <= 0 ||
        request.quoteId <= 0 ||
        request.expectedCartVersion < 0 ||
        request.customerAddressId <= 0 ||
        request.settingsRevision < 0 ||
        !RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
        ).hasMatch(request.idempotencyKey)) {
      throw const CustomerOrderValidationException('invalid_request');
    }
  }
}
