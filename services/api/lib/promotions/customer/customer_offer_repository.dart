import 'package:delivery_marketplace_api/promotions/customer/customer_offer_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_repository.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:postgres/postgres.dart';

final class CustomerOfferRepository {
  CustomerOfferRepository(Connection connection)
    : _connection = connection,
      _definitions = PromotionDefinitionRepository(connection);

  final Connection _connection;
  final PromotionDefinitionRepository _definitions;

  Future<String?> ownedVisibleRegion({
    required int customerAccountId,
    required int customerAddressId,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT address.delivery_region_key
        FROM customer_addresses address
        WHERE address.address_id = @addressId
          AND address.customer_account_id = @customerAccountId
          AND EXISTS (
            SELECT 1 FROM stores store
            JOIN store_branches branch ON branch.store_id = store.store_id
            WHERE store.status = 'open' AND store.is_visible
              AND branch.is_visible
              AND branch.delivery_zone = address.delivery_region_key
          )
      '''),
      parameters: {
        'addressId': customerAddressId,
        'customerAccountId': customerAccountId,
      },
    );
    return rows.isEmpty ? null : rows.single[0] as String;
  }

  Future<List<PromotionDefinitionVersion>> effectiveDefinitions(
    DateTime atUtc,
  ) => _definitions.listEffectiveApproved(atUtc: atUtc);

  Future<bool> hasVisibleCatalogScope(
    PromotionDefinitionVersion version,
    String regionKey,
  ) async {
    if (version.kind == PromotionKind.buyXGetY) {
      return _hasVisibleBuyXGetYScope(version, regionKey);
    }
    final baseProductId = version.scopeKind == PromotionScopeKind.product
        ? version.scopeRefId
        : null;
    return _hasVisibleProductInScope(
      version: version,
      productId: baseProductId,
      regionKey: regionKey,
    );
  }

  Future<bool> _hasVisibleBuyXGetYScope(
    PromotionDefinitionVersion version,
    String regionKey,
  ) async {
    final buyProductId = version.buyProductId;
    final getProductId = version.getProductId;
    if (buyProductId == null || getProductId == null) return false;
    final rows = await _connection.execute(
      Sql.named('''
        SELECT EXISTS (
          SELECT 1
          FROM stores store
          JOIN store_branches branch ON branch.store_id = store.store_id
          JOIN branch_items buy_item ON buy_item.branch_id = branch.branch_id
          JOIN catalog_products buy_product
            ON buy_product.product_id = buy_item.product_id
          JOIN branch_item_prices buy_price
            ON buy_price.branch_id = buy_item.branch_id
           AND buy_price.product_id = buy_item.product_id
          JOIN branch_items get_item ON get_item.branch_id = branch.branch_id
          JOIN catalog_products get_product
            ON get_product.product_id = get_item.product_id
          JOIN branch_item_prices get_price
            ON get_price.branch_id = get_item.branch_id
           AND get_price.product_id = get_item.product_id
          WHERE store.status = 'open' AND store.is_visible
            AND branch.is_visible AND branch.delivery_zone = @regionKey
            AND buy_item.is_available AND buy_product.is_visible
            AND buy_product.product_id = @buyProductId
            AND get_item.is_available AND get_product.is_visible
            AND get_product.product_id = @getProductId
            AND (
              (@scopeKind = 'store' AND store.store_id = @scopeRefId) OR
              (@scopeKind = 'branch' AND branch.branch_id = @scopeRefId) OR
              (@scopeKind = 'product' AND buy_product.product_id = @scopeRefId)
            )
        )
      '''),
      parameters: {
        'regionKey': regionKey,
        'buyProductId': buyProductId,
        'getProductId': getProductId,
        'scopeKind': version.scopeKind.name,
        'scopeRefId': version.scopeRefId,
      },
    );
    return rows.single[0] == true;
  }

  Future<bool> _hasVisibleProductInScope({
    required PromotionDefinitionVersion version,
    required int? productId,
    required String regionKey,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT EXISTS (
          SELECT 1
          FROM stores store
          JOIN store_branches branch ON branch.store_id = store.store_id
          JOIN branch_items item ON item.branch_id = branch.branch_id
          JOIN catalog_products product ON product.product_id = item.product_id
          JOIN branch_item_prices price
            ON price.branch_id = item.branch_id
           AND price.product_id = item.product_id
          WHERE store.status = 'open' AND store.is_visible
            AND branch.is_visible AND branch.delivery_zone = @regionKey
            AND item.is_available AND product.is_visible
            AND (@productId::BIGINT IS NULL OR product.product_id = @productId)
            AND (
              (@scopeKind = 'store' AND store.store_id = @scopeRefId) OR
              (@scopeKind = 'branch' AND branch.branch_id = @scopeRefId) OR
              (@scopeKind = 'product' AND product.product_id = @scopeRefId)
            )
        )
      '''),
      parameters: {
        'regionKey': regionKey,
        'productId': productId,
        'scopeKind': version.scopeKind.name,
        'scopeRefId': version.scopeRefId,
      },
    );
    return rows.single[0] == true;
  }

  Future<List<CustomerPromotionSegment>> segmentsForStaff({
    required int accountId,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT segment.segment_key
        FROM customer_promotion_segments segment
        INNER JOIN account_resource_scopes scope
          ON scope.resource_key = @resourceKey
         AND scope.record_key = segment.segment_key
         AND scope.account_id = @accountId
        ORDER BY segment.segment_key
      '''),
      parameters: {'resourceKey': _resourceKey, 'accountId': accountId},
    );
    return [for (final row in rows) CustomerPromotionSegment(row[0] as String)];
  }

  Future<void> createSegment({
    required int actorAccountId,
    required String segmentKey,
  }) async {
    await _connection.runTx((transaction) async {
      await transaction.execute(
        Sql.named('''
          INSERT INTO customer_promotion_segments
            (segment_key, created_by_account_id)
          VALUES (@segmentKey, @actorAccountId)
        '''),
        parameters: {
          'segmentKey': segmentKey,
          'actorAccountId': actorAccountId,
        },
      );
      await transaction.execute(
        Sql.named('''
          INSERT INTO account_resource_scopes(account_id, resource_key, record_key)
          VALUES (@actorAccountId, @resourceKey, @segmentKey)
        '''),
        parameters: {
          'actorAccountId': actorAccountId,
          'resourceKey': resourceKey,
          'segmentKey': segmentKey,
        },
      );
      await AuditEventStore(_connection).appendInTransaction(
        transaction,
        actorAccountId: actorAccountId,
        operationKey: 'admin.customer_promotion_segments.create',
        resultKey: 'success',
      );
    });
  }

  Future<bool> addMember({
    required int actorAccountId,
    required String segmentKey,
    required int customerAccountId,
  }) async => _connection.runTx((transaction) async {
    final customerRows = await transaction.execute(
      Sql.named('''
        SELECT account.account_id
        FROM accounts account
        JOIN roles role ON role.role_id = account.role_id
        WHERE account.account_id = @customerAccountId
          AND role.role_key = 'customer'
      '''),
      parameters: {'customerAccountId': customerAccountId},
    );
    if (customerRows.isEmpty) return false;
    final inserted = await transaction.execute(
      Sql.named('''
        INSERT INTO customer_promotion_segment_memberships
          (segment_key, customer_account_id, assigned_by_account_id)
        VALUES (@segmentKey, @customerAccountId, @actorAccountId)
        ON CONFLICT (segment_key, customer_account_id) DO NOTHING
        RETURNING customer_account_id
      '''),
      parameters: {
        'segmentKey': segmentKey,
        'customerAccountId': customerAccountId,
        'actorAccountId': actorAccountId,
      },
    );
    await AuditEventStore(_connection).appendInTransaction(
      transaction,
      actorAccountId: actorAccountId,
      subjectAccountId: customerAccountId,
      operationKey: 'admin.customer_promotion_segments.assign',
      resultKey: inserted.isEmpty ? 'failure' : 'success',
    );
    return inserted.isNotEmpty;
  });

  Future<bool> removeMember({
    required int actorAccountId,
    required String segmentKey,
    required int customerAccountId,
  }) async => _connection.runTx((transaction) async {
    final deleted = await transaction.execute(
      Sql.named('''
        DELETE FROM customer_promotion_segment_memberships
        WHERE segment_key = @segmentKey
          AND customer_account_id = @customerAccountId
        RETURNING customer_account_id
      '''),
      parameters: {
        'segmentKey': segmentKey,
        'customerAccountId': customerAccountId,
      },
    );
    await AuditEventStore(_connection).appendInTransaction(
      transaction,
      actorAccountId: actorAccountId,
      subjectAccountId: customerAccountId,
      operationKey: 'admin.customer_promotion_segments.remove',
      resultKey: deleted.isEmpty ? 'failure' : 'success',
    );
    return deleted.isNotEmpty;
  });

  static const resourceKey = 'customer.promotion.segment';
  static const _resourceKey = resourceKey;
}
