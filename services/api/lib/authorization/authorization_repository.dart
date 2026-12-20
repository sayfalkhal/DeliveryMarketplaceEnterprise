import 'package:postgres/postgres.dart';

import 'authorization_policy.dart';

class AuthorizationRepository {
  AuthorizationRepository(this._connection);

  final Connection _connection;

  Future<bool> hasActionPermission({
    required int accountId,
    required String screenKey,
    required AuthorizationAction action,
  }) async {
    if (screenKey.trim().isEmpty) return false;

    final rows = await _connection.execute(
      Sql.named('''
        SELECT EXISTS (
          SELECT 1
          FROM accounts AS a
          INNER JOIN roles AS r ON r.role_id = a.role_id
          INNER JOIN role_permission_grants AS g ON g.role_id = r.role_id
          INNER JOIN permissions AS p ON p.permission_id = g.permission_id
          WHERE a.account_id = @accountId
            AND p.screen_key = @screenKey
            AND p.action_key = @actionKey
        )
      '''),
      parameters: {
        'accountId': accountId,
        'screenKey': screenKey,
        'actionKey': action.name,
      },
    );

    return rows.isNotEmpty && rows.first[0] == true;
  }

  Future<bool> hasRecordScope({
    required int accountId,
    required String resourceKey,
    required String recordKey,
  }) async {
    if (resourceKey.trim().isEmpty || recordKey.trim().isEmpty) return false;

    final rows = await _connection.execute(
      Sql.named('''
        SELECT EXISTS (
          SELECT 1
          FROM account_resource_scopes
          WHERE account_id = @accountId
            AND resource_key = @resourceKey
            AND record_key = @recordKey
        )
      '''),
      parameters: {
        'accountId': accountId,
        'resourceKey': resourceKey,
        'recordKey': recordKey,
      },
    );

    return rows.isNotEmpty && rows.first[0] == true;
  }
}
