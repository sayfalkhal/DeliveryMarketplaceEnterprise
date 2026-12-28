import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/checkout/checkout_policy_settings_repository.dart';
import 'package:delivery_marketplace_api/checkout/order_confirmation_models.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:postgres/postgres.dart';

final class CheckoutPricingRequestService {
  CheckoutPricingRequestService({
    required Connection connection,
    required AuthorizationService authorization,
    required CheckoutPolicySettingsRepository settingsRepository,
  }) : _connection = connection,
       _authorization = authorization,
       _settingsRepository = settingsRepository,
       _audit = AuditEventStore(connection);

  static const customerReadAuditKey = 'customer.checkout.pricing_requests.read';
  static const createAuditKey = 'customer.checkout.pricing_requests.create';
  static const staffListAuditKey = 'admin.checkout.custom_item_prices.list';
  static const staffSetAuditKey = 'admin.checkout.custom_item_prices.set';
  static const _staffScreenKey = 'admin.checkout.custom_item_prices';
  static const _staffResourceKey = 'checkout.pending_pricing_request';
  static const _queueKey = 'queue';

  final Connection _connection;
  final AuthorizationService _authorization;
  final CheckoutPolicySettingsRepository _settingsRepository;
  final AuditEventStore _audit;

  Future<CheckoutPricingRequestResult> create(
    int customerAccountId,
    CheckoutPricingRequestCreateRequest request,
  ) async {
    if (customerAccountId <= 0 ||
        request.expectedCartVersion < 0 ||
        request.customerAddressId <= 0 ||
        request.customLineIds.isEmpty ||
        request.customLineIds.any((id) => id <= 0) ||
        request.customLineIds.toSet().length != request.customLineIds.length ||
        request.idempotencyKey.trim().isEmpty ||
        request.idempotencyKey.length > 200) {
      throw const CustomerOrderValidationException('invalid_request');
    }
    final settings = await _settingsRepository.read();
    if (settings.customItemPricingPolicy.name != 'pending_pricing') {
      throw const CustomerOrderConflictException('custom_pricing_disabled');
    }
    final canonical = jsonEncode({
      ...request.toCanonicalJson(),
      'customLineIds': request.customLineIds.toList()..sort(),
    });
    final requestHash = sha256.convert(utf8.encode(canonical)).toString();
    try {
      final result = await _connection.runTx((tx) async {
        final lockedSettings = await _settingsRepository.readInTransaction(
          tx,
          forShare: true,
        );
        if (lockedSettings.customItemPricingPolicy.name != 'pending_pricing') {
          throw const CustomerOrderConflictException('custom_pricing_disabled');
        }
        final existing = await tx.execute(
          Sql.named('''
            SELECT pricing_request_id, request_hash, settings_revision
            FROM customer_checkout_pricing_requests
            WHERE customer_account_id=@customerId AND idempotency_key=@key
            FOR UPDATE
          '''),
          parameters: {
            'customerId': customerAccountId,
            'key': request.idempotencyKey,
          },
        );
        if (existing.isNotEmpty) {
          if (existing.single[1] != requestHash) {
            throw const CustomerOrderConflictException(
              'idempotency_key_conflict',
            );
          }
          if (existing.single[2] != lockedSettings.revision) {
            throw const CustomerOrderConflictException(
              'custom_pricing_settings_changed',
            );
          }
          return CheckoutPricingRequestResult(
            request: await _read(tx, existing.single[0] as int),
            idempotentReplay: true,
          );
        }
        final rows = await tx.execute(
          Sql.named('''
            SELECT cart.cart_id, cart.version, address.address_id
            FROM customer_carts cart
            JOIN customer_addresses address
              ON address.customer_account_id=cart.customer_account_id
            WHERE cart.customer_account_id=@customerId
              AND cart.version=@cartVersion
              AND address.address_id=@addressId
            FOR UPDATE OF cart
          '''),
          parameters: {
            'customerId': customerAccountId,
            'cartVersion': request.expectedCartVersion,
            'addressId': request.customerAddressId,
          },
        );
        if (rows.isEmpty) {
          throw const CustomerOrderConflictException('cart_or_address_changed');
        }
        final cartId = rows.single[0] as int;
        final customRows = await tx.execute(
          Sql.named('''
            SELECT custom_line_id, source_store_name, item_description,
                   image_id, quantity, customer_note
            FROM customer_cart_custom_lines
            WHERE cart_id=@cartId AND customer_account_id=@customerId
              AND custom_line_id=ANY(@lineIds)
            ORDER BY custom_line_id
          '''),
          parameters: {
            'cartId': cartId,
            'customerId': customerAccountId,
            'lineIds': request.customLineIds,
          },
        );
        if (customRows.length != request.customLineIds.length) {
          throw const CustomerOrderConflictException('custom_lines_changed');
        }
        final insert = await tx.execute(
          Sql.named('''
            INSERT INTO customer_checkout_pricing_requests
              (customer_account_id, customer_cart_version, customer_address_id,
               report_currency, settings_revision, idempotency_key, request_hash,
               request_snapshot)
            VALUES (@customerId, @cartVersion, @addressId, @currency,
                    @settingsRevision, @key, @hash, @snapshot::jsonb)
            RETURNING pricing_request_id
          '''),
          parameters: {
            'customerId': customerAccountId,
            'cartVersion': request.expectedCartVersion,
            'addressId': request.customerAddressId,
            'currency': request.reportCurrency.name,
            'settingsRevision': lockedSettings.revision,
            'key': request.idempotencyKey,
            'hash': requestHash,
            'snapshot': jsonEncode({
              'customLineIds': request.customLineIds,
              'customLines': [
                for (final row in customRows)
                  {
                    'customLineId': row[0],
                    'sourceStoreName': row[1],
                    'description': row[2],
                    'imageId': row[3],
                    'quantity': row[4],
                    'customerNote': row[5],
                  },
              ],
            }),
          },
        );
        final id = insert.single[0] as int;
        for (final row in customRows) {
          await tx.execute(
            Sql.named('''
              INSERT INTO customer_checkout_pricing_request_items
                (pricing_request_id, custom_line_id, item_snapshot)
              VALUES (@requestId, @lineId, @snapshot::jsonb)
            '''),
            parameters: {
              'requestId': id,
              'lineId': row[0],
              'snapshot': jsonEncode({
                'customLineId': row[0],
                'sourceStoreName': row[1],
                'description': row[2],
                'imageId': row[3],
                'quantity': row[4],
              }),
            },
          );
        }
        await _audit.appendInTransaction(
          tx,
          actorAccountId: customerAccountId,
          operationKey: createAuditKey,
          resultKey: 'success',
        );
        return CheckoutPricingRequestResult(
          request: await _read(tx, id),
          idempotentReplay: false,
        );
      });
      return result;
    } on ServerException catch (error) {
      if (error.code == '23505') {
        final Result existing = await _connection.execute(
          Sql.named('''
            SELECT pricing_request_id, request_hash
            FROM customer_checkout_pricing_requests
            WHERE customer_account_id=@customerId AND idempotency_key=@key
          '''),
          parameters: {
            'customerId': customerAccountId,
            'key': request.idempotencyKey,
          },
        );
        if (existing.isNotEmpty) {
          if (existing.single[1] != requestHash) {
            throw const CustomerOrderConflictException(
              'idempotency_key_conflict',
            );
          }
          await _audit.append(
            actorAccountId: customerAccountId,
            operationKey: createAuditKey,
            resultKey: 'success',
          );
          return CheckoutPricingRequestResult(
            request: await _read(_connection, existing.single[0] as int),
            idempotentReplay: true,
          );
        }
      }
      await _audit.append(
        actorAccountId: customerAccountId,
        operationKey: createAuditKey,
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<CheckoutPricingRequestSnapshot> readForCustomer(
    int customerAccountId,
    int requestId,
  ) async {
    if (customerAccountId <= 0 || requestId <= 0) {
      throw const CustomerOrderValidationException('invalid_request');
    }
    try {
      final Result rows = await _connection.execute(
        Sql.named('''
          SELECT pricing_request_id FROM customer_checkout_pricing_requests
          WHERE pricing_request_id=@requestId AND customer_account_id=@customerId
        '''),
        parameters: {'requestId': requestId, 'customerId': customerAccountId},
      );
      if (rows.isEmpty) throw const CustomerOrderNotFoundException('not_found');
      final result = await _read(_connection, requestId);
      await _audit.append(
        actorAccountId: customerAccountId,
        operationKey: customerReadAuditKey,
        resultKey: 'success',
      );
      return result;
    } catch (_) {
      await _audit.append(
        actorAccountId: customerAccountId,
        operationKey: customerReadAuditKey,
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<List<CheckoutPricingRequestSnapshot>> listForStaff({
    required int actorAccountId,
    required String status,
  }) async {
    _validateStatus(status);
    await _requireScope(actorAccountId, AuthorizationAction.view, _queueKey);
    try {
      final Result ids = await _connection.execute(
        Sql.named('''
          SELECT pricing_request_id FROM customer_checkout_pricing_requests
          WHERE status=@status ORDER BY created_at, pricing_request_id
        '''),
        parameters: {'status': status},
      );
      final values = <CheckoutPricingRequestSnapshot>[];
      for (final row in ids) {
        values.add(await _read(_connection, row[0] as int));
      }
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: staffListAuditKey,
        resultKey: 'success',
      );
      return values;
    } catch (_) {
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: staffListAuditKey,
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<CheckoutPricingRequestSnapshot> setPrice({
    required int actorAccountId,
    required int requestId,
    required int customLineId,
    required int expectedRevision,
    required BigInt unitPriceMinor,
    required FxCurrency currency,
  }) async {
    if (requestId <= 0 ||
        customLineId <= 0 ||
        expectedRevision < 0 ||
        unitPriceMinor <= BigInt.zero ||
        unitPriceMinor > BigInt.parse('9223372036854775807')) {
      throw const CustomerOrderValidationException('invalid_price');
    }
    await _requireScope(
      actorAccountId,
      AuthorizationAction.edit,
      '$requestId',
      allowQueue: true,
    );
    try {
      final updated = await _connection.runTx((tx) async {
        final lockedSettings = await _settingsRepository.readInTransaction(
          tx,
          forShare: true,
        );
        final scoped = await _hasLockedScope(
          tx,
          actorAccountId,
          AuthorizationAction.edit,
          '$requestId',
          allowQueue: true,
        );
        if (!scoped) {
          await _audit.appendInTransaction(
            tx,
            actorAccountId: actorAccountId,
            operationKey: staffSetAuditKey,
            resultKey: 'denied',
          );
          return null;
        }
        final rows = await tx.execute(
          Sql.named('''
            SELECT pricing_request_id, revision, status, settings_revision
            FROM customer_checkout_pricing_requests
            WHERE pricing_request_id=@requestId FOR UPDATE
          '''),
          parameters: {'requestId': requestId},
        );
        if (rows.isEmpty)
          throw const CustomerOrderNotFoundException('not_found');
        final row = rows.single;
        if (row[1] != expectedRevision || row[2] != 'pending_pricing') {
          throw const CustomerOrderConflictException('revision_conflict');
        }
        if (row[3] != lockedSettings.revision ||
            lockedSettings.customItemPricingPolicy.name != 'pending_pricing') {
          throw const CustomerOrderConflictException(
            'custom_pricing_settings_changed',
          );
        }
        final itemRows = await tx.execute(
          Sql.named('''
            UPDATE customer_checkout_pricing_request_items
            SET status='priced', unit_price_minor=@price, currency=@currency,
                price_revision=price_revision+1, priced_by_account_id=@actor,
                priced_at=now()
            WHERE pricing_request_id=@requestId AND custom_line_id=@lineId
            RETURNING pricing_request_item_id, price_revision
          '''),
          parameters: {
            'price': unitPriceMinor.toInt(),
            'currency': currency.name,
            'actor': actorAccountId,
            'requestId': requestId,
            'lineId': customLineId,
          },
        );
        if (itemRows.isEmpty)
          throw const CustomerOrderNotFoundException('line_not_found');
        final allPriced = await tx.execute(
          Sql.named('''
            SELECT count(*) FILTER (WHERE status='priced'), count(*)
            FROM customer_checkout_pricing_request_items
            WHERE pricing_request_id=@requestId
          '''),
          parameters: {'requestId': requestId},
        );
        final isComplete = allPriced.single[0] == allPriced.single[1];
        await tx.execute(
          Sql.named('''
            UPDATE customer_checkout_pricing_requests
            SET revision=revision+1,
                status=CASE WHEN @complete THEN 'priced_waiting_for_customer_quote'
                            ELSE status END,
                updated_at=now()
            WHERE pricing_request_id=@requestId
          '''),
          parameters: {'complete': isComplete, 'requestId': requestId},
        );
        await tx.execute(
          Sql.named('''
            INSERT INTO customer_checkout_pricing_request_item_price_history
              (pricing_request_item_id, price_revision, unit_price_minor, currency,
               priced_by_account_id)
            VALUES (@itemId, @priceRevision, @price, @currency, @actor)
          '''),
          parameters: {
            'itemId': itemRows.single[0],
            'priceRevision': itemRows.single[1],
            'price': unitPriceMinor.toInt(),
            'currency': currency.name,
            'actor': actorAccountId,
          },
        );
        await _audit.appendInTransaction(
          tx,
          actorAccountId: actorAccountId,
          operationKey: staffSetAuditKey,
          resultKey: 'success',
        );
        return _read(tx, requestId);
      });
      if (updated == null) throw const CustomerOrderAuthorizationException();
      return updated;
    } on CustomerOrderAuthorizationException {
      rethrow;
    } catch (_) {
      await _audit.append(
        actorAccountId: actorAccountId,
        operationKey: staffSetAuditKey,
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  Future<void> _requireScope(
    int actor,
    AuthorizationAction action,
    String key, {
    bool allowQueue = false,
  }) async {
    final exactAllowed =
        actor > 0 &&
        await _authorization.allowsRecordAction(
          accountId: actor,
          screenKey: _staffScreenKey,
          action: action,
          resourceKey: _staffResourceKey,
          recordKey: key,
        );
    final queueAllowed =
        allowQueue &&
        actor > 0 &&
        await _authorization.allowsRecordAction(
          accountId: actor,
          screenKey: _staffScreenKey,
          action: action,
          resourceKey: _staffResourceKey,
          recordKey: _queueKey,
        );
    if (!exactAllowed && !queueAllowed) {
      if (actor > 0)
        await _audit.append(
          actorAccountId: actor,
          operationKey: action == AuthorizationAction.view
              ? staffListAuditKey
              : staffSetAuditKey,
          resultKey: 'denied',
        );
      throw const CustomerOrderAuthorizationException();
    }
  }

  Future<bool> _hasLockedScope(
    dynamic tx,
    int actor,
    AuthorizationAction action,
    String recordKey, {
    required bool allowQueue,
  }) async {
    final rows = await tx.execute(
      Sql.named('''
        SELECT 1
        FROM accounts a
        JOIN roles r ON r.role_id=a.role_id
        JOIN role_permission_grants g ON g.role_id=r.role_id
        JOIN permissions p ON p.permission_id=g.permission_id
        JOIN account_resource_scopes s ON s.account_id=a.account_id
        WHERE a.account_id=@actor
          AND p.screen_key=@screen AND p.action_key=@action
          AND s.resource_key=@resource
          AND s.record_key IN (@recordKey, @queueKey)
        LIMIT 1
        FOR SHARE OF a, r, g, p, s
      '''),
      parameters: {
        'actor': actor,
        'screen': _staffScreenKey,
        'action': action.name,
        'resource': _staffResourceKey,
        'recordKey': recordKey,
        'queueKey': allowQueue ? _queueKey : recordKey,
      },
    );
    return rows.isNotEmpty;
  }

  Future<CheckoutPricingRequestSnapshot> _read(
    dynamic executor,
    int requestId,
  ) async {
    final Result rows = await executor.execute(
      Sql.named('''
        SELECT pricing_request_id, customer_account_id, status, revision,
               customer_cart_version, customer_address_id, report_currency,
               converted_order_id, created_at, updated_at
        FROM customer_checkout_pricing_requests WHERE pricing_request_id=@id
      '''),
      parameters: {'id': requestId},
    );
    if (rows.isEmpty) throw const CustomerOrderNotFoundException('not_found');
    final parent = rows.single;
    final Result items = await executor.execute(
      Sql.named('''
        SELECT custom_line_id, status, unit_price_minor, currency,
               price_revision, priced_at
        FROM customer_checkout_pricing_request_items
        WHERE pricing_request_id=@id ORDER BY custom_line_id
      '''),
      parameters: {'id': requestId},
    );
    return CheckoutPricingRequestSnapshot(
      requestId: parent[0] as int,
      customerAccountId: parent[1] as int,
      status: CheckoutPricingRequestStatus.values.byName(parent[2] as String),
      revision: parent[3] as int,
      customerCartVersion: parent[4] as int,
      customerAddressId: parent[5] as int,
      reportCurrency: FxCurrency.values.byName(parent[6] as String),
      orderId: parent[7] as int?,
      createdAtUtc: (parent[8] as DateTime).toUtc(),
      updatedAtUtc: (parent[9] as DateTime).toUtc(),
      customLines: [
        for (final item in items)
          CheckoutPricingRequestItem(
            customLineId: item[0] as int,
            pricingStatus: CheckoutPricingRequestItemStatus.values.byName(
              item[1] as String,
            ),
            unitPriceMinor: item[2] == null
                ? null
                : (item[2] as int).toString(),
            currency: item[3] == null
                ? null
                : FxCurrency.values.byName(item[3] as String),
            priceRevision: item[4] as int,
            pricedAtUtc: (item[5] as DateTime?)?.toUtc(),
          ),
      ],
    );
  }

  static void _validateStatus(String status) {
    if (!CheckoutPricingRequestStatus.values.any(
      (value) => value.name == status,
    )) {
      throw const CustomerOrderValidationException('invalid_status');
    }
  }
}
