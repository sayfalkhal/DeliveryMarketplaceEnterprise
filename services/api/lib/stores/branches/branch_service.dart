import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';

import 'branch_repository.dart';
import 'store_branch.dart';

class BranchService {
  BranchService({
    required BranchRepository repository,
    required AuthorizationService authorization,
  }) : _repository = repository,
       _authorization = authorization;

  final BranchRepository _repository;
  final AuthorizationService _authorization;

  Future<List<StoreBranch>> listAdminBranches({
    required int actorAccountId,
    required int storeId,
  }) async {
    await _authorize(actorAccountId, AuthorizationAction.view);
    _validateId(storeId, 'storeId');
    if (!await _repository.storeExists(storeId))
      throw const BranchNotFoundException();
    return _repository.listAdminBranches(storeId);
  }

  Future<List<StoreBranch>> listPublicBranches({required int storeId}) async {
    _validateId(storeId, 'storeId');
    return _repository.listPublicBranches(storeId);
  }

  Future<StoreBranch> createBranch({
    required int actorAccountId,
    required int storeId,
    required String address,
    required double latitude,
    required double longitude,
    required String phone,
    required String openingHours,
    required String deliveryZone,
    required bool isVisible,
  }) async {
    await _authorize(actorAccountId, AuthorizationAction.add);
    _validateId(storeId, 'storeId');
    _validateFields(
      address,
      latitude,
      longitude,
      phone,
      openingHours,
      deliveryZone,
    );
    if (!await _repository.storeExists(storeId))
      throw const BranchNotFoundException();
    return _repository.createBranch(
      storeId: storeId,
      address: address.trim(),
      latitude: latitude,
      longitude: longitude,
      phone: phone.trim(),
      openingHours: openingHours.trim(),
      deliveryZone: deliveryZone.trim(),
      isVisible: isVisible,
    );
  }

  Future<StoreBranch?> updateBranch({
    required int actorAccountId,
    required int branchId,
    required String address,
    required double latitude,
    required double longitude,
    required String phone,
    required String openingHours,
    required String deliveryZone,
    required bool isVisible,
  }) async {
    await _authorize(actorAccountId, AuthorizationAction.edit);
    _validateId(branchId, 'branchId');
    _validateFields(
      address,
      latitude,
      longitude,
      phone,
      openingHours,
      deliveryZone,
    );
    return _repository.updateBranch(
      branchId: branchId,
      address: address.trim(),
      latitude: latitude,
      longitude: longitude,
      phone: phone.trim(),
      openingHours: openingHours.trim(),
      deliveryZone: deliveryZone.trim(),
      isVisible: isVisible,
    );
  }

  Future<bool> deleteBranch({
    required int actorAccountId,
    required int branchId,
  }) async {
    await _authorize(actorAccountId, AuthorizationAction.delete);
    _validateId(branchId, 'branchId');
    return _repository.deleteBranch(branchId);
  }

  Future<void> _authorize(
    int actorAccountId,
    AuthorizationAction action,
  ) async {
    if (actorAccountId <= 0 ||
        !await _authorization.allowsAction(
          accountId: actorAccountId,
          screenKey: 'admin.stores',
          action: action,
        )) {
      throw const BranchAuthorizationException();
    }
  }

  void _validateId(int id, String field) {
    if (id <= 0) throw FormatException('$field must be positive.');
  }

  void _validateFields(
    String address,
    double latitude,
    double longitude,
    String phone,
    String openingHours,
    String deliveryZone,
  ) {
    if ([
      address,
      phone,
      openingHours,
      deliveryZone,
    ].any((value) => value.trim().isEmpty)) {
      throw const FormatException(
        'address, phone, openingHours, and deliveryZone are required.',
      );
    }
    if (!latitude.isFinite || latitude < -90 || latitude > 90) {
      throw const FormatException('latitude must be between -90 and 90.');
    }
    if (!longitude.isFinite || longitude < -180 || longitude > 180) {
      throw const FormatException('longitude must be between -180 and 180.');
    }
  }
}

class BranchAuthorizationException implements Exception {
  const BranchAuthorizationException();
}

class BranchNotFoundException implements Exception {
  const BranchNotFoundException();
}
