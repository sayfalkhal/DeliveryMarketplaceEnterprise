import 'dart:convert';

import 'package:delivery_marketplace_api/loyalty/loyalty_models.dart';
import 'package:postgres/postgres.dart';

final class LoyaltyRepository {
  LoyaltyRepository(this._connection);

  final dynamic _connection;

  Future<T> transaction<T>(Future<T> Function(TxSession transaction) action) =>
      _connection.runTx<T>(action);

  Future<List<LoyaltyProgramVersion>> listProgramVersions() async {
    final Result rows = await _connection.execute('''
      SELECT ${_programColumns()}
      FROM loyalty_program_versions
      ORDER BY version_number DESC
    ''');
    return rows
        .map((row) => LoyaltyProgramVersion.fromRow(row.toList()))
        .toList(growable: false);
  }

  Future<LoyaltyProgramVersion?> findProgramVersion(
    int programVersionId, {
    Session? session,
    bool forUpdate = false,
  }) async {
    final Result rows = await (session ?? _connection).execute(
      Sql.named('''
        SELECT ${_programColumns()}
        FROM loyalty_program_versions
        WHERE program_version_id=@programVersionId
        ${forUpdate ? 'FOR UPDATE' : ''}
      '''),
      parameters: {'programVersionId': programVersionId},
    );
    return rows.isEmpty
        ? null
        : LoyaltyProgramVersion.fromRow(rows.single.toList());
  }

  Future<LoyaltyProgramVersion> createProgramVersion({
    required TxSession transaction,
    required int actorAccountId,
    required Map<String, Object?> configuration,
  }) async {
    // The fixed transaction lock only serializes version-number allocation.
    await transaction.execute('SELECT pg_advisory_xact_lock(47047)');
    final Result numberRows = await transaction.execute('''
      SELECT COALESCE(MAX(version_number), 0) + 1
      FROM loyalty_program_versions
    ''');
    final versionNumber = numberRows.single[0] as int;
    final Result rows = await transaction.execute(
      Sql.named('''
        INSERT INTO loyalty_program_versions
          (version_number, configuration, enabled, created_by_account_id)
        VALUES (@versionNumber, @configuration::jsonb, FALSE, @actorAccountId)
        RETURNING ${_programColumns()}
      '''),
      parameters: {
        'versionNumber': versionNumber,
        'configuration': jsonEncode(configuration),
        'actorAccountId': actorAccountId,
      },
    );
    return LoyaltyProgramVersion.fromRow(rows.single.toList());
  }

  Future<LoyaltyProgramVersion?> setProgramVersionEnabled({
    required TxSession transaction,
    required int programVersionId,
    required bool enabled,
  }) async {
    final Result rows = await transaction.execute(
      Sql.named('''
        UPDATE loyalty_program_versions SET enabled=@enabled
        WHERE program_version_id=@programVersionId
        RETURNING ${_programColumns()}
      '''),
      parameters: {'programVersionId': programVersionId, 'enabled': enabled},
    );
    return rows.isEmpty
        ? null
        : LoyaltyProgramVersion.fromRow(rows.single.toList());
  }

  Future<bool> isCustomerAccount({
    required int accountId,
    Session? session,
    bool forUpdate = false,
  }) async {
    final Result rows = await (session ?? _connection).execute(
      Sql.named('''
        SELECT a.account_id
        FROM accounts a
        INNER JOIN roles r ON r.role_id=a.role_id
        WHERE a.account_id=@accountId AND r.role_key='customer'
        ${forUpdate ? 'FOR SHARE OF a' : ''}
      '''),
      parameters: {'accountId': accountId},
    );
    return rows.isNotEmpty;
  }

  Future<BigInt> balanceForCustomer(int customerAccountId) async {
    if (!await isCustomerAccount(accountId: customerAccountId)) {
      throw const LoyaltyCustomerNotFoundException();
    }
    final Result rows = await _connection.execute(
      Sql.named('''
        SELECT points_balance::text
        FROM loyalty_customer_balances
        WHERE customer_account_id=@customerAccountId
      '''),
      parameters: {'customerAccountId': customerAccountId},
    );
    return rows.isEmpty ? BigInt.zero : BigInt.parse(rows.single[0] as String);
  }

  Future<List<LoyaltyLedgerEntry>> listEntries({
    required int customerAccountId,
    required int limit,
    int? beforeEntryId,
  }) async {
    if (!await isCustomerAccount(accountId: customerAccountId)) {
      throw const LoyaltyCustomerNotFoundException();
    }
    final Result rows = await _connection.execute(
      Sql.named('''
        SELECT ${_entryColumns()}
        FROM loyalty_ledger_entries
        WHERE customer_account_id=@customerAccountId
          AND (@beforeEntryId::BIGINT IS NULL OR loyalty_entry_id < @beforeEntryId)
        ORDER BY loyalty_entry_id DESC
        LIMIT @limit
      '''),
      parameters: {
        'customerAccountId': customerAccountId,
        'beforeEntryId': beforeEntryId,
        'limit': limit,
      },
    );
    return rows
        .map((row) => LoyaltyLedgerEntry.fromRow(row.toList()))
        .toList(growable: false);
  }

  Future<LoyaltyRecordedEvent> applyTrustedEvent({
    required TxSession transaction,
    required int customerAccountId,
    required int programVersionId,
    required String sourceKey,
    required String sourceReference,
    required LoyaltyEventKind kind,
    required BigInt pointsDelta,
    required DateTime occurredAtUtc,
  }) async {
    if (!await isCustomerAccount(
      accountId: customerAccountId,
      session: transaction,
      forUpdate: true,
    )) {
      throw const LoyaltyCustomerNotFoundException();
    }

    await transaction.execute(
      Sql.named('''
        INSERT INTO loyalty_customer_balances (customer_account_id, points_balance)
        VALUES (@customerAccountId, 0)
        ON CONFLICT (customer_account_id) DO NOTHING
      '''),
      parameters: {'customerAccountId': customerAccountId},
    );
    final Result balanceRows = await transaction.execute(
      Sql.named('''
        SELECT points_balance::text FROM loyalty_customer_balances
        WHERE customer_account_id=@customerAccountId FOR UPDATE
      '''),
      parameters: {'customerAccountId': customerAccountId},
    );
    final currentBalance = BigInt.parse(balanceRows.single[0] as String);

    final Result existingRows = await transaction.execute(
      Sql.named('''
        SELECT ${_entryColumns()}
        FROM loyalty_ledger_entries
        WHERE customer_account_id=@customerAccountId
          AND source_key=@sourceKey AND source_reference=@sourceReference
      '''),
      parameters: {
        'customerAccountId': customerAccountId,
        'sourceKey': sourceKey,
        'sourceReference': sourceReference,
      },
    );
    if (existingRows.isNotEmpty) {
      final existing = LoyaltyLedgerEntry.fromRow(existingRows.single.toList());
      if (existing.programVersionId != programVersionId ||
          existing.kind != kind ||
          existing.pointsDelta != pointsDelta ||
          !existing.occurredAtUtc.isAtSameMomentAs(occurredAtUtc)) {
        throw const LoyaltyEventConflictException();
      }
      return LoyaltyRecordedEvent(entry: existing, created: false);
    }

    final version = await findProgramVersion(
      programVersionId,
      session: transaction,
      forUpdate: true,
    );
    if (version == null) throw const LoyaltyProgramNotFoundException();
    if (!version.enabled) throw const LoyaltyProgramInactiveException();

    final nextBalance = currentBalance + pointsDelta;
    if (nextBalance < BigInt.zero) {
      throw const LoyaltyInsufficientBalanceException();
    }
    if (nextBalance > _maxSignedBigInt) {
      throw const LoyaltyBalanceOverflowException();
    }

    final Result balanceUpdate = await transaction.execute(
      Sql.named('''
        UPDATE loyalty_customer_balances
        SET points_balance=@points::BIGINT, updated_at=now()
        WHERE customer_account_id=@customerAccountId
        RETURNING points_balance::text
      '''),
      parameters: {
        'customerAccountId': customerAccountId,
        'points': nextBalance.toString(),
      },
    );
    final Result rows = await transaction.execute(
      Sql.named('''
        INSERT INTO loyalty_ledger_entries (
          customer_account_id, program_version_id, source_key, source_reference,
          event_kind, points_delta, balance_after, occurred_at
        ) VALUES (
          @customerAccountId, @programVersionId, @sourceKey, @sourceReference,
          @kind, @pointsDelta::BIGINT, @balanceAfter::BIGINT, @occurredAtUtc
        )
        RETURNING ${_entryColumns()}
      '''),
      parameters: {
        'customerAccountId': customerAccountId,
        'programVersionId': programVersionId,
        'sourceKey': sourceKey,
        'sourceReference': sourceReference,
        'kind': kind.name,
        'pointsDelta': pointsDelta.toString(),
        'balanceAfter': balanceUpdate.single[0] as String,
        'occurredAtUtc': occurredAtUtc,
      },
    );
    return LoyaltyRecordedEvent(
      entry: LoyaltyLedgerEntry.fromRow(rows.single.toList()),
      created: true,
    );
  }

  static final _maxSignedBigInt = BigInt.parse(
    '9223372036854775807',
  ); // PostgreSQL signed BIGINT maximum.

  static String _programColumns() =>
      'program_version_id, version_number, configuration, enabled, '
      'created_by_account_id, created_at';

  static String _entryColumns() =>
      'loyalty_entry_id, customer_account_id, program_version_id, source_key, '
      'source_reference, event_kind, points_delta::text, balance_after::text, '
      'occurred_at, created_at';
}

final class LoyaltyRecordedEvent {
  const LoyaltyRecordedEvent({required this.entry, required this.created});

  final LoyaltyLedgerEntry entry;
  final bool created;
}
