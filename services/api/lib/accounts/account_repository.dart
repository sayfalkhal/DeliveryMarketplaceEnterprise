import 'package:delivery_marketplace_api/accounts/account.dart';
import 'package:postgres/postgres.dart';

class AccountRepository {
  AccountRepository(this._connection);

  final Connection _connection;

  Future<Account> createAccount({
    required String roleKey,
    required String status,
  }) async {
    if (status.trim().isEmpty) {
      throw ArgumentError('status must not be blank.');
    }

    final role = await findRoleByKey(roleKey);
    if (role == null) {
      throw StateError('The requested account role is not available.');
    }

    final rows = await _connection.execute(
      Sql.named('''
        INSERT INTO accounts (role_id, status)
        VALUES (@roleId, @status)
        RETURNING account_id
      '''),
      parameters: {
        'roleId': role.roleId,
        'status': status,
      },
    );

    return Account(
      accountId: rows.first[0] as int,
      roleKey: role.roleKey,
      status: status,
      role: role,
    );
  }

  Future<Account?> findById(int accountId) async {
    final rows = await _connection.execute(
      Sql.named('''
        SELECT a.account_id, a.status,
               r.role_id, r.role_key, r.display_name, r.is_system_role
        FROM accounts AS a
        INNER JOIN roles AS r ON r.role_id = a.role_id
        WHERE a.account_id = @accountId
      '''),
      parameters: {'accountId': accountId},
    );
    if (rows.isEmpty) return null;

    final row = rows.first;
    final role = AccountRole(
      roleId: row[2] as int,
      roleKey: row[3] as String,
      displayName: row[4] as String,
      isSystemRole: row[5] as bool,
    );
    return Account(
      accountId: row[0] as int,
      roleKey: role.roleKey,
      status: row[1] as String,
      role: role,
    );
  }

  Future<AccountRole?> findRoleByKey(String roleKey) async {
    if (roleKey.trim().isEmpty) {
      throw ArgumentError('roleKey must not be blank.');
    }

    final rows = await _connection.execute(
      Sql.named('''
        SELECT role_id, role_key, display_name, is_system_role
        FROM roles
        WHERE role_key = @roleKey
      '''),
      parameters: {'roleKey': roleKey},
    );
    if (rows.isEmpty) return null;

    final row = rows.first;
    return AccountRole(
      roleId: row[0] as int,
      roleKey: row[1] as String,
      displayName: row[2] as String,
      isSystemRole: row[3] as bool,
    );
  }
}
