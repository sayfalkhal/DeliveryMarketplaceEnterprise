import 'authorization_policy.dart';
import 'authorization_repository.dart';

class AuthorizationService {
  AuthorizationService(this._repository);

  final AuthorizationRepository _repository;

  Future<bool> allowsAction({
    required int accountId,
    required String screenKey,
    required AuthorizationAction action,
  }) {
    return _repository.hasActionPermission(
      accountId: accountId,
      screenKey: screenKey,
      action: action,
    );
  }

  Future<bool> allowsRecordAction({
    required int accountId,
    required String screenKey,
    required AuthorizationAction action,
    required String resourceKey,
    required String recordKey,
  }) async {
    final hasPermission = await _repository.hasActionPermission(
      accountId: accountId,
      screenKey: screenKey,
      action: action,
    );
    if (!hasPermission) return false;

    return _repository.hasRecordScope(
      accountId: accountId,
      resourceKey: resourceKey,
      recordKey: recordKey,
    );
  }
}
