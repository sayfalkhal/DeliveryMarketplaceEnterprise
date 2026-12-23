import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:postgres/postgres.dart';

/// Database-backed approval authorization. All permission, account status,
/// role and scope values are read from the live authorization tables. The
/// eligible status list and account resource key must come from configuration;
/// this class has no fallback status or grants.
final class DatabaseApprovalPolicy implements ApprovalPolicy {
  DatabaseApprovalPolicy({
    required Connection connection,
    required Set<String> eligibleStatusKeys,
    required String accountResourceKey,
    required String accountScreenKey,
  }) : _connection = connection,
       _eligibleStatusKeys = Set.unmodifiable(eligibleStatusKeys),
       _accountResourceKey = accountResourceKey.trim(),
       _accountScreenKey = accountScreenKey.trim() {
    if (_eligibleStatusKeys.isEmpty ||
        _eligibleStatusKeys.any((value) => value.trim().isEmpty) ||
        _accountResourceKey.isEmpty ||
        _accountScreenKey.isEmpty) {
      throw const FormatException('Approval authorization policy is invalid.');
    }
  }

  static const approvalScreenKey = 'admin.approvals';
  static const approvalActionKey = 'approve';
  static const fxActivationOperationKey = 'admin.pricing.fx.activate';
  static const fxVersionResourceKey = 'pricing.fx.version';
  static const fxScreenKey = 'admin.pricing.fx';
  static const deliveryFeeActivationOperationKey =
      'admin.pricing.fees.activate';
  static const deliveryFeeVersionResourceKey = 'pricing.delivery_fee.version';
  static const deliveryFeeScreenKey = 'admin.pricing.fees';
  static const merchantAgreementActivationOperationKey =
      'admin.pricing.merchant_agreements.activate';
  static const merchantAgreementVersionResourceKey =
      'pricing.merchant_agreement.version';
  static const merchantAgreementScreenKey = 'admin.pricing.merchant_agreements';
  static const merchantSubscriptionActivationOperationKey =
      'admin.pricing.merchant_subscriptions.activate';
  static const merchantSubscriptionVersionResourceKey =
      'pricing.merchant_subscription.version';
  static const promotionDefinitionActivationOperationKey =
      'admin.promotions.definitions.activate';
  static const promotionDefinitionVersionResourceKey =
      'promotion.definition.version';
  static const promotionDefinitionsScreenKey = 'admin.promotions.definitions';

  final Connection _connection;
  final Set<String> _eligibleStatusKeys;
  final String _accountResourceKey;
  final String _accountScreenKey;

  @override
  Future<bool> canRequest({
    required int requesterAccountId,
    required String operationKey,
    required String targetResourceKey,
    required String targetRecordKey,
    Map<String, Object?> operationParameters = const {},
    TxSession? transaction,
  }) async {
    if (operationKey == fxActivationOperationKey) {
      final versionId = _versionId(targetRecordKey);
      if (targetResourceKey != fxVersionResourceKey ||
          versionId == null ||
          !_hasValidVersionOperationParameters(
            operationParameters,
            versionId,
          )) {
        return false;
      }
      return _hasScopedAction(
        accountId: requesterAccountId,
        screenKey: fxScreenKey,
        actionKey: 'edit',
        resourceKey: fxVersionResourceKey,
        recordKey: targetRecordKey,
        transaction: transaction,
      );
    }
    if (operationKey == deliveryFeeActivationOperationKey) {
      final versionId = _versionId(targetRecordKey);
      if (targetResourceKey != deliveryFeeVersionResourceKey ||
          versionId == null ||
          !_hasValidVersionOperationParameters(
            operationParameters,
            versionId,
          )) {
        return false;
      }
      return _hasScopedAction(
        accountId: requesterAccountId,
        screenKey: deliveryFeeScreenKey,
        actionKey: 'edit',
        resourceKey: deliveryFeeVersionResourceKey,
        recordKey: targetRecordKey,
        transaction: transaction,
      );
    }
    if (operationKey == merchantAgreementActivationOperationKey) {
      final versionId = _versionId(targetRecordKey);
      if (targetResourceKey != merchantAgreementVersionResourceKey ||
          versionId == null ||
          !_hasValidVersionOperationParameters(
            operationParameters,
            versionId,
          )) {
        return false;
      }
      return _hasScopedAction(
        accountId: requesterAccountId,
        screenKey: merchantAgreementScreenKey,
        actionKey: 'edit',
        resourceKey: merchantAgreementVersionResourceKey,
        recordKey: targetRecordKey,
        transaction: transaction,
      );
    }
    if (operationKey == merchantSubscriptionActivationOperationKey) {
      final versionId = _subscriptionVersionId(targetRecordKey);
      if (targetResourceKey != merchantSubscriptionVersionResourceKey ||
          versionId == null ||
          !_hasValidSubscriptionOperationParameters(
            operationParameters,
            versionId,
          )) {
        return false;
      }
      return _hasScopedAction(
        accountId: requesterAccountId,
        screenKey: merchantAgreementScreenKey,
        actionKey: 'edit',
        resourceKey: merchantSubscriptionVersionResourceKey,
        recordKey: targetRecordKey,
        transaction: transaction,
      );
    }
    if (operationKey == promotionDefinitionActivationOperationKey) {
      final versionId = _versionId(targetRecordKey);
      if (targetResourceKey != promotionDefinitionVersionResourceKey ||
          versionId == null ||
          !_hasValidVersionOperationParameters(
            operationParameters,
            versionId,
          )) {
        return false;
      }
      return _hasScopedAction(
        accountId: requesterAccountId,
        screenKey: promotionDefinitionsScreenKey,
        actionKey: 'edit',
        resourceKey: promotionDefinitionVersionResourceKey,
        recordKey: targetRecordKey,
        transaction: transaction,
      );
    }
    if (operationKey != 'admin.account.credentials.set' ||
        targetResourceKey != _accountResourceKey ||
        int.tryParse(targetRecordKey) == null ||
        requesterAccountId == int.tryParse(targetRecordKey) ||
        !_hasValidCredentialParameters(operationParameters)) {
      return false;
    }
    final targetAccountId = int.parse(targetRecordKey);
    if (!await _eligibleStaff(requesterAccountId, transaction: transaction) ||
        !await _eligibleStaff(targetAccountId, transaction: transaction)) {
      return false;
    }
    if (!await _canManageCredentials(
      actorAccountId: requesterAccountId,
      targetAccountId: targetAccountId,
      transaction: transaction,
    )) {
      return false;
    }
    return _matchesCredentialSnapshot(
      operationParameters: operationParameters,
      targetAccountId: targetAccountId,
      transaction: transaction,
    );
  }

  @override
  Future<bool> canListPending({required int reviewerAccountId}) async =>
      await _eligibleStaff(reviewerAccountId) &&
      await _hasApprovalPermission(reviewerAccountId);

  @override
  Future<bool> canViewRequest({
    required int reviewerAccountId,
    required ApprovalRequest request,
    TxSession? transaction,
  }) async => await _reviewerCanAccessRequest(
    reviewerAccountId: reviewerAccountId,
    request: request,
    transaction: transaction,
  );

  @override
  Future<bool> canReview({
    required int reviewerAccountId,
    required ApprovalRequest request,
    required bool approve,
    TxSession? transaction,
  }) async {
    if (request.operationKey == fxActivationOperationKey) {
      return _reviewerCanAccessFxRequest(
        reviewerAccountId: reviewerAccountId,
        request: request,
        transaction: transaction,
      );
    }
    if (request.operationKey == deliveryFeeActivationOperationKey) {
      return _reviewerCanAccessDeliveryFeeRequest(
        reviewerAccountId: reviewerAccountId,
        request: request,
        transaction: transaction,
      );
    }
    if (request.operationKey == merchantAgreementActivationOperationKey) {
      return _reviewerCanAccessVersionRequest(
        reviewerAccountId: reviewerAccountId,
        request: request,
        transaction: transaction,
        operationKey: merchantAgreementActivationOperationKey,
        resourceKey: merchantAgreementVersionResourceKey,
        parameterName: 'versionId',
      );
    }
    if (request.operationKey == merchantSubscriptionActivationOperationKey) {
      return _reviewerCanAccessVersionRequest(
        reviewerAccountId: reviewerAccountId,
        request: request,
        transaction: transaction,
        operationKey: merchantSubscriptionActivationOperationKey,
        resourceKey: merchantSubscriptionVersionResourceKey,
        parameterName: 'subscriptionVersionId',
      );
    }
    if (request.operationKey == promotionDefinitionActivationOperationKey) {
      return _reviewerCanAccessVersionRequest(
        reviewerAccountId: reviewerAccountId,
        request: request,
        transaction: transaction,
        operationKey: promotionDefinitionActivationOperationKey,
        resourceKey: promotionDefinitionVersionResourceKey,
        parameterName: 'versionId',
      );
    }
    final canAccess = await _reviewerCanAccessRequest(
      reviewerAccountId: reviewerAccountId,
      request: request,
      transaction: transaction,
    );
    if (!canAccess || !approve) return canAccess;
    final targetAccountId = int.tryParse(request.targetRecordKey);
    if (targetAccountId == null ||
        !await _canManageCredentials(
          actorAccountId: request.requesterAccountId,
          targetAccountId: targetAccountId,
          transaction: transaction,
        )) {
      return false;
    }
    return _matchesCredentialSnapshot(
      operationParameters: request.operationParameters,
      targetAccountId: targetAccountId,
      transaction: transaction,
    );
  }

  Future<bool> _reviewerCanAccessRequest({
    required int reviewerAccountId,
    required ApprovalRequest request,
    required TxSession? transaction,
  }) async {
    if (request.operationKey == fxActivationOperationKey) {
      return _reviewerCanAccessFxRequest(
        reviewerAccountId: reviewerAccountId,
        request: request,
        transaction: transaction,
      );
    }
    if (request.operationKey == deliveryFeeActivationOperationKey) {
      return _reviewerCanAccessDeliveryFeeRequest(
        reviewerAccountId: reviewerAccountId,
        request: request,
        transaction: transaction,
      );
    }
    if (request.operationKey == merchantAgreementActivationOperationKey) {
      return _reviewerCanAccessVersionRequest(
        reviewerAccountId: reviewerAccountId,
        request: request,
        transaction: transaction,
        operationKey: merchantAgreementActivationOperationKey,
        resourceKey: merchantAgreementVersionResourceKey,
        parameterName: 'versionId',
      );
    }
    if (request.operationKey == merchantSubscriptionActivationOperationKey) {
      return _reviewerCanAccessVersionRequest(
        reviewerAccountId: reviewerAccountId,
        request: request,
        transaction: transaction,
        operationKey: merchantSubscriptionActivationOperationKey,
        resourceKey: merchantSubscriptionVersionResourceKey,
        parameterName: 'subscriptionVersionId',
      );
    }
    if (request.operationKey == promotionDefinitionActivationOperationKey) {
      return _reviewerCanAccessVersionRequest(
        reviewerAccountId: reviewerAccountId,
        request: request,
        transaction: transaction,
        operationKey: promotionDefinitionActivationOperationKey,
        resourceKey: promotionDefinitionVersionResourceKey,
        parameterName: 'versionId',
      );
    }
    final targetAccountId = int.tryParse(request.targetRecordKey);
    if (targetAccountId == null ||
        request.operationKey != 'admin.account.credentials.set' ||
        request.targetResourceKey != _accountResourceKey ||
        reviewerAccountId == request.requesterAccountId ||
        reviewerAccountId == targetAccountId) {
      return false;
    }

    if (transaction != null) {
      await _lockAuthorizationTables(transaction);
      final accountIds = [
        reviewerAccountId,
        request.requesterAccountId,
        targetAccountId,
      ].toSet().toList()..sort();
      // Read the role mapping first, then lock role rows before account rows.
      // This matches the credential mutation's roles -> accounts lock order.
      final initialAccounts = await transaction.execute(
        Sql.named('''
          SELECT account_id, role_id
          FROM accounts
          WHERE account_id = ANY(@accountIds)
          ORDER BY account_id
        '''),
        parameters: {'accountIds': accountIds},
      );
      if (initialAccounts.length != 3) return false;
      final roleIds =
          initialAccounts.map((row) => row[1] as int).toSet().toList()..sort();
      final lockedRoles = await transaction.execute(
        Sql.named('''
          SELECT role_id
          FROM roles
          WHERE role_id = ANY(@roleIds)
          ORDER BY role_id
          FOR SHARE
        '''),
        parameters: {'roleIds': roleIds},
      );
      if (lockedRoles.length != roleIds.length) return false;
      final lockedAccounts = await transaction.execute(
        Sql.named('''
          SELECT account_id, role_id
          FROM accounts
          WHERE account_id = ANY(@accountIds)
          ORDER BY account_id
          FOR SHARE
        '''),
        parameters: {'accountIds': accountIds},
      );
      if (lockedAccounts.length != 3) return false;
      final initialRoleByAccount = {
        for (final row in initialAccounts) row[0] as int: row[1] as int,
      };
      if (lockedAccounts.any(
        (row) => initialRoleByAccount[row[0] as int] != row[1],
      )) {
        return false;
      }
    }

    final session = transaction ?? _connection;
    // Lock all participating account and role rows until review/execution ends.
    final accountRows = await session.execute(
      Sql.named('''
        SELECT a.account_id
        FROM accounts AS a
        INNER JOIN roles AS r ON r.role_id = a.role_id
        WHERE a.account_id = @reviewerAccountId
          AND a.status = ANY(@eligibleStatusKeys)
          AND r.is_staff_role = TRUE
        ORDER BY a.account_id
        FOR SHARE OF a, r
      '''),
      parameters: {
        'reviewerAccountId': reviewerAccountId,
        'eligibleStatusKeys': _eligibleStatusKeys.toList(),
      },
    );
    if (accountRows.length != 1) return false;

    final permissionRows = await session.execute(
      Sql.named('''
        SELECT p.permission_id
        FROM accounts AS a
        INNER JOIN roles AS r ON r.role_id = a.role_id
        INNER JOIN role_permission_grants AS g ON g.role_id = r.role_id
        INNER JOIN permissions AS p ON p.permission_id = g.permission_id
        WHERE a.account_id = @reviewerAccountId
          AND a.status = ANY(@eligibleStatusKeys)
          AND r.is_staff_role = TRUE
          AND p.screen_key = @screenKey
          AND p.action_key = @actionKey
        FOR SHARE OF a, r, g, p
      '''),
      parameters: {
        'reviewerAccountId': reviewerAccountId,
        'eligibleStatusKeys': _eligibleStatusKeys.toList(),
        'screenKey': approvalScreenKey,
        'actionKey': approvalActionKey,
      },
    );
    if (permissionRows.isEmpty) return false;

    final scopeRows = await session.execute(
      Sql.named('''
        SELECT account_id
        FROM account_resource_scopes
        WHERE account_id = @reviewerAccountId
          AND resource_key = @resourceKey
          AND record_key = @targetRecordKey
        FOR SHARE
      '''),
      parameters: {
        'reviewerAccountId': reviewerAccountId,
        'resourceKey': _accountResourceKey,
        'targetRecordKey': request.targetRecordKey,
      },
    );
    if (scopeRows.isEmpty) return false;

    return true;
  }

  Future<bool> _reviewerCanAccessFxRequest({
    required int reviewerAccountId,
    required ApprovalRequest request,
    required TxSession? transaction,
  }) async {
    final versionId = _versionId(request.targetRecordKey);
    if (versionId == null ||
        request.targetResourceKey != fxVersionResourceKey ||
        !_hasValidVersionOperationParameters(
          request.operationParameters,
          versionId,
        ) ||
        reviewerAccountId == request.requesterAccountId) {
      return false;
    }
    return _hasScopedAction(
      accountId: reviewerAccountId,
      screenKey: approvalScreenKey,
      actionKey: approvalActionKey,
      resourceKey: fxVersionResourceKey,
      recordKey: versionId.toString(),
      transaction: transaction,
    );
  }

  Future<bool> _reviewerCanAccessDeliveryFeeRequest({
    required int reviewerAccountId,
    required ApprovalRequest request,
    required TxSession? transaction,
  }) async {
    final versionId = _versionId(request.targetRecordKey);
    if (versionId == null ||
        request.targetResourceKey != deliveryFeeVersionResourceKey ||
        !_hasValidVersionOperationParameters(
          request.operationParameters,
          versionId,
        ) ||
        reviewerAccountId == request.requesterAccountId) {
      return false;
    }
    return _hasScopedAction(
      accountId: reviewerAccountId,
      screenKey: approvalScreenKey,
      actionKey: approvalActionKey,
      resourceKey: deliveryFeeVersionResourceKey,
      recordKey: versionId.toString(),
      transaction: transaction,
    );
  }

  Future<bool> _reviewerCanAccessVersionRequest({
    required int reviewerAccountId,
    required ApprovalRequest request,
    required TxSession? transaction,
    required String operationKey,
    required String resourceKey,
    required String parameterName,
  }) async {
    final versionId = _versionId(request.targetRecordKey);
    if (request.operationKey != operationKey ||
        versionId == null ||
        request.targetResourceKey != resourceKey ||
        !_hasValidNamedVersionOperationParameters(
          request.operationParameters,
          parameterName,
          versionId,
        ) ||
        reviewerAccountId == request.requesterAccountId) {
      return false;
    }
    return _hasScopedAction(
      accountId: reviewerAccountId,
      screenKey: approvalScreenKey,
      actionKey: approvalActionKey,
      resourceKey: resourceKey,
      recordKey: versionId.toString(),
      transaction: transaction,
    );
  }

  Future<bool> _hasScopedAction({
    required int accountId,
    required String screenKey,
    required String actionKey,
    required String resourceKey,
    required String recordKey,
    required TxSession? transaction,
  }) async {
    if (accountId <= 0 ||
        screenKey.trim().isEmpty ||
        actionKey.trim().isEmpty ||
        resourceKey.trim().isEmpty ||
        recordKey.trim().isEmpty) {
      return false;
    }
    if (transaction != null) await _lockAuthorizationTables(transaction);
    final session = transaction ?? _connection;
    final permissionRows = await session.execute(
      Sql.named('''
        SELECT p.permission_id
        FROM accounts AS a
        INNER JOIN roles AS r ON r.role_id = a.role_id
        INNER JOIN role_permission_grants AS g ON g.role_id = r.role_id
        INNER JOIN permissions AS p ON p.permission_id = g.permission_id
        WHERE a.account_id = @accountId
          AND a.status = ANY(@eligibleStatusKeys)
          AND r.is_staff_role = TRUE
          AND p.screen_key = @screenKey
          AND p.action_key = @actionKey
        FOR SHARE OF a, r, g, p
      '''),
      parameters: {
        'accountId': accountId,
        'eligibleStatusKeys': _eligibleStatusKeys.toList(),
        'screenKey': screenKey,
        'actionKey': actionKey,
      },
    );
    if (permissionRows.isEmpty) return false;
    final scopeRows = await session.execute(
      Sql.named('''
        SELECT account_id
        FROM account_resource_scopes
        WHERE account_id = @accountId
          AND resource_key = @resourceKey
          AND record_key = @recordKey
        FOR SHARE
      '''),
      parameters: {
        'accountId': accountId,
        'resourceKey': resourceKey,
        'recordKey': recordKey,
      },
    );
    return scopeRows.isNotEmpty;
  }

  static int? _versionId(String recordKey) {
    final versionId = int.tryParse(recordKey);
    return versionId != null &&
            versionId > 0 &&
            versionId.toString() == recordKey
        ? versionId
        : null;
  }

  static bool _hasValidVersionOperationParameters(
    Map<String, Object?> parameters,
    int versionId,
  ) =>
      parameters.length == 1 &&
      parameters.keys.single == 'versionId' &&
      parameters['versionId'] == versionId;

  static int? _subscriptionVersionId(String recordKey) => _versionId(recordKey);

  static bool _hasValidSubscriptionOperationParameters(
    Map<String, Object?> parameters,
    int versionId,
  ) => _hasValidNamedVersionOperationParameters(
    parameters,
    'subscriptionVersionId',
    versionId,
  );

  static bool _hasValidNamedVersionOperationParameters(
    Map<String, Object?> parameters,
    String parameterName,
    int versionId,
  ) =>
      parameters.length == 1 &&
      parameters.keys.single == parameterName &&
      parameters[parameterName] == versionId;

  Future<bool> _canManageCredentials({
    required int actorAccountId,
    required int targetAccountId,
    required TxSession? transaction,
  }) async {
    if (actorAccountId == targetAccountId) return false;
    final session = transaction ?? _connection;
    if (transaction != null) {
      // Keep the same lock order as the credential repository so grants and
      // scopes cannot change between this decision and the protected write.
      await _lockAuthorizationTables(transaction);
    }

    final accountRows = await session.execute(
      Sql.named('''
        SELECT a.account_id, a.status, a.role_id, r.is_staff_role
        FROM accounts AS a
        INNER JOIN roles AS r ON r.role_id = a.role_id
        WHERE a.account_id = ANY(@accountIds)
        ORDER BY a.account_id
        FOR SHARE OF a, r
      '''),
      parameters: {
        'accountIds': [actorAccountId, targetAccountId]..sort(),
      },
    );
    if (accountRows.length != 2) return false;
    final accounts = {for (final row in accountRows) row[0] as int: row};
    final actor = accounts[actorAccountId]!;
    final target = accounts[targetAccountId]!;
    if (actor[3] != true ||
        target[3] != true ||
        !_eligibleStatusKeys.contains(actor[1] as String) ||
        !_eligibleStatusKeys.contains(target[1] as String)) {
      return false;
    }

    final permissionRows = await session.execute(
      Sql.named('''
        SELECT g.role_id, p.permission_id, p.screen_key, p.action_key
        FROM role_permission_grants AS g
        INNER JOIN permissions AS p ON p.permission_id = g.permission_id
        WHERE g.role_id = ANY(@roleIds)
      '''),
      parameters: {
        'roleIds': <int>{actor[2] as int, target[2] as int}.toList(),
      },
    );
    final actorPermissionIds = <int>{};
    final targetPermissionIds = <int>{};
    var actorCanEditAccounts = false;
    for (final row in permissionRows) {
      final roleId = row[0] as int;
      final permissionId = row[1] as int;
      if (roleId == actor[2]) {
        actorPermissionIds.add(permissionId);
        if (row[2] == _accountScreenKey && row[3] == 'edit') {
          actorCanEditAccounts = true;
        }
      }
      if (roleId == target[2]) targetPermissionIds.add(permissionId);
    }
    if (!actorCanEditAccounts ||
        !actorPermissionIds.containsAll(targetPermissionIds)) {
      return false;
    }

    final scopeRows = await session.execute(
      Sql.named('''
        SELECT account_id, resource_key, record_key
        FROM account_resource_scopes
        WHERE account_id = ANY(@accountIds)
      '''),
      parameters: {
        'accountIds': [actorAccountId, targetAccountId],
      },
    );
    final actorScopes = <String>{};
    final targetScopes = <String>{};
    var actorScopesTarget = false;
    for (final row in scopeRows) {
      final key = '${row[1]}\u001f${row[2]}';
      if (row[0] == actorAccountId) actorScopes.add(key);
      if (row[0] == targetAccountId) targetScopes.add(key);
      if (row[0] == actorAccountId &&
          row[1] == _accountResourceKey &&
          row[2] == targetAccountId.toString()) {
        actorScopesTarget = true;
      }
    }
    return actorScopesTarget && actorScopes.containsAll(targetScopes);
  }

  Future<void> _lockAuthorizationTables(TxSession transaction) async {
    await transaction.execute(
      'LOCK TABLE account_resource_scopes IN SHARE MODE',
    );
    await transaction.execute(
      'LOCK TABLE role_permission_grants IN SHARE MODE',
    );
    await transaction.execute('LOCK TABLE permissions IN SHARE MODE');
    await transaction.execute('LOCK TABLE roles IN SHARE MODE');
  }

  Future<bool> _matchesCredentialSnapshot({
    required Map<String, Object?> operationParameters,
    required int targetAccountId,
    required TxSession? transaction,
  }) async {
    if (!_hasValidCredentialParameters(operationParameters)) return false;
    final expectedVersion = operationParameters['expectedCredentialVersion'];
    final expectedRoleId = operationParameters['expectedRoleId'];
    final expectedStatus = operationParameters['expectedAccountStatus'];
    if (expectedVersion is! int ||
        expectedRoleId is! int ||
        expectedStatus is! String) {
      return false;
    }
    final session = transaction ?? _connection;
    final rows = await session.execute(
      Sql.named('''
        SELECT a.status, a.role_id, r.is_staff_role,
               COALESCE(c.credential_version, 0)
        FROM accounts AS a
        INNER JOIN roles AS r ON r.role_id = a.role_id
        LEFT JOIN account_credentials AS c ON c.account_id = a.account_id
        WHERE a.account_id = @targetAccountId
        FOR SHARE OF a, r
      '''),
      parameters: {'targetAccountId': targetAccountId},
    );
    if (rows.isEmpty) return false;
    final row = rows.single;
    return row[2] == true &&
        row[0] == expectedStatus &&
        row[1] == expectedRoleId &&
        row[3] == expectedVersion &&
        _eligibleStatusKeys.contains(row[0] as String);
  }

  bool _hasValidCredentialParameters(Map<String, Object?> parameters) =>
      parameters.length == 4 &&
      parameters.keys.toSet().containsAll({
        'username',
        'expectedRoleId',
        'expectedAccountStatus',
        'expectedCredentialVersion',
      }) &&
      parameters['username'] is String &&
      (parameters['username'] as String).trim().isNotEmpty &&
      parameters['expectedRoleId'] is int &&
      (parameters['expectedRoleId'] as int) > 0 &&
      parameters['expectedAccountStatus'] is String &&
      _eligibleStatusKeys.contains(parameters['expectedAccountStatus']) &&
      parameters['expectedCredentialVersion'] is int &&
      (parameters['expectedCredentialVersion'] as int) >= 0;

  Future<bool> _eligibleStaff(int accountId, {TxSession? transaction}) async {
    final session = transaction ?? _connection;
    final rows = await session.execute(
      Sql.named('''
        SELECT a.account_id
        FROM accounts AS a
        INNER JOIN roles AS r ON r.role_id = a.role_id
        WHERE a.account_id = @accountId
          AND a.status = ANY(@eligibleStatusKeys)
          AND r.is_staff_role = TRUE
        FOR SHARE OF a, r
      '''),
      parameters: {
        'accountId': accountId,
        'eligibleStatusKeys': _eligibleStatusKeys.toList(),
      },
    );
    return rows.isNotEmpty;
  }

  Future<bool> _hasApprovalPermission(int accountId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT p.permission_id
        FROM accounts AS a
        INNER JOIN roles AS r ON r.role_id = a.role_id
        INNER JOIN role_permission_grants AS g ON g.role_id = r.role_id
        INNER JOIN permissions AS p ON p.permission_id = g.permission_id
        WHERE a.account_id = @accountId
          AND a.status = ANY(@eligibleStatusKeys)
          AND r.is_staff_role = TRUE
          AND p.screen_key = @screenKey
          AND p.action_key = @actionKey
        LIMIT 1
      '''),
      parameters: {
        'accountId': accountId,
        'eligibleStatusKeys': _eligibleStatusKeys.toList(),
        'screenKey': approvalScreenKey,
        'actionKey': approvalActionKey,
      },
    );
    return rows.isNotEmpty;
  }
}
