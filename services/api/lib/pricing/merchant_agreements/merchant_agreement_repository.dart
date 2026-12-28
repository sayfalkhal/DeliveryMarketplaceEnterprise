import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/pricing/merchant_agreements/merchant_agreement_models.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:postgres/postgres.dart';

final class MerchantAgreementRepository {
  MerchantAgreementRepository(dynamic connection)
    : _connection = connection,
      _auditEvents = AuditEventStore(connection);

  static const resourceKey = 'pricing.merchant_agreement.version';
  static const subscriptionResourceKey =
      'pricing.merchant_subscription.version';

  final dynamic _connection;
  final AuditEventStore _auditEvents;

  Future<T> transaction<T>(Future<T> Function(TxSession transaction) action) =>
      _connection.runTx<T>(action);

  Future<List<MerchantAgreementVersion>> listVisible({
    required int actorAccountId,
  }) async {
    final Result rows = await _connection.execute(
      Sql.named('''
        SELECT ${_agreementColumns('version')}
        FROM merchant_agreement_versions version
        INNER JOIN account_resource_scopes scope
          ON scope.resource_key = @resourceKey
         AND scope.record_key = version.agreement_version_id::TEXT
         AND scope.account_id = @actorAccountId
        ORDER BY version.store_id, version.effective_from DESC,
                 version.agreement_version_id DESC
      '''),
      parameters: {
        'resourceKey': resourceKey,
        'actorAccountId': actorAccountId,
      },
    );
    return rows
        .map((row) => MerchantAgreementVersion.fromRow(row.toList()))
        .toList();
  }

  Future<MerchantAgreementVersion?> findAgreementById(
    int versionId, {
    Session? session,
    bool forUpdate = false,
  }) async {
    final executor = session ?? _connection;
    final Result rows = await executor.execute(
      Sql.named('''
        SELECT ${_agreementColumns()}
        FROM merchant_agreement_versions
        WHERE agreement_version_id = @versionId
        ${forUpdate ? 'FOR UPDATE' : ''}
      '''),
      parameters: {'versionId': versionId},
    );
    return rows.isEmpty
        ? null
        : MerchantAgreementVersion.fromRow(rows.single.toList());
  }

  Future<List<MerchantAgreementVersion>> applicableAgreements({
    required int storeId,
    required int? branchId,
    required DateTime occurredAtUtc,
  }) async {
    final Result rows = await _connection.execute(
      Sql.named('''
        SELECT ${_agreementColumns('version')}
        FROM merchant_agreement_versions version
        WHERE version.store_id = @storeId
          AND version.state = 'approved'
          AND (version.scope = 'store' OR
               (version.scope = 'branch' AND version.branch_id = @branchId))
          AND (version.effective_from < @occurredAt OR
               (version.effective_from = @occurredAt AND version.include_effective_from))
          AND (version.effective_until IS NULL OR
               version.effective_until > @occurredAt OR
               (version.effective_until = @occurredAt AND version.include_effective_until))
        ORDER BY version.scope, version.priority NULLS LAST,
                 version.agreement_version_id
      '''),
      parameters: {
        'storeId': storeId,
        'branchId': branchId,
        'occurredAt': occurredAtUtc.toUtc(),
      },
    );
    return rows
        .map((row) => MerchantAgreementVersion.fromRow(row.toList()))
        .toList();
  }

  Future<MerchantAgreementVersion> createAgreementDraft({
    required TxSession transaction,
    required int actorAccountId,
    required int storeId,
    required MerchantAgreementScope scope,
    required int? branchId,
    required MerchantAgreementKind kind,
    required BigInt amountNumerator,
    required BigInt amountDenominator,
    required FxCurrency currency,
    required FxRoundingMode roundingMode,
    required int? fxRateVersionId,
    required int? priority,
    required MerchantAgreementSelectionPolicy selectionPolicy,
    required String? invoiceBasisKey,
    required DateTime effectiveFromUtc,
    required bool includeEffectiveFrom,
    required DateTime? effectiveUntilUtc,
    required bool? includeEffectiveUntil,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        INSERT INTO merchant_agreement_versions
          (store_id, scope, branch_id, kind, amount_numerator,
           amount_denominator, currency, rounding_mode, fx_rate_version_id,
           priority, selection_policy, invoice_basis_key, effective_from,
           include_effective_from, effective_until, include_effective_until,
           state, created_by_account_id)
        VALUES
          (@storeId, @scope, @branchId, @kind, @amountNumerator,
           @amountDenominator, @currency, @roundingMode, @fxRateVersionId,
           @priority, @selectionPolicy, @invoiceBasisKey, @effectiveFrom,
           @includeEffectiveFrom, @effectiveUntil, @includeEffectiveUntil,
           'draft', @actorAccountId)
        RETURNING ${_agreementColumns()}
      '''),
      parameters: {
        'storeId': storeId,
        'scope': scope.name,
        'branchId': branchId,
        'kind': kind.name,
        'amountNumerator': amountNumerator.toString(),
        'amountDenominator': amountDenominator.toString(),
        'currency': currency.name,
        'roundingMode': roundingMode.name,
        'fxRateVersionId': fxRateVersionId,
        'priority': priority,
        'selectionPolicy': selectionPolicy.name,
        'invoiceBasisKey': invoiceBasisKey,
        'effectiveFrom': effectiveFromUtc.toUtc(),
        'includeEffectiveFrom': includeEffectiveFrom,
        'effectiveUntil': effectiveUntilUtc?.toUtc(),
        'includeEffectiveUntil': includeEffectiveUntil,
        'actorAccountId': actorAccountId,
      },
    );
    final version = MerchantAgreementVersion.fromRow(rows.single.toList());
    await _addScope(
      transaction,
      actorAccountId,
      resourceKey,
      version.agreementVersionId,
    );
    await appendAuditInTransaction(
      transaction,
      actorAccountId: actorAccountId,
      operationKey: 'admin.pricing.merchant_agreements.create',
      resultKey: 'success',
    );
    return version;
  }

  Future<MerchantAgreementVersion?> markAgreementPending({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        UPDATE merchant_agreement_versions
        SET state = 'pending', approval_id = @approvalId
        WHERE agreement_version_id = @versionId AND state = 'draft'
          AND approval_id IS NULL
        RETURNING ${_agreementColumns()}
      '''),
      parameters: {'versionId': versionId, 'approvalId': approvalId},
    );
    return rows.isEmpty
        ? null
        : MerchantAgreementVersion.fromRow(rows.single.toList());
  }

  Future<MerchantAgreementVersion?> markAgreementApproved({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) async =>
      _setAgreementState(transaction, versionId, approvalId, 'approved');

  Future<MerchantAgreementVersion?> markAgreementRejected({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) async =>
      _setAgreementState(transaction, versionId, approvalId, 'rejected');

  Future<MerchantAgreementVersion?> _setAgreementState(
    TxSession transaction,
    int versionId,
    int approvalId,
    String state,
  ) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        UPDATE merchant_agreement_versions SET state = @state
        WHERE agreement_version_id = @versionId AND state = 'pending'
          AND approval_id = @approvalId
        RETURNING ${_agreementColumns()}
      '''),
      parameters: {
        'state': state,
        'versionId': versionId,
        'approvalId': approvalId,
      },
    );
    return rows.isEmpty
        ? null
        : MerchantAgreementVersion.fromRow(rows.single.toList());
  }

  Future<List<MerchantSubscriptionVersion>> listSubscriptionsVisible({
    required int actorAccountId,
    required int storeId,
  }) async {
    final Result rows = await _connection.execute(
      Sql.named('''
        SELECT ${_subscriptionColumns('version')}
        FROM merchant_subscription_versions version
        INNER JOIN account_resource_scopes scope
          ON scope.resource_key = @resourceKey
         AND scope.record_key = version.subscription_version_id::TEXT
         AND scope.account_id = @actorAccountId
        WHERE version.store_id = @storeId
        ORDER BY version.effective_from DESC, version.subscription_version_id DESC
      '''),
      parameters: {
        'resourceKey': subscriptionResourceKey,
        'actorAccountId': actorAccountId,
        'storeId': storeId,
      },
    );
    return rows
        .map((row) => MerchantSubscriptionVersion.fromRow(row.toList()))
        .toList();
  }

  Future<MerchantSubscriptionVersion?> findSubscriptionById(
    int versionId, {
    Session? session,
    bool forUpdate = false,
  }) async {
    final executor = session ?? _connection;
    final Result rows = await executor.execute(
      Sql.named('''
        SELECT ${_subscriptionColumns()}
        FROM merchant_subscription_versions
        WHERE subscription_version_id = @versionId
        ${forUpdate ? 'FOR UPDATE' : ''}
      '''),
      parameters: {'versionId': versionId},
    );
    return rows.isEmpty
        ? null
        : MerchantSubscriptionVersion.fromRow(rows.single.toList());
  }

  Future<MerchantSubscriptionVersion> createSubscriptionDraft({
    required TxSession transaction,
    required int actorAccountId,
    required int storeId,
    required MerchantSubscriptionStatus status,
    required BigInt? feeMinor,
    required FxCurrency? feeCurrency,
    required DateTime effectiveFromUtc,
    required bool includeEffectiveFrom,
    required DateTime? effectiveUntilUtc,
    required bool? includeEffectiveUntil,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        INSERT INTO merchant_subscription_versions
          (store_id, fee_minor, fee_currency, status, effective_from,
           include_effective_from, effective_until, include_effective_until,
           state, created_by_account_id)
        VALUES (@storeId, @feeMinor, @feeCurrency, @status, @effectiveFrom,
                @includeEffectiveFrom, @effectiveUntil, @includeEffectiveUntil,
                'draft', @actorAccountId)
        RETURNING ${_subscriptionColumns()}
      '''),
      parameters: {
        'storeId': storeId,
        'feeMinor': feeMinor?.toString(),
        'feeCurrency': feeCurrency?.name,
        'status': status.name,
        'effectiveFrom': effectiveFromUtc.toUtc(),
        'includeEffectiveFrom': includeEffectiveFrom,
        'effectiveUntil': effectiveUntilUtc?.toUtc(),
        'includeEffectiveUntil': includeEffectiveUntil,
        'actorAccountId': actorAccountId,
      },
    );
    final version = MerchantSubscriptionVersion.fromRow(rows.single.toList());
    await _addScope(
      transaction,
      actorAccountId,
      subscriptionResourceKey,
      version.subscriptionVersionId,
    );
    await appendAuditInTransaction(
      transaction,
      actorAccountId: actorAccountId,
      operationKey: 'admin.pricing.merchant_subscriptions.create',
      resultKey: 'success',
    );
    return version;
  }

  Future<MerchantSubscriptionVersion?> markSubscriptionPending({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        UPDATE merchant_subscription_versions
        SET state = 'pending', approval_id = @approvalId
        WHERE subscription_version_id = @versionId AND state = 'draft'
          AND approval_id IS NULL
        RETURNING ${_subscriptionColumns()}
      '''),
      parameters: {'versionId': versionId, 'approvalId': approvalId},
    );
    return rows.isEmpty
        ? null
        : MerchantSubscriptionVersion.fromRow(rows.single.toList());
  }

  Future<MerchantSubscriptionVersion?> markSubscriptionApproved({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) async =>
      _setSubscriptionState(transaction, versionId, approvalId, 'approved');

  Future<MerchantSubscriptionVersion?> markSubscriptionRejected({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) async =>
      _setSubscriptionState(transaction, versionId, approvalId, 'rejected');

  Future<MerchantSubscriptionVersion?> _setSubscriptionState(
    TxSession transaction,
    int versionId,
    int approvalId,
    String state,
  ) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        UPDATE merchant_subscription_versions SET state = @state
        WHERE subscription_version_id = @versionId AND state = 'pending'
          AND approval_id = @approvalId
        RETURNING ${_subscriptionColumns()}
      '''),
      parameters: {
        'state': state,
        'versionId': versionId,
        'approvalId': approvalId,
      },
    );
    return rows.isEmpty
        ? null
        : MerchantSubscriptionVersion.fromRow(rows.single.toList());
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

  Future<bool> branchBelongsToStore({
    required int storeId,
    required int branchId,
    Session? session,
  }) async {
    final Result rows = await (session ?? _connection).execute(
      Sql.named('''
        SELECT EXISTS (SELECT 1 FROM store_branches
        WHERE store_id = @storeId AND branch_id = @branchId)
      '''),
      parameters: {'storeId': storeId, 'branchId': branchId},
    );
    return rows.single[0] as bool;
  }

  Future<FxCurrency?> fxSourceCurrency(
    int fxVersionId, {
    Session? session,
  }) async {
    final Result rows = await (session ?? _connection).execute(
      Sql.named('''
        SELECT source_currency FROM fx_rate_versions
        WHERE fx_rate_version_id = @versionId AND state = 'approved'
      '''),
      parameters: {'versionId': fxVersionId},
    );
    return rows.isEmpty
        ? null
        : FxCurrency.values.byName(rows.single[0] as String);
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

  Future<void> _addScope(
    TxSession transaction,
    int actorAccountId,
    String scopeResourceKey,
    int versionId,
  ) async {
    await transaction.execute(
      Sql.named('''
        INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
        VALUES (@accountId, @resourceKey, @recordKey)
        ON CONFLICT (account_id, resource_key, record_key) DO NOTHING
      '''),
      parameters: {
        'accountId': actorAccountId,
        'resourceKey': scopeResourceKey,
        'recordKey': versionId.toString(),
      },
    );
  }

  static String _agreementColumns([String alias = '']) {
    final prefix = alias.isEmpty ? '' : '$alias.';
    return '''${prefix}agreement_version_id, ${prefix}store_id, ${prefix}branch_id,
      ${prefix}scope, ${prefix}kind, ${prefix}amount_numerator,
      ${prefix}amount_denominator, ${prefix}currency, ${prefix}rounding_mode,
      ${prefix}fx_rate_version_id, ${prefix}priority, ${prefix}selection_policy,
      ${prefix}invoice_basis_key, ${prefix}effective_from,
      ${prefix}include_effective_from, ${prefix}effective_until,
      ${prefix}include_effective_until, ${prefix}state, ${prefix}approval_id,
      ${prefix}created_by_account_id, ${prefix}created_at''';
  }

  static String _subscriptionColumns([String alias = '']) {
    final prefix = alias.isEmpty ? '' : '$alias.';
    return '''${prefix}subscription_version_id, ${prefix}store_id, ${prefix}fee_minor,
      ${prefix}fee_currency, ${prefix}status, ${prefix}effective_from,
      ${prefix}include_effective_from, ${prefix}effective_until,
      ${prefix}include_effective_until, ${prefix}state, ${prefix}approval_id,
      ${prefix}created_by_account_id, ${prefix}created_at''';
  }
}
