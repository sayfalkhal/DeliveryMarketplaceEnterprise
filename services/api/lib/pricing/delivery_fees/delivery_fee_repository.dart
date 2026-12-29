import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:postgres/postgres.dart';

final class DeliveryFeeRepository {
  DeliveryFeeRepository(dynamic connection)
    : _connection = connection,
      _auditEvents = AuditEventStore(connection);

  static const resourceKey = 'pricing.delivery_fee.version';

  final dynamic _connection;
  final AuditEventStore _auditEvents;

  Future<T> transaction<T>(Future<T> Function(TxSession transaction) action) =>
      _connection.runTx<T>(action);

  Future<bool> regionExists({
    required String regionKey,
    Session? session,
  }) async {
    final executor = session ?? _connection;
    final Result rows = await executor.execute(
      Sql.named('''
        SELECT EXISTS (
          SELECT 1 FROM store_branches WHERE delivery_zone = @regionKey
        )
      '''),
      parameters: {'regionKey': regionKey},
    );
    return rows.single[0] as bool;
  }

  Future<List<DeliveryFeePolicyVersion>> listVisible({
    required int actorAccountId,
  }) async {
    final Result rows = await _connection.execute(
      Sql.named('''
        SELECT ${_versionColumns('version')}
        FROM delivery_fee_versions AS version
        INNER JOIN account_resource_scopes AS scope
          ON scope.resource_key = @resourceKey
         AND scope.record_key = version.delivery_fee_version_id::TEXT
         AND scope.account_id = @actorAccountId
        ORDER BY version.region_key, version.effective_from DESC,
                 version.delivery_fee_version_id DESC
      '''),
      parameters: {
        'resourceKey': resourceKey,
        'actorAccountId': actorAccountId,
      },
    );
    final versions = <DeliveryFeePolicyVersion>[];
    for (final row in rows) {
      versions.add(await _versionWithRules(row.toList(), session: _connection));
    }
    return List.unmodifiable(versions);
  }

  Future<DeliveryFeePolicyVersion> createDraft({
    required TxSession transaction,
    required int actorAccountId,
    required int fxRateVersionId,
    required FxCurrency currency,
    required String regionKey,
    required DateTime effectiveFrom,
    required DeliveryFeeAggregationPolicy aggregationPolicy,
    required List<DeliveryFeeRule> rules,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        INSERT INTO delivery_fee_versions
          (fx_rate_version_id, currency, region_key, effective_from,
           aggregation_policy, state, created_by_account_id)
        VALUES
          (@fxRateVersionId, @currency, @regionKey, @effectiveFrom,
           @aggregationPolicy, 'draft', @createdByAccountId)
        RETURNING ${_versionColumns()}
      '''),
      parameters: {
        'fxRateVersionId': fxRateVersionId,
        'currency': currency.name,
        'regionKey': regionKey,
        'effectiveFrom': effectiveFrom.toUtc(),
        'aggregationPolicy': aggregationPolicy.name,
        'createdByAccountId': actorAccountId,
      },
    );
    final versionRow = rows.single.toList();
    final versionId = versionRow[0] as int;
    for (final rule in rules) {
      await transaction.execute(
        Sql.named('''
          INSERT INTO delivery_fee_rules
            (delivery_fee_version_id, rule_order, component, enabled, kind,
             amount_minor_numerator, amount_minor_denominator, currency,
             rounding_mode, unit_key, priority_order,
             lower_bound_numerator, lower_bound_denominator,
             upper_bound_numerator, upper_bound_denominator,
             include_lower_bound, include_upper_bound, region_key,
             window_start_utc, window_end_utc,
             include_window_start, include_window_end)
          VALUES
            (@versionId, @ruleOrder, @component, @enabled, @kind,
             @amountNumerator, @amountDenominator, @currency,
             @roundingMode, @unitKey, @priorityOrder,
             @lowerNumerator, @lowerDenominator,
             @upperNumerator, @upperDenominator,
             @includeLowerBound, @includeUpperBound, @regionKey,
             @windowStart, @windowEnd,
             @includeWindowStart, @includeWindowEnd)
        '''),
        parameters: {
          'versionId': versionId,
          'ruleOrder': rule.ruleOrder,
          'component': rule.component.name,
          'enabled': rule.enabled,
          'kind': rule.kind.name,
          'amountNumerator': rule.amountMinorNumerator.toString(),
          'amountDenominator': rule.amountMinorDenominator.toString(),
          'currency': rule.currency.name,
          'roundingMode': rule.roundingMode.name,
          'unitKey': rule.unitKey,
          'priorityOrder': rule.priorityOrder,
          'lowerNumerator': rule.lowerBoundNumerator?.toString(),
          'lowerDenominator': rule.lowerBoundDenominator?.toString(),
          'upperNumerator': rule.upperBoundNumerator?.toString(),
          'upperDenominator': rule.upperBoundDenominator?.toString(),
          'includeLowerBound': rule.includeLowerBound,
          'includeUpperBound': rule.includeUpperBound,
          'regionKey': rule.regionKey,
          'windowStart': rule.windowStartUtc?.toUtc(),
          'windowEnd': rule.windowEndUtc?.toUtc(),
          'includeWindowStart': rule.includeWindowStart,
          'includeWindowEnd': rule.includeWindowEnd,
        },
      );
    }
    await transaction.execute(
      Sql.named('''
        INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
        VALUES (@accountId, @resourceKey, @recordKey)
        ON CONFLICT (account_id, resource_key, record_key) DO NOTHING
      '''),
      parameters: {
        'accountId': actorAccountId,
        'resourceKey': resourceKey,
        'recordKey': versionId.toString(),
      },
    );
    await _auditEvents.appendInTransaction(
      transaction,
      actorAccountId: actorAccountId,
      operationKey: 'admin.pricing.fees.create',
      resultKey: 'success',
    );
    return _versionWithRules(versionRow, session: transaction);
  }

  Future<DeliveryFeePolicyVersion?> findById(
    int versionId, {
    Session? session,
    bool forUpdate = false,
  }) async {
    final executor = session ?? _connection;
    final Result rows = await executor.execute(
      Sql.named('''
        SELECT ${_versionColumns()}
        FROM delivery_fee_versions
        WHERE delivery_fee_version_id = @versionId
        ${forUpdate ? 'FOR UPDATE' : ''}
      '''),
      parameters: {'versionId': versionId},
    );
    return rows.isEmpty
        ? null
        : _versionWithRules(rows.single.toList(), session: executor);
  }

  Future<DeliveryFeePolicyVersion?> markPending({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        UPDATE delivery_fee_versions
        SET state = 'pending', approval_id = @approvalId
        WHERE delivery_fee_version_id = @versionId
          AND state = 'draft' AND approval_id IS NULL
        RETURNING ${_versionColumns()}
      '''),
      parameters: {'versionId': versionId, 'approvalId': approvalId},
    );
    return rows.isEmpty
        ? null
        : _versionWithRules(rows.single.toList(), session: transaction);
  }

  Future<DeliveryFeePolicyVersion?> markApproved({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        UPDATE delivery_fee_versions
        SET state = 'approved'
        WHERE delivery_fee_version_id = @versionId
          AND state = 'pending' AND approval_id = @approvalId
        RETURNING ${_versionColumns()}
      '''),
      parameters: {'versionId': versionId, 'approvalId': approvalId},
    );
    return rows.isEmpty
        ? null
        : _versionWithRules(rows.single.toList(), session: transaction);
  }

  Future<DeliveryFeePolicyVersion?> markRejected({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        UPDATE delivery_fee_versions
        SET state = 'rejected'
        WHERE delivery_fee_version_id = @versionId
          AND state = 'pending' AND approval_id = @approvalId
        RETURNING ${_versionColumns()}
      '''),
      parameters: {'versionId': versionId, 'approvalId': approvalId},
    );
    return rows.isEmpty
        ? null
        : _versionWithRules(rows.single.toList(), session: transaction);
  }

  Future<void> appendAudit({
    int? actorAccountId,
    required String operationKey,
    required String resultKey,
  }) => _auditEvents
      .append(
        actorAccountId: actorAccountId,
        operationKey: operationKey,
        resultKey: resultKey,
      )
      .then((_) {});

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

  Future<DeliveryFeePolicyVersion> _versionWithRules(
    List<Object?> row, {
    required Session session,
  }) async {
    final versionId = row[0] as int;
    final ruleRows = await session.execute(
      Sql.named('''
        SELECT rule_order, component, enabled, kind,
               amount_minor_numerator, amount_minor_denominator,
               currency, rounding_mode, unit_key, priority_order,
               lower_bound_numerator, lower_bound_denominator,
               upper_bound_numerator, upper_bound_denominator,
               include_lower_bound, include_upper_bound, region_key,
               window_start_utc, window_end_utc,
               include_window_start, include_window_end
        FROM delivery_fee_rules
        WHERE delivery_fee_version_id = @versionId
        ORDER BY rule_order
      '''),
      parameters: {'versionId': versionId},
    );
    return DeliveryFeePolicyVersion(
      deliveryFeeVersionId: versionId,
      fxRateVersionId: row[1] as int,
      currency: FxCurrency.values.byName(row[2] as String),
      regionKey: row[3] as String,
      effectiveFrom: (row[4] as DateTime).toUtc(),
      aggregationPolicy: DeliveryFeeAggregationPolicy.values.byName(
        row[5] as String,
      ),
      state: row[6] as String,
      approvalId: row[7] as int?,
      rules: List.unmodifiable(ruleRows.map(_ruleFromRow)),
    );
  }

  DeliveryFeeRule _ruleFromRow(List<Object?> row) => DeliveryFeeRule(
    ruleOrder: row[0] as int,
    component: DeliveryFeeComponent.values.byName(row[1] as String),
    enabled: row[2] as bool,
    kind: DeliveryFeeRuleKind.values.byName(row[3] as String),
    amountMinorNumerator: BigInt.parse(row[4] as String),
    amountMinorDenominator: BigInt.parse(row[5] as String),
    currency: FxCurrency.values.byName(row[6] as String),
    roundingMode: FxRoundingMode.values.byName(row[7] as String),
    unitKey: row[8] as String,
    priorityOrder: row[9] as int?,
    lowerBoundNumerator: (row[10] as String?) == null
        ? null
        : BigInt.parse(row[10] as String),
    lowerBoundDenominator: (row[11] as String?) == null
        ? null
        : BigInt.parse(row[11] as String),
    upperBoundNumerator: (row[12] as String?) == null
        ? null
        : BigInt.parse(row[12] as String),
    upperBoundDenominator: (row[13] as String?) == null
        ? null
        : BigInt.parse(row[13] as String),
    includeLowerBound: row[14] as bool?,
    includeUpperBound: row[15] as bool?,
    regionKey: row[16] as String?,
    windowStartUtc: (row[17] as DateTime?)?.toUtc(),
    windowEndUtc: (row[18] as DateTime?)?.toUtc(),
    includeWindowStart: row[19] as bool?,
    includeWindowEnd: row[20] as bool?,
  );

  static String _versionColumns([String? alias]) {
    final prefix = alias == null ? '' : '$alias.';
    return '''
      ${prefix}delivery_fee_version_id, ${prefix}fx_rate_version_id,
      ${prefix}currency, ${prefix}region_key, ${prefix}effective_from,
      ${prefix}aggregation_policy, ${prefix}state, ${prefix}approval_id
    ''';
  }
}
