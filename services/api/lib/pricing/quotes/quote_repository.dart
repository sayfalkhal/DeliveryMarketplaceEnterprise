import 'dart:convert';

import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:postgres/postgres.dart';

final class QuoteRepository {
  QuoteRepository(this._connection);

  final Connection _connection;

  Future<QuoteSnapshot> createSnapshot({
    required int customerAccountId,
    required int? repriceOfQuoteId,
    required QuoteRequest request,
    required QuotePublicSnapshot publicSnapshot,
    required Map<String, Object?> privateSnapshot,
    required Map<String, Object?> sourceVersions,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        INSERT INTO quote_snapshots (
          customer_account_id, reprice_of_quote_id, request_snapshot,
          public_snapshot, private_snapshot, source_versions
        ) VALUES (
          @customerAccountId, @repriceOfQuoteId, @requestSnapshot::jsonb,
          @publicSnapshot::jsonb, @privateSnapshot::jsonb, @sourceVersions::jsonb
        )
        RETURNING quote_id, customer_account_id, reprice_of_quote_id,
                  request_snapshot, public_snapshot, private_snapshot,
                  source_versions, created_at
      '''),
      parameters: {
        'customerAccountId': customerAccountId,
        'repriceOfQuoteId': repriceOfQuoteId,
        'requestSnapshot': jsonEncode(request.toJson()),
        'publicSnapshot': jsonEncode(publicSnapshot.toJson()),
        'privateSnapshot': jsonEncode(privateSnapshot),
        'sourceVersions': jsonEncode(sourceVersions),
      },
    );
    return _fromRow(rows.single.toList());
  }

  Future<QuoteSnapshot?> findOwned({
    required int customerAccountId,
    required int quoteId,
  }) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT quote_id, customer_account_id, reprice_of_quote_id,
               request_snapshot, public_snapshot, private_snapshot,
               source_versions, created_at
        FROM quote_snapshots
        WHERE quote_id=@quoteId AND customer_account_id=@customerAccountId
      '''),
      parameters: {'quoteId': quoteId, 'customerAccountId': customerAccountId},
    );
    return rows.isEmpty ? null : _fromRow(rows.single.toList());
  }

  QuoteSnapshot _fromRow(List<Object?> row) => QuoteSnapshot(
    quoteId: row[0] as int,
    customerAccountId: row[1] as int,
    repriceOfQuoteId: row[2] as int?,
    request: QuoteRequest.fromJson(_jsonObject(row[3])),
    publicSnapshot: QuotePublicSnapshot.fromJson(_jsonObject(row[4])),
    privateSnapshot: _jsonObject(row[5]),
    sourceVersions: _jsonObject(row[6]),
    createdAtUtc: (row[7] as DateTime).toUtc(),
  );

  Map<String, Object?> _jsonObject(Object? value) {
    final decoded = value is String ? jsonDecode(value) : value;
    if (decoded is! Map) throw const QuoteConflictException();
    return Map<String, Object?>.unmodifiable(
      Map<String, Object?>.from(decoded),
    );
  }
}
