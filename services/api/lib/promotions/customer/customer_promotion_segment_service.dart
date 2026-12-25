import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_offer_models.dart';
import 'package:delivery_marketplace_api/promotions/customer/customer_offer_repository.dart';
import 'package:postgres/postgres.dart';

final class CustomerPromotionSegmentService {
  CustomerPromotionSegmentService({
    required CustomerOfferRepository repository,
    required AuthorizationService authorization,
  }) : _repository = repository,
       _authorization = authorization;

  static const screenKey = 'admin.customer-promotion-segments';
  static const resourceKey = CustomerOfferRepository.resourceKey;

  String get targetAccountResourceKey => _repository.targetAccountResourceKey;

  final CustomerOfferRepository _repository;
  final AuthorizationService _authorization;

  Future<List<CustomerPromotionSegment>> list({
    required int actorAccountId,
  }) async {
    if (!await _authorization.allowsAction(
      accountId: actorAccountId,
      screenKey: screenKey,
      action: AuthorizationAction.view,
    )) {
      throw const CustomerPromotionSegmentAuthorizationException();
    }
    return _repository.segmentsForStaff(accountId: actorAccountId);
  }

  Future<void> create({
    required int actorAccountId,
    required String segmentKey,
  }) async {
    if (actorAccountId <= 0 || !_validKey(segmentKey)) {
      throw const CustomerOfferValidationException();
    }
    if (!await _authorization.allowsAction(
      accountId: actorAccountId,
      screenKey: screenKey,
      action: AuthorizationAction.add,
    )) {
      throw const CustomerPromotionSegmentAuthorizationException();
    }
    try {
      await _repository.createSegment(
        actorAccountId: actorAccountId,
        segmentKey: segmentKey,
      );
    } on ServerException catch (error) {
      if (error.code == '23505') {
        throw const CustomerPromotionSegmentConflictException();
      }
      rethrow;
    }
  }

  Future<void> addMember({
    required int actorAccountId,
    required String segmentKey,
    required int customerAccountId,
  }) async {
    await _requireScope(actorAccountId, segmentKey, customerAccountId);
    if (customerAccountId <= 0) throw const CustomerOfferValidationException();
    if (!await _repository.addMember(
      actorAccountId: actorAccountId,
      segmentKey: segmentKey,
      customerAccountId: customerAccountId,
    )) {
      throw const CustomerPromotionSegmentNotFoundException();
    }
  }

  Future<void> removeMember({
    required int actorAccountId,
    required String segmentKey,
    required int customerAccountId,
  }) async {
    await _requireScope(actorAccountId, segmentKey, customerAccountId);
    if (customerAccountId <= 0) throw const CustomerOfferValidationException();
    if (!await _repository.removeMember(
      actorAccountId: actorAccountId,
      segmentKey: segmentKey,
      customerAccountId: customerAccountId,
    )) {
      throw const CustomerPromotionSegmentNotFoundException();
    }
  }

  Future<void> _requireScope(
    int actorAccountId,
    String segmentKey,
    int customerAccountId,
  ) async {
    if (actorAccountId <= 0 || !_validKey(segmentKey)) {
      throw const CustomerOfferValidationException();
    }
    final hasSegmentScope = await _authorization.allowsRecordAction(
      accountId: actorAccountId,
      screenKey: screenKey,
      action: AuthorizationAction.edit,
      resourceKey: resourceKey,
      recordKey: segmentKey,
    );
    final hasTargetAccountScope = await _authorization.allowsRecordAction(
      accountId: actorAccountId,
      screenKey: screenKey,
      action: AuthorizationAction.edit,
      resourceKey: targetAccountResourceKey,
      recordKey: customerAccountId.toString(),
    );
    if (!hasSegmentScope || !hasTargetAccountScope) {
      throw const CustomerPromotionSegmentAuthorizationException();
    }
  }

  bool _validKey(String value) =>
      RegExp(r'^[a-z][a-z0-9._-]{0,63}$').hasMatch(value) &&
      value == value.trim();
}
