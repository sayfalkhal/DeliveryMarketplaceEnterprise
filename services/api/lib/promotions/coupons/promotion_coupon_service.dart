import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_models.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_repository.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_repository.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';
import 'package:postgres/postgres.dart';

typedef PromotionCouponCheckoutResolution = ({
  PromotionCouponDefinition coupon,
  PromotionDefinitionVersion promotion,
});

class PromotionCouponService {
  PromotionCouponService({
    required PromotionCouponRepository repository,
    required PromotionDefinitionRepository definitions,
    required AuthorizationService authorization,
    required AuditEventStore auditEvents,
  }) : _repository = repository,
       _definitions = definitions,
       _authorization = authorization,
       _auditEvents = auditEvents;

  static const screenKey = 'admin.promotions.coupons';

  final PromotionCouponRepository _repository;
  final PromotionDefinitionRepository _definitions;
  final AuthorizationService _authorization;
  final AuditEventStore _auditEvents;

  /// Returns all promotion versions whose benefits require a coupon code.
  /// Quote calculation uses this to prevent coupon-only benefits from being
  /// applied as an automatic offer when no code was submitted.
  Future<Set<int>> couponPromotionVersionIds({Session? session}) =>
      _repository.listPromotionVersionIds(session: session);

  /// Resolves a customer-entered coupon against trusted database state.
  /// This is an internal quote operation, not a public authorization bypass.
  Future<PromotionCouponCheckoutResolution> resolveForCheckout({
    required String code,
    required DateTime atUtc,
    Session? session,
  }) async {
    _validateInstant(atUtc);
    final canonicalCode = _canonicalCode(code);
    if (canonicalCode.isEmpty) {
      throw const PromotionCouponValidationException();
    }
    final coupon = await _repository.getByCode(canonicalCode, session: session);
    if (coupon == null) throw const PromotionCouponNotFoundException();
    if (!coupon.enabled ||
        atUtc.isBefore(coupon.startsAtUtc) ||
        (coupon.endsAtUtc != null && !atUtc.isBefore(coupon.endsAtUtc!))) {
      throw const PromotionCouponNotEligibleException();
    }
    if (coupon.remainingUses == 0) {
      throw const PromotionCouponExhaustedException();
    }
    final promotion = await _definitions.findByVersionId(
      coupon.promotionVersionId,
      session: session,
    );
    if (promotion == null ||
        !promotion.enabled ||
        promotion.state != PromotionState.approved ||
        !_versionIsEffective(promotion, atUtc)) {
      throw const PromotionCouponPromotionInactiveException();
    }
    return (coupon: coupon, promotion: promotion);
  }

  Future<List<PromotionCouponDefinition>> list(int actorAccountId) async {
    await _require(actorAccountId, AuthorizationAction.view);
    return _repository.list();
  }

  Future<PromotionCouponDefinition> create(
    int actorAccountId,
    PromotionCouponTerms terms,
  ) async {
    await _require(actorAccountId, AuthorizationAction.add);
    final canonicalCode = _canonicalCode(terms.code);
    _validateTerms(terms, canonicalCode);
    final version = await _definitions.findByVersionId(
      terms.promotionVersionId,
    );
    if (version == null) throw const PromotionCouponNotFoundException();
    if (!version.enabled || version.state != PromotionState.approved) {
      throw const PromotionCouponPromotionInactiveException();
    }
    try {
      return await _repository.transaction((transaction) async {
        final created = await _repository.create(
          PromotionCouponTerms(
            promotionVersionId: terms.promotionVersionId,
            code: canonicalCode,
            enabled: terms.enabled,
            startsAtUtc: terms.startsAtUtc,
            endsAtUtc: terms.endsAtUtc,
            maximumUses: terms.maximumUses,
          ),
          session: transaction,
        );
        await _auditEvents.appendInTransaction(
          transaction,
          actorAccountId: actorAccountId,
          operationKey: 'admin.promotions.coupons.create',
          resultKey: 'success',
        );
        return created;
      });
    } on PromotionCouponConflictException {
      rethrow;
    } catch (error) {
      if (_isUniqueViolation(error)) {
        throw const PromotionCouponConflictException();
      }
      rethrow;
    }
  }

  Future<PromotionCouponDefinition> get(
    int actorAccountId,
    int couponId,
  ) async {
    await _require(actorAccountId, AuthorizationAction.view);
    if (couponId <= 0) throw const PromotionCouponValidationException();
    final coupon = await _repository.get(couponId);
    if (coupon == null) throw const PromotionCouponNotFoundException();
    return coupon;
  }

  Future<List<PromotionCouponUse>> listUses(
    int actorAccountId,
    int couponId,
  ) async {
    await _require(actorAccountId, AuthorizationAction.view);
    if (couponId <= 0) throw const PromotionCouponValidationException();
    if (await _repository.get(couponId) == null) {
      throw const PromotionCouponNotFoundException();
    }
    return _repository.listUses(couponId);
  }

  Future<PromotionCouponDefinition> setEnabled(
    int actorAccountId,
    int couponId,
    bool enabled,
  ) async {
    await _require(actorAccountId, AuthorizationAction.edit);
    if (couponId <= 0) throw const PromotionCouponValidationException();
    return _repository.transaction((transaction) async {
      await _repository.lockCoupon(transaction, couponId);
      final current = await _repository.get(couponId, session: transaction);
      if (current == null) throw const PromotionCouponNotFoundException();
      if (current.enabled == enabled) return current;
      final updated = await _repository.setEnabled(
        couponId,
        enabled,
        session: transaction,
      );
      if (updated == null) throw const PromotionCouponNotFoundException();
      await _auditEvents.appendInTransaction(
        transaction,
        actorAccountId: actorAccountId,
        operationKey: 'admin.promotions.coupons.setEnabled',
        resultKey: 'success',
      );
      return updated;
    });
  }

  Future<PromotionCouponPreview> preview(
    int actorAccountId,
    String code,
    DateTime atUtc,
  ) async {
    await _require(actorAccountId, AuthorizationAction.view);
    _validateInstant(atUtc);
    final canonicalCode = _canonicalCode(code);
    if (canonicalCode.isEmpty) {
      return const PromotionCouponPreview(
        status: PromotionCouponPreviewStatus.unknown,
        couponId: null,
        promotionVersionId: null,
        startsAtUtc: null,
        endsAtUtc: null,
        maximumUses: null,
        reservedCount: null,
        usedCount: null,
        remainingUses: null,
      );
    }
    final coupon = await _repository.getByCode(canonicalCode);
    if (coupon == null) {
      return const PromotionCouponPreview(
        status: PromotionCouponPreviewStatus.unknown,
        couponId: null,
        promotionVersionId: null,
        startsAtUtc: null,
        endsAtUtc: null,
        maximumUses: null,
        reservedCount: null,
        usedCount: null,
        remainingUses: null,
      );
    }
    final version = await _definitions.findByVersionId(
      coupon.promotionVersionId,
    );
    final status = !coupon.enabled
        ? PromotionCouponPreviewStatus.disabled
        : atUtc.isBefore(coupon.startsAtUtc)
        ? PromotionCouponPreviewStatus.notStarted
        : coupon.endsAtUtc != null && !atUtc.isBefore(coupon.endsAtUtc!)
        ? PromotionCouponPreviewStatus.expired
        : version == null ||
              !version.enabled ||
              version.state != PromotionState.approved ||
              !_versionIsEffective(version, atUtc)
        ? PromotionCouponPreviewStatus.promotionInactive
        : coupon.remainingUses == 0
        ? PromotionCouponPreviewStatus.exhausted
        : PromotionCouponPreviewStatus.valid;
    return PromotionCouponPreview(
      status: status,
      couponId: coupon.couponId,
      promotionVersionId: coupon.promotionVersionId,
      startsAtUtc: coupon.startsAtUtc,
      endsAtUtc: coupon.endsAtUtc,
      maximumUses: coupon.maximumUses,
      reservedCount: coupon.reservedCount,
      usedCount: coupon.usedCount,
      remainingUses: coupon.remainingUses,
    );
  }

  Future<PromotionCouponUse> reserveUse({
    required String code,
    required DateTime atUtc,
    required String idempotencyKey,
    required String operationReference,
    required PromotionEvaluationInput evaluationInput,
    Session? session,
  }) => session == null
      ? _repository.transaction(
          (transaction) => _reserveUseInTransaction(
            session: transaction,
            code: code,
            atUtc: atUtc,
            idempotencyKey: idempotencyKey,
            operationReference: operationReference,
            evaluationInput: evaluationInput,
          ),
        )
      : _reserveUseInTransaction(
          session: session,
          code: code,
          atUtc: atUtc,
          idempotencyKey: idempotencyKey,
          operationReference: operationReference,
          evaluationInput: evaluationInput,
        );

  Future<PromotionCouponUse> _reserveUseInTransaction({
    required Session session,
    required String code,
    required DateTime atUtc,
    required String idempotencyKey,
    required String operationReference,
    required PromotionEvaluationInput evaluationInput,
  }) async {
    await _lockCouponUseTables(session);
    _validateInstant(atUtc);
    final canonicalCode = _canonicalCode(code);
    _validateReference(idempotencyKey, 'idempotencyKey');
    _validateReference(operationReference, 'operationReference');
    if (canonicalCode.isEmpty ||
        !evaluationInput.atUtc.isAtSameMomentAs(atUtc)) {
      throw const PromotionCouponValidationException();
    }
    final coupon = await _repository.getByCode(canonicalCode, session: session);
    if (coupon == null) throw const PromotionCouponNotFoundException();
    final existingUse = await _repository.findExistingUse(
      couponId: coupon.couponId,
      idempotencyKey: idempotencyKey.trim(),
      operationReference: operationReference.trim(),
      session: session,
    );
    if (existingUse != null) return existingUse;
    final version = await _definitions.findByVersionId(
      coupon.promotionVersionId,
      session: session,
    );
    if (version == null ||
        !version.enabled ||
        version.state != PromotionState.approved) {
      throw const PromotionCouponPromotionInactiveException();
    }
    final result = PromotionEvaluator.evaluate(
      definitions: [version],
      input: evaluationInput,
    );
    final applied = result.applied
        .where((item) => item.promotionVersionId == coupon.promotionVersionId)
        .toList();
    if (applied.isEmpty) throw const PromotionCouponNotEligibleException();
    final discounts = <String, BigInt>{};
    for (final item in applied) {
      discounts[item.currency.name] =
          (discounts[item.currency.name] ?? BigInt.zero) +
          item.customerDiscountMinor;
    }
    final discountSnapshot = <String, String>{
      for (final entry in discounts.entries) entry.key: entry.value.toString(),
    };
    try {
      return await _repository.reserveUse(
        couponId: coupon.couponId,
        promotionVersionId: coupon.promotionVersionId,
        atUtc: atUtc,
        idempotencyKey: idempotencyKey.trim(),
        operationReference: operationReference.trim(),
        discountByCurrency: discountSnapshot,
        session: session,
      );
    } on PromotionCouponNotEligibleException {
      rethrow;
    }
  }

  /// Reserves an already evaluated quote coupon inside the caller's order
  /// transaction. The quote service supplies the server-calculated discount;
  /// this method re-resolves and locks the coupon before recording its use.
  Future<PromotionCouponUse> reserveCalculatedUseInTransaction({
    required Session session,
    required String code,
    required DateTime atUtc,
    required String idempotencyKey,
    required String operationReference,
    required int promotionVersionId,
    required Map<String, String> discountByCurrency,
  }) async {
    await _lockCouponUseTables(session);
    _validateInstant(atUtc);
    _validateReference(idempotencyKey, 'idempotencyKey');
    _validateReference(operationReference, 'operationReference');
    final resolved = await resolveForCheckout(
      code: code,
      atUtc: atUtc,
      session: session,
    );
    if (resolved.promotion.promotionVersionId != promotionVersionId ||
        discountByCurrency.isEmpty ||
        discountByCurrency.values.any(
          (value) => BigInt.tryParse(value) == null,
        )) {
      throw const PromotionCouponNotEligibleException();
    }
    return _repository.reserveUse(
      couponId: resolved.coupon.couponId,
      promotionVersionId: promotionVersionId,
      atUtc: atUtc,
      idempotencyKey: idempotencyKey.trim(),
      operationReference: operationReference.trim(),
      discountByCurrency: discountByCurrency,
      session: session,
    );
  }

  Future<void> _lockCouponUseTables(Session session) => session.execute('''
    LOCK TABLE promotion_coupons, promotion_coupon_uses IN EXCLUSIVE MODE
  ''');

  Future<PromotionCouponUse> consumeUse({
    required int couponUseId,
    required DateTime atUtc,
    required String idempotencyKey,
    required String operationReference,
  }) {
    _validateUseInput(couponUseId, atUtc, idempotencyKey, operationReference);
    return _repository.consumeUse(
      couponUseId: couponUseId,
      atUtc: atUtc,
      idempotencyKey: idempotencyKey.trim(),
      operationReference: operationReference.trim(),
    );
  }

  Future<PromotionCouponUse> cancelUse({
    required int couponUseId,
    required DateTime atUtc,
    required String idempotencyKey,
    required String operationReference,
  }) {
    _validateUseInput(couponUseId, atUtc, idempotencyKey, operationReference);
    return _repository.cancelUse(
      couponUseId: couponUseId,
      atUtc: atUtc,
      idempotencyKey: idempotencyKey.trim(),
      operationReference: operationReference.trim(),
    );
  }

  Future<void> _require(int actorAccountId, AuthorizationAction action) async {
    if (actorAccountId <= 0 ||
        !await _authorization.allowsAction(
          accountId: actorAccountId,
          screenKey: screenKey,
          action: action,
        )) {
      throw const PromotionCouponAuthorizationException();
    }
  }

  String _canonicalCode(String code) => code.trim().toLowerCase();

  bool _versionIsEffective(PromotionDefinitionVersion version, DateTime atUtc) {
    final afterStart = version.includeStart
        ? !atUtc.isBefore(version.startsAtUtc)
        : atUtc.isAfter(version.startsAtUtc);
    if (!afterStart) return false;
    final end = version.endsAtUtc;
    if (end == null) return true;
    return version.includeEnd == true
        ? !atUtc.isAfter(end)
        : atUtc.isBefore(end);
  }

  void _validateTerms(PromotionCouponTerms terms, String canonicalCode) {
    if (terms.promotionVersionId <= 0 ||
        canonicalCode.isEmpty ||
        !terms.startsAtUtc.isUtc ||
        (terms.endsAtUtc != null &&
            (!terms.endsAtUtc!.isUtc ||
                !terms.endsAtUtc!.isAfter(terms.startsAtUtc))) ||
        (terms.maximumUses != null && terms.maximumUses! <= 0)) {
      throw const PromotionCouponValidationException();
    }
  }

  void _validateInstant(DateTime atUtc) {
    if (!atUtc.isUtc) throw const PromotionCouponValidationException();
  }

  void _validateReference(String value, String field) {
    if (value.trim().isEmpty) {
      throw PromotionCouponValidationException(field);
    }
  }

  void _validateUseInput(
    int couponUseId,
    DateTime atUtc,
    String idempotencyKey,
    String operationReference,
  ) {
    if (couponUseId <= 0) throw const PromotionCouponValidationException();
    _validateInstant(atUtc);
    _validateReference(idempotencyKey, 'idempotencyKey');
    _validateReference(operationReference, 'operationReference');
  }

  bool _isUniqueViolation(Object error) =>
      error is ServerException && error.code == '23505';
}

class PromotionCouponAuthorizationException implements Exception {
  const PromotionCouponAuthorizationException();
}

class PromotionCouponValidationException implements Exception {
  const PromotionCouponValidationException([this.field]);

  final String? field;
}

class PromotionCouponConflictException implements Exception {
  const PromotionCouponConflictException();
}

class PromotionCouponPromotionInactiveException implements Exception {
  const PromotionCouponPromotionInactiveException();
}
