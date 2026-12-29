import 'dart:convert';

import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:postgres/postgres.dart';

final class PromotionDefinitionRepository {
  PromotionDefinitionRepository(dynamic connection)
    : _connection = connection,
      _auditEvents = AuditEventStore(connection);

  static const resourceKey = 'promotion.definition.version';

  final dynamic _connection;
  final AuditEventStore _auditEvents;

  Future<T> transaction<T>(Future<T> Function(TxSession transaction) action) =>
      _connection.runTx<T>(action);

  Future<List<PromotionDefinitionVersion>> listVisible({
    required int actorAccountId,
  }) async {
    final Result rows = await _connection.execute(
      Sql.named('''
        SELECT ${_columns('version')}
        FROM promotion_definition_versions version
        INNER JOIN account_resource_scopes scope
          ON scope.resource_key = @resourceKey
         AND scope.record_key = version.promotion_version_id::TEXT
         AND scope.account_id = @actorAccountId
        ORDER BY version.promotion_definition_id, version.version_number DESC
      '''),
      parameters: {
        'resourceKey': resourceKey,
        'actorAccountId': actorAccountId,
      },
    );
    return rows
        .map((row) => PromotionDefinitionVersion.fromRow(row.toList()))
        .toList(growable: false);
  }

  Future<List<PromotionDefinitionVersion>> listEffectiveVisible({
    required int actorAccountId,
    required DateTime atUtc,
  }) async {
    final Result rows = await _connection.execute(
      Sql.named('''
        SELECT ${_columns('version')}
        FROM promotion_definition_versions version
        INNER JOIN account_resource_scopes scope
          ON scope.resource_key = @resourceKey
         AND scope.record_key = version.promotion_version_id::TEXT
         AND scope.account_id = @actorAccountId
        WHERE version.state = 'approved' AND version.enabled
          AND (version.starts_at < @atUtc OR
               (version.starts_at = @atUtc AND version.include_start))
          AND (version.ends_at IS NULL OR version.ends_at > @atUtc OR
               (version.ends_at = @atUtc AND version.include_end))
        ORDER BY version.promotion_definition_id, version.version_number
      '''),
      parameters: {
        'resourceKey': resourceKey,
        'actorAccountId': actorAccountId,
        'atUtc': atUtc.toUtc(),
      },
    );
    return rows
        .map((row) => PromotionDefinitionVersion.fromRow(row.toList()))
        .toList(growable: false);
  }

  /// Shared effective server promotion read used by quote and offer services.
  /// This intentionally has no staff record-scope join: callers must apply
  /// their own customer context and catalog visibility before returning DTOs.
  Future<List<PromotionDefinitionVersion>> listEffectiveApproved({
    required DateTime atUtc,
  }) async {
    if (!atUtc.isUtc) {
      throw ArgumentError.value(atUtc, 'atUtc', 'must be UTC');
    }
    final Result rows = await _connection.execute(
      Sql.named('''
        SELECT ${_columns('version')}
        FROM promotion_definition_versions version
        WHERE version.state = 'approved' AND version.enabled
          AND (version.starts_at < @atUtc OR
               (version.starts_at = @atUtc AND version.include_start))
          AND (version.ends_at IS NULL OR version.ends_at > @atUtc OR
               (version.ends_at = @atUtc AND version.include_end))
        ORDER BY version.starts_at, version.promotion_definition_id,
                 version.version_number
      '''),
      parameters: {'atUtc': atUtc},
    );
    return rows
        .map((row) => PromotionDefinitionVersion.fromRow(row.toList()))
        .toList(growable: false);
  }

  Future<PromotionDefinitionVersion?> findByVersionId(
    int versionId, {
    Session? session,
    bool forUpdate = false,
  }) async {
    final Result rows = await (session ?? _connection).execute(
      Sql.named('''
        SELECT ${_columns()}
        FROM promotion_definition_versions
        WHERE promotion_version_id = @versionId
        ${forUpdate ? 'FOR UPDATE' : ''}
      '''),
      parameters: {'versionId': versionId},
    );
    return rows.isEmpty
        ? null
        : PromotionDefinitionVersion.fromRow(rows.single.toList());
  }

  Future<PromotionDefinitionVersion?> latestVersion({
    required int promotionDefinitionId,
    Session? session,
    bool forUpdate = false,
  }) async {
    final Result rows = await (session ?? _connection).execute(
      Sql.named('''
        SELECT ${_columns('version')}
        FROM promotion_definition_versions version
        WHERE version.promotion_definition_id = @definitionId
        ORDER BY version.version_number DESC
        LIMIT 1
        ${forUpdate ? 'FOR UPDATE' : ''}
      '''),
      parameters: {'definitionId': promotionDefinitionId},
    );
    return rows.isEmpty
        ? null
        : PromotionDefinitionVersion.fromRow(rows.single.toList());
  }

  Future<int> createDefinition({
    required TxSession transaction,
    required int actorAccountId,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        INSERT INTO promotion_definitions (created_by_account_id)
        VALUES (@actorAccountId)
        RETURNING promotion_definition_id
      '''),
      parameters: {'actorAccountId': actorAccountId},
    );
    return rows.single[0] as int;
  }

  Future<void> lockDefinition({
    required TxSession transaction,
    required int promotionDefinitionId,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        SELECT promotion_definition_id
        FROM promotion_definitions
        WHERE promotion_definition_id = @promotionDefinitionId
        FOR UPDATE
      '''),
      parameters: {'promotionDefinitionId': promotionDefinitionId},
    );
    if (rows.isEmpty) throw const PromotionDefinitionNotFoundException();
  }

  Future<int> nextVersionNumber({
    required TxSession transaction,
    required int promotionDefinitionId,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        SELECT COALESCE(MAX(version_number), 0) + 1
        FROM promotion_definition_versions
        WHERE promotion_definition_id = @promotionDefinitionId
      '''),
      parameters: {'promotionDefinitionId': promotionDefinitionId},
    );
    return rows.single[0] as int;
  }

  Future<PromotionDefinitionVersion> createVersion({
    required TxSession transaction,
    required int promotionDefinitionId,
    required int versionNumber,
    required int actorAccountId,
    required PromotionDefinitionTerms terms,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        INSERT INTO promotion_definition_versions (
          promotion_definition_id, version_number, name, kind, scope_kind,
          scope_ref_id, value_kind, value_numerator, value_denominator,
          value_currency, value_rounding_mode, buy_product_id, buy_quantity,
          get_product_id, get_quantity, benefit_kind, benefit_numerator,
          benefit_denominator, benefit_currency, benefit_rounding_mode,
          enabled, first_order_eligibility_key, region_key,
          customer_segment_keys, minimum_order_minor, minimum_order_currency,
          starts_at, include_start, ends_at, include_end, funding_source,
          funding_store_id, combination_rule, state, created_by_account_id,
          customer_segment_match_mode, fixed_discount_multiplicity
        ) VALUES (
          @definitionId, @versionNumber, @name, @kind, @scopeKind,
          @scopeRefId, @valueKind, @valueNumerator, @valueDenominator,
          @valueCurrency, @valueRoundingMode, @buyProductId, @buyQuantity,
          @getProductId, @getQuantity, @benefitKind, @benefitNumerator,
          @benefitDenominator, @benefitCurrency, @benefitRoundingMode,
          @enabled, @firstOrderEligibilityKey, @regionKey,
          @customerSegmentKeys::JSONB, @minimumOrderMinor, @minimumOrderCurrency,
          @startsAt, @includeStart, @endsAt, @includeEnd, @fundingSource,
          @fundingStoreId, @combinationRule, 'draft', @actorAccountId,
          @customerSegmentMatchMode, @fixedDiscountMultiplicity
        ) RETURNING ${_columns()}
      '''),
      parameters: {
        'definitionId': promotionDefinitionId,
        'versionNumber': versionNumber,
        'name': terms.name,
        'kind': terms.kind.name,
        'scopeKind': terms.scopeKind.name,
        'scopeRefId': terms.scopeRefId,
        'valueKind': terms.valueKind?.name,
        'valueNumerator': terms.valueNumerator?.toString(),
        'valueDenominator': terms.valueDenominator?.toString(),
        'valueCurrency': terms.valueCurrency?.name,
        'valueRoundingMode': terms.valueRoundingMode?.name,
        'buyProductId': terms.buyProductId,
        'buyQuantity': terms.buyQuantity,
        'getProductId': terms.getProductId,
        'getQuantity': terms.getQuantity,
        'benefitKind': terms.benefitKind?.name,
        'benefitNumerator': terms.benefitNumerator?.toString(),
        'benefitDenominator': terms.benefitDenominator?.toString(),
        'benefitCurrency': terms.benefitCurrency?.name,
        'benefitRoundingMode': terms.benefitRoundingMode?.name,
        'enabled': terms.enabled,
        'firstOrderEligibilityKey': terms.firstOrderEligibilityKey,
        'regionKey': terms.regionKey,
        'customerSegmentKeys': _segmentsJson(terms.customerSegmentKeys),
        'minimumOrderMinor': terms.minimumOrderMinor?.toString(),
        'minimumOrderCurrency': terms.minimumOrderCurrency?.name,
        'startsAt': terms.startsAtUtc.toUtc(),
        'includeStart': terms.includeStart,
        'endsAt': terms.endsAtUtc?.toUtc(),
        'includeEnd': terms.includeEnd,
        'fundingSource': terms.fundingSource.name,
        'fundingStoreId': terms.fundingStoreId,
        'combinationRule': terms.combinationRule.name,
        'customerSegmentMatchMode': terms.customerSegmentMatchMode.name,
        'fixedDiscountMultiplicity': terms.fixedDiscountMultiplicity.name,
        'actorAccountId': actorAccountId,
      },
    );
    final version = PromotionDefinitionVersion.fromRow(rows.single.toList());
    await transaction.execute(
      Sql.named('''
        INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
        VALUES (@accountId, @resourceKey, @recordKey)
        ON CONFLICT (account_id, resource_key, record_key) DO NOTHING
      '''),
      parameters: {
        'accountId': actorAccountId,
        'resourceKey': resourceKey,
        'recordKey': version.promotionVersionId.toString(),
      },
    );
    return version;
  }

  Future<PromotionDefinitionVersion?> markPending({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        UPDATE promotion_definition_versions
        SET state = 'pending', approval_id = @approvalId
        WHERE promotion_version_id = @versionId AND state = 'draft'
          AND approval_id IS NULL
        RETURNING ${_columns()}
      '''),
      parameters: {'versionId': versionId, 'approvalId': approvalId},
    );
    return rows.isEmpty
        ? null
        : PromotionDefinitionVersion.fromRow(rows.single.toList());
  }

  Future<PromotionDefinitionVersion?> markApproved({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) => _setState(transaction, versionId, approvalId, 'approved');

  Future<PromotionDefinitionVersion?> markRejected({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) => _setState(transaction, versionId, approvalId, 'rejected');

  Future<PromotionDefinitionVersion?> _setState(
    TxSession transaction,
    int versionId,
    int approvalId,
    String state,
  ) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        UPDATE promotion_definition_versions SET state = @state
        WHERE promotion_version_id = @versionId AND state = 'pending'
          AND approval_id = @approvalId
        RETURNING ${_columns()}
      '''),
      parameters: {
        'state': state,
        'versionId': versionId,
        'approvalId': approvalId,
      },
    );
    return rows.isEmpty
        ? null
        : PromotionDefinitionVersion.fromRow(rows.single.toList());
  }

  Future<bool> referenceExists({
    required PromotionScopeKind scopeKind,
    required int scopeRefId,
    Session? session,
  }) async {
    final tableAndColumn = switch (scopeKind) {
      PromotionScopeKind.product => ('catalog_products', 'product_id'),
      PromotionScopeKind.store => ('stores', 'store_id'),
      PromotionScopeKind.branch => ('store_branches', 'branch_id'),
    };
    final Result rows = await (session ?? _connection).execute(
      Sql.named(
        'SELECT EXISTS (SELECT 1 FROM ${tableAndColumn.$1} '
        'WHERE ${tableAndColumn.$2} = @scopeRefId)',
      ),
      parameters: {'scopeRefId': scopeRefId},
    );
    return rows.single[0] as bool;
  }

  Future<bool> regionExists(String regionKey, {Session? session}) async {
    final Result rows = await (session ?? _connection).execute(
      Sql.named('''
        SELECT EXISTS (
          SELECT 1 FROM store_branches WHERE delivery_zone = @regionKey
        )
      '''),
      parameters: {'regionKey': regionKey},
    );
    return rows.single[0] as bool;
  }

  Future<bool> storeExists(int storeId, {Session? session}) async {
    final Result rows = await (session ?? _connection).execute(
      Sql.named(
        'SELECT EXISTS (SELECT 1 FROM stores WHERE store_id = @storeId)',
      ),
      parameters: {'storeId': storeId},
    );
    return rows.single[0] as bool;
  }

  Future<void> appendAuditInTransaction(
    TxSession transaction, {
    required int actorAccountId,
    required String operationKey,
    required String resultKey,
  }) async {
    await _auditEvents.appendInTransaction(
      transaction,
      actorAccountId: actorAccountId,
      operationKey: operationKey,
      resultKey: resultKey,
    );
  }

  Future<void> appendAudit({
    required int actorAccountId,
    required String operationKey,
    required String resultKey,
  }) => _auditEvents.append(
    actorAccountId: actorAccountId,
    operationKey: operationKey,
    resultKey: resultKey,
  );

  static String _segmentsJson(List<String> segmentKeys) =>
      jsonEncode(segmentKeys);

  static String _columns([String alias = '']) {
    final p = alias.isEmpty ? '' : '$alias.';
    return '''${p}promotion_definition_id, ${p}promotion_version_id,
      ${p}version_number, ${p}name, ${p}kind, ${p}scope_kind, ${p}scope_ref_id,
      ${p}value_kind, ${p}value_numerator, ${p}value_denominator,
      ${p}value_currency, ${p}value_rounding_mode, ${p}buy_product_id,
      ${p}buy_quantity, ${p}get_product_id, ${p}get_quantity,
      ${p}benefit_kind, ${p}benefit_numerator, ${p}benefit_denominator,
      ${p}benefit_currency, ${p}benefit_rounding_mode, ${p}enabled,
      ${p}first_order_eligibility_key, ${p}region_key, ${p}customer_segment_keys,
      ${p}minimum_order_minor, ${p}minimum_order_currency, ${p}starts_at,
      ${p}include_start, ${p}ends_at, ${p}include_end, ${p}funding_source,
      ${p}funding_store_id, ${p}combination_rule, ${p}state, ${p}approval_id,
      ${p}created_by_account_id, ${p}created_at,
      ${p}customer_segment_match_mode, ${p}fixed_discount_multiplicity''';
  }
}
