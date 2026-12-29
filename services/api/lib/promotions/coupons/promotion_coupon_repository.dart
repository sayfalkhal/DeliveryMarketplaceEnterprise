import 'dart:convert';

import 'package:postgres/postgres.dart';

import 'promotion_coupon_models.dart';

class PromotionCouponRepository {
  PromotionCouponRepository(this._connection);

  final Connection _connection;

  Future<T> transaction<T>(Future<T> Function(TxSession transaction) action) =>
      _connection.runTx<T>(action);

  Future<List<PromotionCouponDefinition>> list() async {
    final rows = await _connection.execute('''
      SELECT c.coupon_id, c.promotion_version_id, c.code, c.enabled,
             c.starts_at, c.ends_at, c.maximum_uses,
             COUNT(u.coupon_use_id) FILTER (WHERE u.status='reserved'),
             COUNT(u.coupon_use_id) FILTER (WHERE u.status='consumed')
      FROM promotion_coupons c
      LEFT JOIN promotion_coupon_uses u ON u.coupon_id=c.coupon_id
      GROUP BY c.coupon_id
      ORDER BY c.coupon_id
    ''');
    return [for (final row in rows) _definition(row)];
  }

  Future<PromotionCouponDefinition?> get(
    int couponId, {
    Session? session,
  }) async {
    final rows = await (session ?? _connection).execute(
      Sql.named('''
        SELECT c.coupon_id, c.promotion_version_id, c.code, c.enabled,
               c.starts_at, c.ends_at, c.maximum_uses,
               COUNT(u.coupon_use_id) FILTER (WHERE u.status='reserved'),
               COUNT(u.coupon_use_id) FILTER (WHERE u.status='consumed')
        FROM promotion_coupons c
        LEFT JOIN promotion_coupon_uses u ON u.coupon_id=c.coupon_id
        WHERE c.coupon_id=@couponId
        GROUP BY c.coupon_id
      '''),
      parameters: {'couponId': couponId},
    );
    return rows.isEmpty ? null : _definition(rows.single);
  }

  Future<PromotionCouponDefinition?> getByCode(
    String canonicalCode, {
    Session? session,
  }) async {
    final rows = await (session ?? _connection).execute(
      Sql.named('''
        SELECT c.coupon_id, c.promotion_version_id, c.code, c.enabled,
               c.starts_at, c.ends_at, c.maximum_uses,
               COUNT(u.coupon_use_id) FILTER (WHERE u.status='reserved'),
               COUNT(u.coupon_use_id) FILTER (WHERE u.status='consumed')
        FROM promotion_coupons c
        LEFT JOIN promotion_coupon_uses u ON u.coupon_id=c.coupon_id
        WHERE c.code=@code
        GROUP BY c.coupon_id
      '''),
      parameters: {'code': canonicalCode},
    );
    return rows.isEmpty ? null : _definition(rows.single);
  }

  /// Promotion versions backed by coupon codes must not be applied as
  /// automatic offers when a customer did not submit the corresponding code.
  Future<Set<int>> listPromotionVersionIds({Session? session}) async {
    final rows = await (session ?? _connection).execute(
      'SELECT DISTINCT promotion_version_id FROM promotion_coupons',
    );
    return rows.map((row) => row[0] as int).toSet();
  }

  Future<List<PromotionCouponUse>> listUses(int couponId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT coupon_use_id, coupon_id, idempotency_key, operation_reference,
               status, reserved_at, consumed_at, cancelled_at,
               promotion_version_id, discount_by_currency
        FROM promotion_coupon_uses
        WHERE coupon_id=@couponId
        ORDER BY coupon_use_id
      '''),
      parameters: {'couponId': couponId},
    );
    return [for (final row in rows) _use(row)];
  }

  Future<PromotionCouponUse?> findExistingUse({
    required int couponId,
    required String idempotencyKey,
    required String operationReference,
    Session? session,
  }) async {
    final keyRows = await (session ?? _connection).execute(
      Sql.named('''
        SELECT coupon_use_id, coupon_id, idempotency_key, operation_reference,
               status, reserved_at, consumed_at, cancelled_at,
               promotion_version_id, discount_by_currency
        FROM promotion_coupon_uses
        WHERE coupon_id=@couponId AND idempotency_key=@idempotencyKey
      '''),
      parameters: {'couponId': couponId, 'idempotencyKey': idempotencyKey},
    );
    if (keyRows.isNotEmpty) {
      final existing = _use(keyRows.single);
      if (existing.operationReference != operationReference) {
        throw const PromotionCouponUseConflictException();
      }
      return existing;
    }
    final referenceRows = await (session ?? _connection).execute(
      Sql.named('''
        SELECT coupon_use_id, coupon_id, idempotency_key, operation_reference,
               status, reserved_at, consumed_at, cancelled_at,
               promotion_version_id, discount_by_currency
        FROM promotion_coupon_uses
        WHERE coupon_id=@couponId AND operation_reference=@operationReference
      '''),
      parameters: {
        'couponId': couponId,
        'operationReference': operationReference,
      },
    );
    return referenceRows.isEmpty ? null : _use(referenceRows.single);
  }

  Future<PromotionCouponDefinition> create(
    PromotionCouponTerms terms, {
    Session? session,
  }) async {
    final rows = await (session ?? _connection).execute(
      Sql.named('''
        INSERT INTO promotion_coupons
          (promotion_version_id, code, enabled, starts_at, ends_at, maximum_uses)
        VALUES
          (@promotionVersionId, @code, @enabled, @startsAtUtc, @endsAtUtc, @maximumUses)
        RETURNING coupon_id
      '''),
      parameters: {
        'promotionVersionId': terms.promotionVersionId,
        'code': terms.code,
        'enabled': terms.enabled,
        'startsAtUtc': terms.startsAtUtc,
        'endsAtUtc': terms.endsAtUtc,
        'maximumUses': terms.maximumUses,
      },
    );
    return (await get(rows.single[0] as int, session: session))!;
  }

  Future<void> lockCoupon(TxSession transaction, int couponId) async {
    final rows = await transaction.execute(
      Sql.named('''
        SELECT coupon_id FROM promotion_coupons
        WHERE coupon_id=@couponId FOR UPDATE
      '''),
      parameters: {'couponId': couponId},
    );
    if (rows.isEmpty) throw const PromotionCouponNotFoundException();
  }

  Future<PromotionCouponDefinition?> setEnabled(
    int couponId,
    bool enabled, {
    Session? session,
  }) async {
    final rows = await (session ?? _connection).execute(
      Sql.named('''
        UPDATE promotion_coupons SET enabled=@enabled
        WHERE coupon_id=@couponId RETURNING coupon_id
      '''),
      parameters: {'couponId': couponId, 'enabled': enabled},
    );
    return rows.isEmpty ? null : get(couponId, session: session);
  }

  Future<PromotionCouponUse> reserveUse({
    required int couponId,
    required int promotionVersionId,
    required DateTime atUtc,
    required String idempotencyKey,
    required String operationReference,
    required Map<String, String> discountByCurrency,
    Session? session,
  }) {
    if (session != null) {
      return _reserveUse(
        session: session,
        couponId: couponId,
        promotionVersionId: promotionVersionId,
        atUtc: atUtc,
        idempotencyKey: idempotencyKey,
        operationReference: operationReference,
        discountByCurrency: discountByCurrency,
      );
    }
    return _connection.runTx(
      (transaction) => _reserveUse(
        session: transaction,
        couponId: couponId,
        promotionVersionId: promotionVersionId,
        atUtc: atUtc,
        idempotencyKey: idempotencyKey,
        operationReference: operationReference,
        discountByCurrency: discountByCurrency,
      ),
    );
  }

  Future<PromotionCouponUse> _reserveUse({
    required Session session,
    required int couponId,
    required int promotionVersionId,
    required DateTime atUtc,
    required String idempotencyKey,
    required String operationReference,
    required Map<String, String> discountByCurrency,
  }) async {
    final transaction = session;

    final couponRows = await transaction.execute(
      Sql.named('''
        SELECT enabled, starts_at, ends_at, maximum_uses, promotion_version_id
        FROM promotion_coupons WHERE coupon_id=@couponId FOR UPDATE
      '''),
      parameters: {'couponId': couponId},
    );
    if (couponRows.isEmpty) throw const PromotionCouponNotFoundException();

    final keyRows = await transaction.execute(
      Sql.named('''
        SELECT coupon_use_id, coupon_id, idempotency_key, operation_reference,
               status, reserved_at, consumed_at, cancelled_at,
               promotion_version_id, discount_by_currency
        FROM promotion_coupon_uses
        WHERE coupon_id=@couponId AND idempotency_key=@idempotencyKey
      '''),
      parameters: {'couponId': couponId, 'idempotencyKey': idempotencyKey},
    );
    if (keyRows.isNotEmpty) {
      final existing = _use(keyRows.single);
      if (existing.operationReference != operationReference) {
        throw const PromotionCouponUseConflictException();
      }
      return existing;
    }

    final referenceRows = await transaction.execute(
      Sql.named('''
        SELECT coupon_use_id, coupon_id, idempotency_key, operation_reference,
               status, reserved_at, consumed_at, cancelled_at,
               promotion_version_id, discount_by_currency
        FROM promotion_coupon_uses
        WHERE coupon_id=@couponId AND operation_reference=@operationReference
      '''),
      parameters: {
        'couponId': couponId,
        'operationReference': operationReference,
      },
    );
    if (referenceRows.isNotEmpty) return _use(referenceRows.single);

    final coupon = couponRows.single;
    if (coupon[0] != true ||
        atUtc.isBefore(coupon[1] as DateTime) ||
        (coupon[2] != null && !atUtc.isBefore(coupon[2] as DateTime)) ||
        coupon[4] != promotionVersionId) {
      throw const PromotionCouponNotEligibleException();
    }
    final maximum = coupon[3] as int?;
    if (maximum != null) {
      final countRows = await transaction.execute(
        Sql.named('''
          SELECT COUNT(*) FROM promotion_coupon_uses
          WHERE coupon_id=@couponId AND status IN ('reserved','consumed')
        '''),
        parameters: {'couponId': couponId},
      );
      if ((countRows.single[0] as int) >= maximum) {
        throw const PromotionCouponExhaustedException();
      }
    }

    final rows = await transaction.execute(
      Sql.named('''
        INSERT INTO promotion_coupon_uses
          (coupon_id,promotion_version_id,idempotency_key,operation_reference,
           discount_by_currency,status,reserved_at)
        VALUES (@couponId,@promotionVersionId,@idempotencyKey,@operationReference,
                @discountByCurrency::jsonb,'reserved',@atUtc)
        RETURNING coupon_use_id,coupon_id,idempotency_key,operation_reference,
                  status,reserved_at,consumed_at,cancelled_at,promotion_version_id,
                  discount_by_currency
      '''),
      parameters: {
        'couponId': couponId,
        'promotionVersionId': promotionVersionId,
        'idempotencyKey': idempotencyKey,
        'operationReference': operationReference,
        'discountByCurrency': jsonEncode(discountByCurrency),
        'atUtc': atUtc,
      },
    );
    return _use(rows.single);
  }

  Future<PromotionCouponUse> consumeUse({
    required int couponUseId,
    required DateTime atUtc,
    required String idempotencyKey,
    required String operationReference,
  }) => _transition(
    couponUseId: couponUseId,
    atUtc: atUtc,
    idempotencyKey: idempotencyKey,
    operationReference: operationReference,
    nextStatus: PromotionCouponUseStatus.consumed,
  );

  Future<PromotionCouponUse> cancelUse({
    required int couponUseId,
    required DateTime atUtc,
    required String idempotencyKey,
    required String operationReference,
  }) => _transition(
    couponUseId: couponUseId,
    atUtc: atUtc,
    idempotencyKey: idempotencyKey,
    operationReference: operationReference,
    nextStatus: PromotionCouponUseStatus.cancelled,
  );

  Future<PromotionCouponUse> _transition({
    required int couponUseId,
    required DateTime atUtc,
    required String idempotencyKey,
    required String operationReference,
    required PromotionCouponUseStatus nextStatus,
  }) => _connection.runTx((transaction) async {
    final rows = await transaction.execute(
      Sql.named('''
        SELECT coupon_use_id,coupon_id,idempotency_key,operation_reference,
               status,reserved_at,consumed_at,cancelled_at,promotion_version_id,
               discount_by_currency
        FROM promotion_coupon_uses WHERE coupon_use_id=@couponUseId FOR UPDATE
      '''),
      parameters: {'couponUseId': couponUseId},
    );
    if (rows.isEmpty) throw const PromotionCouponUseNotFoundException();
    final existing = _use(rows.single);
    if (existing.idempotencyKey != idempotencyKey ||
        existing.operationReference != operationReference) {
      throw const PromotionCouponUseConflictException();
    }
    if (existing.status == nextStatus) return existing;
    if (existing.status != PromotionCouponUseStatus.reserved ||
        atUtc.isBefore(existing.reservedAtUtc)) {
      throw const PromotionCouponUseTransitionException();
    }
    final column = nextStatus == PromotionCouponUseStatus.consumed
        ? 'consumed_at'
        : 'cancelled_at';
    final updated = await transaction.execute(
      Sql.named('''
        UPDATE promotion_coupon_uses SET status=@status, $column=@atUtc
        WHERE coupon_use_id=@couponUseId
        RETURNING coupon_use_id,coupon_id,idempotency_key,operation_reference,
                  status,reserved_at,consumed_at,cancelled_at,promotion_version_id,
                  discount_by_currency
      '''),
      parameters: {
        'couponUseId': couponUseId,
        'status': nextStatus.name,
        'atUtc': atUtc,
      },
    );
    return _use(updated.single);
  });

  PromotionCouponDefinition _definition(ResultRow row) {
    final maximumUses = row[6] as int?;
    final reservedCount = row[7] as int;
    final usedCount = row[8] as int;
    return PromotionCouponDefinition(
      couponId: row[0] as int,
      promotionVersionId: row[1] as int,
      code: row[2] as String,
      enabled: row[3] as bool,
      startsAtUtc: (row[4] as DateTime).toUtc(),
      endsAtUtc: (row[5] as DateTime?)?.toUtc(),
      maximumUses: maximumUses,
      reservedCount: reservedCount,
      usedCount: usedCount,
      remainingUses: maximumUses == null
          ? null
          : maximumUses - reservedCount - usedCount,
    );
  }

  PromotionCouponUse _use(ResultRow row) {
    final rawDiscounts = row[9];
    final decodedDiscounts = rawDiscounts is String
        ? jsonDecode(rawDiscounts)
        : rawDiscounts;
    return PromotionCouponUse(
      couponUseId: row[0] as int,
      couponId: row[1] as int,
      idempotencyKey: row[2] as String,
      operationReference: row[3] as String,
      status: PromotionCouponUseStatus.values.byName(row[4] as String),
      reservedAtUtc: (row[5] as DateTime).toUtc(),
      consumedAtUtc: (row[6] as DateTime?)?.toUtc(),
      cancelledAtUtc: (row[7] as DateTime?)?.toUtc(),
      promotionVersionId: row[8] as int,
      discountByCurrency: Map<String, String>.from(decodedDiscounts as Map),
    );
  }
}

class PromotionCouponNotFoundException implements Exception {
  const PromotionCouponNotFoundException();
}

class PromotionCouponUseNotFoundException implements Exception {
  const PromotionCouponUseNotFoundException();
}

class PromotionCouponUseConflictException implements Exception {
  const PromotionCouponUseConflictException();
}

class PromotionCouponExhaustedException implements Exception {
  const PromotionCouponExhaustedException();
}

class PromotionCouponNotEligibleException implements Exception {
  const PromotionCouponNotEligibleException();
}

class PromotionCouponUseTransitionException implements Exception {
  const PromotionCouponUseTransitionException();
}
