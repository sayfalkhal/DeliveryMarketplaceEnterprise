import 'package:delivery_marketplace_api/promotions/customer/customer_offer_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_repository.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:postgres/postgres.dart';

final class CustomerOfferRepository {
  CustomerOfferRepository(
    Connection connection, {
    required String targetAccountResourceKey,
  }) : _connection = connection,
       _definitions = PromotionDefinitionRepository(connection),
       _targetAccountResourceKey = targetAccountResourceKey;

  final Connection _connection;
  final PromotionDefinitionRepository _definitions;
  final String _targetAccountResourceKey;

  String get targetAccountResourceKey => _targetAccountResourceKey;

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

  Future<CustomerOfferCatalogTarget?> visibleCatalogScope(
    PromotionDefinitionVersion version,
    String regionKey,
  ) async {
    final isBuyXGetY = version.kind == PromotionKind.buyXGetY;
    if (isBuyXGetY &&
        (version.buyProductId == null || version.getProductId == null)) {
      return null;
    }
    final rows = await _connection.execute(
      Sql.named('''
        SELECT CASE @scopeKind
                 WHEN 'product' THEN scope_product.product_id
                 WHEN 'store' THEN scope_store.store_id
                 ELSE scope_branch.branch_id
               END,
               CASE WHEN @scopeKind = 'product'
                    THEN scope_product.name_ar ELSE scope_store.name_ar END,
               CASE WHEN @scopeKind = 'product'
                    THEN scope_product.name_en ELSE scope_store.name_en END,
               CASE WHEN @scopeKind = 'branch'
                    THEN scope_branch.address ELSE NULL END
        FROM stores scope_store
        JOIN store_branches scope_branch
          ON scope_branch.store_id = scope_store.store_id
        LEFT JOIN catalog_products scope_product
          ON scope_product.product_id = @scopeRefId
        WHERE scope_store.status = 'open' AND scope_store.is_visible
          AND scope_branch.is_visible
          AND scope_branch.delivery_zone = @regionKey
          AND ((@scopeKind = 'store' AND scope_store.store_id = @scopeRefId) OR
               (@scopeKind = 'branch' AND scope_branch.branch_id = @scopeRefId) OR
               (@scopeKind = 'product' AND scope_product.is_visible AND EXISTS (
                 SELECT 1 FROM branch_items item
                 JOIN branch_item_prices price
                   ON price.branch_id=item.branch_id AND price.product_id=item.product_id
                 WHERE item.branch_id=scope_branch.branch_id
                   AND item.product_id=scope_product.product_id AND item.is_available
               )))
          AND EXISTS (
          SELECT 1
          FROM stores store
          JOIN store_branches branch ON branch.store_id = store.store_id
          JOIN branch_items item ON item.branch_id = branch.branch_id
          JOIN catalog_products product ON product.product_id = item.product_id
          JOIN branch_item_prices price
            ON price.branch_id = item.branch_id AND price.product_id = item.product_id
          WHERE store.status = 'open' AND store.is_visible
            AND branch.is_visible AND branch.delivery_zone = @regionKey
            AND item.is_available AND product.is_visible
            AND ((@scopeKind = 'store' AND store.store_id = @scopeRefId) OR
                 (@scopeKind = 'branch' AND branch.branch_id = @scopeRefId) OR
                 (@scopeKind = 'product' AND product.product_id = @scopeRefId))
            AND (NOT @isBuyXGetY OR EXISTS (
              SELECT 1 FROM branch_items buy_item
              JOIN catalog_products buy_product
                ON buy_product.product_id=buy_item.product_id
              JOIN branch_item_prices buy_price
                ON buy_price.branch_id=buy_item.branch_id
               AND buy_price.product_id=buy_item.product_id
              JOIN branch_items get_item ON get_item.branch_id=buy_item.branch_id
              JOIN catalog_products get_product
                ON get_product.product_id=get_item.product_id
              JOIN branch_item_prices get_price
                ON get_price.branch_id=get_item.branch_id
               AND get_price.product_id=get_item.product_id
              WHERE buy_item.branch_id=branch.branch_id
                AND buy_item.product_id=@buyProductId AND buy_item.is_available
                AND buy_product.is_visible
                AND get_item.product_id=@getProductId AND get_item.is_available
                AND get_product.is_visible
            ))
          )
        ORDER BY scope_branch.branch_id
        LIMIT 1
      '''),
      parameters: {
        'regionKey': regionKey,
        'buyProductId': version.buyProductId,
        'getProductId': version.getProductId,
        'isBuyXGetY': isBuyXGetY,
        'scopeKind': version.scopeKind.name,
        'scopeRefId': version.scopeRefId,
      },
    );
    if (rows.isEmpty) return null;
    return CustomerOfferCatalogTarget(
      kind: version.scopeKind.name,
      refId: rows.single[0] as int,
      nameAr: rows.single[1] as String,
      nameEn: rows.single[2] as String,
      address: rows.single[3] as String?,
    );
  }

  Future<CustomerOfferBuyXGetYTargets?> visibleBuyXGetYTargets({
    required PromotionDefinitionVersion version,
    required String regionKey,
  }) async {
    if (version.buyProductId == null || version.getProductId == null) {
      return null;
    }
    final rows = await _connection.execute(
      Sql.named('''
        SELECT buy_product.product_id,buy_product.name_ar,buy_product.name_en,
               get_product.product_id,get_product.name_ar,get_product.name_en
        FROM stores store
        JOIN store_branches branch ON branch.store_id = store.store_id
        JOIN branch_items buy_item ON buy_item.branch_id=branch.branch_id
        JOIN catalog_products buy_product
          ON buy_product.product_id=buy_item.product_id
        JOIN branch_item_prices buy_price
          ON buy_price.branch_id=buy_item.branch_id
         AND buy_price.product_id=buy_item.product_id
        JOIN branch_items get_item ON get_item.branch_id=branch.branch_id
        JOIN catalog_products get_product
          ON get_product.product_id=get_item.product_id
        JOIN branch_item_prices get_price
          ON get_price.branch_id=get_item.branch_id
         AND get_price.product_id=get_item.product_id
        WHERE store.status = 'open' AND store.is_visible
          AND branch.is_visible AND branch.delivery_zone = @regionKey
          AND buy_item.is_available AND buy_product.is_visible
          AND get_item.is_available AND get_product.is_visible
          AND buy_product.product_id=@buyProductId
          AND get_product.product_id=@getProductId
          AND ((@scopeKind = 'store' AND store.store_id = @scopeRefId) OR
               (@scopeKind = 'branch' AND branch.branch_id = @scopeRefId) OR
               (@scopeKind = 'product' AND buy_product.product_id = @scopeRefId))
        ORDER BY branch.branch_id
        LIMIT 1
      '''),
      parameters: {
        'regionKey': regionKey,
        'buyProductId': version.buyProductId,
        'getProductId': version.getProductId,
        'scopeKind': version.scopeKind.name,
        'scopeRefId': version.scopeRefId,
      },
    );
    if (rows.isEmpty) return null;
    return CustomerOfferBuyXGetYTargets(
      buyProduct: CustomerOfferCatalogTarget(
        kind: 'product',
        refId: rows.single[0] as int,
        nameAr: rows.single[1] as String,
        nameEn: rows.single[2] as String,
      ),
      getProduct: CustomerOfferCatalogTarget(
        kind: 'product',
        refId: rows.single[3] as int,
        nameAr: rows.single[4] as String,
        nameEn: rows.single[5] as String,
      ),
    );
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
    if (!await _hasMutationAuthorization(
      transaction,
      actorAccountId: actorAccountId,
      segmentKey: segmentKey,
      customerAccountId: customerAccountId,
    )) {
      return false;
    }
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
    final event = await AuditEventStore(_connection).appendInTransaction(
      transaction,
      actorAccountId: actorAccountId,
      subjectAccountId: customerAccountId,
      operationKey: 'admin.customer_promotion_segments.assign',
      resultKey: inserted.isEmpty ? 'failure' : 'success',
    );
    if (inserted.isNotEmpty) {
      await _appendMembershipEvent(
        transaction,
        segmentKey: segmentKey,
        customerAccountId: customerAccountId,
        actorAccountId: actorAccountId,
        actionKey: 'add',
        auditEventId: event.eventId,
      );
    }
    return inserted.isNotEmpty;
  });

  Future<bool> removeMember({
    required int actorAccountId,
    required String segmentKey,
    required int customerAccountId,
  }) async => _connection.runTx((transaction) async {
    if (!await _hasMutationAuthorization(
      transaction,
      actorAccountId: actorAccountId,
      segmentKey: segmentKey,
      customerAccountId: customerAccountId,
    )) {
      return false;
    }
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
    final event = await AuditEventStore(_connection).appendInTransaction(
      transaction,
      actorAccountId: actorAccountId,
      subjectAccountId: customerAccountId,
      operationKey: 'admin.customer_promotion_segments.remove',
      resultKey: deleted.isEmpty ? 'failure' : 'success',
    );
    if (deleted.isNotEmpty) {
      await _appendMembershipEvent(
        transaction,
        segmentKey: segmentKey,
        customerAccountId: customerAccountId,
        actorAccountId: actorAccountId,
        actionKey: 'remove',
        auditEventId: event.eventId,
      );
    }
    return deleted.isNotEmpty;
  });

  /// Rechecks authorization while holding share locks on the permission and
  /// scope rows so revocation cannot race the membership mutation.
  Future<bool> _hasMutationAuthorization(
    TxSession transaction, {
    required int actorAccountId,
    required String segmentKey,
    required int customerAccountId,
  }) async {
    final rows = await transaction.execute(
      Sql.named('''
        SELECT 1
        FROM accounts actor
        JOIN roles actor_role ON actor_role.role_id = actor.role_id
        JOIN role_permission_grants grant_row
          ON grant_row.role_id = actor_role.role_id
        JOIN permissions permission
          ON permission.permission_id = grant_row.permission_id
        JOIN customer_promotion_segments segment
          ON segment.segment_key = @segmentKey
        JOIN account_resource_scopes segment_scope
          ON segment_scope.account_id = actor.account_id
         AND segment_scope.resource_key = @segmentResourceKey
         AND segment_scope.record_key = segment.segment_key
        JOIN account_resource_scopes target_scope
          ON target_scope.account_id = actor.account_id
         AND target_scope.resource_key = @targetAccountResourceKey
         AND target_scope.record_key = @customerAccountKey
        JOIN accounts customer ON customer.account_id = @customerAccountId
        JOIN roles customer_role ON customer_role.role_id = customer.role_id
        WHERE actor.account_id = @actorAccountId
          AND actor_role.is_staff_role
          AND permission.screen_key = @screenKey
          AND permission.action_key = 'edit'
          AND customer_role.role_key = 'customer'
        FOR SHARE OF actor, actor_role, grant_row, permission,
                    segment, segment_scope, target_scope, customer,
                    customer_role
      '''),
      parameters: {
        'actorAccountId': actorAccountId,
        'segmentKey': segmentKey,
        'segmentResourceKey': resourceKey,
        'targetAccountResourceKey': _targetAccountResourceKey,
        'customerAccountKey': customerAccountId.toString(),
        'customerAccountId': customerAccountId,
        'screenKey': 'admin.customer-promotion-segments',
      },
    );
    return rows.isNotEmpty;
  }

  Future<void> _appendMembershipEvent(
    TxSession transaction, {
    required String segmentKey,
    required int customerAccountId,
    required int actorAccountId,
    required String actionKey,
    required int auditEventId,
  }) async {
    await transaction.execute(
      Sql.named('''
        INSERT INTO customer_promotion_segment_membership_events
          (segment_key, customer_account_id, actor_account_id,
           action_key, audit_event_id)
        VALUES (@segmentKey, @customerAccountId, @actorAccountId,
                @actionKey, @auditEventId)
      '''),
      parameters: {
        'segmentKey': segmentKey,
        'customerAccountId': customerAccountId,
        'actorAccountId': actorAccountId,
        'actionKey': actionKey,
        'auditEventId': auditEventId,
      },
    );
  }

  static const resourceKey = 'customer.promotion.segment';
  static const _resourceKey = resourceKey;
}
