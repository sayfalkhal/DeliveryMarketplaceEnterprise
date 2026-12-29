import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_version.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:postgres/postgres.dart';

final class FxRateRepository {
  FxRateRepository(dynamic connection)
    : _connection = connection,
      _auditEvents = AuditEventStore(connection);

  static const resourceKey = 'pricing.fx.version';

  final dynamic _connection;
  final AuditEventStore _auditEvents;

  Future<T> transaction<T>(Future<T> Function(TxSession transaction) action) =>
      _connection.runTx<T>(action);

  Future<List<FxRateVersion>> listVisible({required int actorAccountId}) async {
    final Result rows = await _connection.execute(
      Sql.named('''
        SELECT ${_columns('fx')}
        FROM fx_rate_versions AS fx
        INNER JOIN account_resource_scopes AS scope
          ON scope.resource_key = @resourceKey
         AND scope.record_key = fx.fx_rate_version_id::TEXT
         AND scope.account_id = @actorAccountId
        ORDER BY fx.effective_from DESC, fx.fx_rate_version_id DESC
      '''),
      parameters: {
        'resourceKey': resourceKey,
        'actorAccountId': actorAccountId,
      },
    );
    return rows.map(FxRateVersion.fromRow).toList(growable: false);
  }

  Future<FxRateVersion> createDraft({
    required TxSession transaction,
    required int actorAccountId,
    required FxMoneyPolicy policy,
    required DateTime effectiveFrom,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        INSERT INTO fx_rate_versions
          (source_currency, target_currency, rate_numerator,
           rate_denominator, margin_numerator, margin_denominator,
           rounding_mode, effective_from, state, created_by_account_id)
        VALUES
          (@sourceCurrency, @targetCurrency, @rateNumerator,
           @rateDenominator, @marginNumerator, @marginDenominator,
           @roundingMode, @effectiveFrom, 'draft', @createdByAccountId)
        RETURNING ${_columns()}
      '''),
      parameters: {
        'sourceCurrency': policy.sourceCurrency.name,
        'targetCurrency': policy.targetCurrency.name,
        'rateNumerator': policy.rateNumerator.toString(),
        'rateDenominator': policy.rateDenominator.toString(),
        'marginNumerator': policy.marginNumerator.toString(),
        'marginDenominator': policy.marginDenominator.toString(),
        'roundingMode': policy.roundingMode.name,
        'effectiveFrom': effectiveFrom.toUtc(),
        'createdByAccountId': actorAccountId,
      },
    );
    final version = FxRateVersion.fromRow(rows.single);
    await transaction.execute(
      Sql.named('''
        INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
        VALUES (@accountId, @resourceKey, @recordKey)
        ON CONFLICT (account_id, resource_key, record_key) DO NOTHING
      '''),
      parameters: {
        'accountId': actorAccountId,
        'resourceKey': resourceKey,
        'recordKey': version.fxRateVersionId.toString(),
      },
    );
    final audit = await _auditEvents.appendInTransaction(
      transaction,
      actorAccountId: actorAccountId,
      operationKey: 'admin.pricing.fx.create',
      resultKey: 'success',
    );
    // The audit store deliberately has no payload field. Keep the local so the
    // creation and its immutable audit fact are committed in the same Tx.
    if (audit.eventId <= 0) throw StateError('FX creation audit failed.');
    return version;
  }

  Future<FxRateVersion?> findById(
    int versionId, {
    Session? session,
    bool forUpdate = false,
  }) async {
    final executor = session ?? _connection;
    final Result rows = await executor.execute(
      Sql.named('''
        SELECT ${_columns()}
        FROM fx_rate_versions
        WHERE fx_rate_version_id = @versionId
        ${forUpdate ? 'FOR UPDATE' : ''}
      '''),
      parameters: {'versionId': versionId},
    );
    return rows.isEmpty ? null : FxRateVersion.fromRow(rows.single);
  }

  Future<FxRateVersion?> markPending({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        UPDATE fx_rate_versions
        SET state = 'pending', approval_id = @approvalId
        WHERE fx_rate_version_id = @versionId
          AND state = 'draft'
          AND approval_id IS NULL
        RETURNING ${_columns()}
      '''),
      parameters: {'versionId': versionId, 'approvalId': approvalId},
    );
    return rows.isEmpty ? null : FxRateVersion.fromRow(rows.single);
  }

  Future<FxRateVersion?> markApproved({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        UPDATE fx_rate_versions
        SET state = 'approved'
        WHERE fx_rate_version_id = @versionId
          AND state = 'pending'
          AND approval_id = @approvalId
        RETURNING ${_columns()}
      '''),
      parameters: {'versionId': versionId, 'approvalId': approvalId},
    );
    return rows.isEmpty ? null : FxRateVersion.fromRow(rows.single);
  }

  Future<FxRateVersion?> markRejected({
    required TxSession transaction,
    required int versionId,
    required int approvalId,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        UPDATE fx_rate_versions
        SET state = 'rejected'
        WHERE fx_rate_version_id = @versionId
          AND state = 'pending'
          AND approval_id = @approvalId
        RETURNING ${_columns()}
      '''),
      parameters: {'versionId': versionId, 'approvalId': approvalId},
    );
    return rows.isEmpty ? null : FxRateVersion.fromRow(rows.single);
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

  static String _columns([String? alias]) {
    final prefix = alias == null ? '' : '$alias.';
    return '''
      ${prefix}fx_rate_version_id, ${prefix}source_currency,
      ${prefix}target_currency, ${prefix}rate_numerator,
      ${prefix}rate_denominator, ${prefix}margin_numerator,
      ${prefix}margin_denominator, ${prefix}rounding_mode,
      ${prefix}effective_from, ${prefix}state, ${prefix}approval_id,
      ${prefix}created_by_account_id, ${prefix}created_at
    ''';
  }
}
