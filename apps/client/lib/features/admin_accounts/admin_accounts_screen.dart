import 'package:delivery_marketplace_client/features/admin_accounts/admin_accounts_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Server-scoped account list and dynamic-role assignment interface.
final class AdminAccountsScreen extends StatefulWidget {
  const AdminAccountsScreen({
    super.key,
    required this.service,
    required this.canAssignRoles,
    this.canCreateAccounts = false,
    this.canRequestCredentialApproval = false,
    this.canViewRoles = false,
  });

  final AdminAccountsService service;
  final bool canAssignRoles;
  final bool canCreateAccounts;
  final bool canRequestCredentialApproval;
  final bool canViewRoles;

  @override
  State<AdminAccountsScreen> createState() => _AdminAccountsScreenState();
}

final class _AdminAccountsScreenState extends State<AdminAccountsScreen> {
  static const _pageSize = 10;
  final _searchController = TextEditingController();
  List<AdminAccountSummary> _accounts = const [];
  List<AdminRoleSummary> _roles = const [];
  List<AdminRoleSummary> _creationRoles = const [];
  final Map<int, int?> _selectedRoleIds = {};
  final Map<int, TextEditingController> _credentialUsernameControllers = {};
  final Map<int, int> _approvalReferences = {};
  final _createAccountRoleController = ValueNotifier<int?>(null);
  List<String> _creationStatuses = const [];
  String? _selectedAccountStatus;
  final Map<int, Future<List<AdminPermissionSummary>>> _permissionRequests = {};
  bool _loading = true;
  final Set<int> _assigningAccountIds = {};
  String? _loadError;
  String? _assignmentError;
  String? _statusMessage;
  int? _createdAccountId;
  bool _creatingAccount = false;
  final Set<int> _requestingCredentialApproval = {};
  String _sortBy = 'accountId';
  bool _sortAscending = true;
  int _pageIndex = 0;

  @override
  void dispose() {
    _searchController.dispose();
    _createAccountRoleController.dispose();
    for (final controller in _credentialUsernameControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.adminAccountsTitle)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(
                      key: Key('admin-accounts-loading'),
                    ),
                  )
                : _loadError != null
                ? _LoadFailure(
                    message: l10n.adminAccountsLoadFailed,
                    retryLabel: l10n.adminRetry,
                    onRetry: _load,
                  )
                : _accounts.isEmpty
                ? _emptyAccountsState(l10n)
                : _accountContent(l10n),
          ),
        ),
      ),
    );
  }

  Widget _emptyAccountsState(AppLocalizations l10n) {
    final message = Text(
      l10n.adminAccountsEmpty,
      key: const Key('admin-accounts-empty'),
      textAlign: TextAlign.center,
    );
    if (!widget.canCreateAccounts || !widget.canViewRoles) {
      return Center(child: message);
    }
    return ListView(
      key: const Key('admin-empty-account-create-list'),
      padding: const EdgeInsets.all(16),
      children: [
        _createAccountCard(l10n),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: message,
        ),
      ],
    );
  }

  Widget _accountContent(AppLocalizations l10n) {
    final query = _searchController.text.trim().toLowerCase();
    final filtered = _accounts.where((account) {
      if (query.isEmpty) return true;
      return account.accountId.toString().contains(query) ||
          account.status.toLowerCase().contains(query) ||
          account.roleName.toLowerCase().contains(query) ||
          account.roleKey.toLowerCase().contains(query);
    }).toList();
    filtered.sort((a, b) {
      final comparison = switch (_sortBy) {
        'status' => a.status.toLowerCase().compareTo(b.status.toLowerCase()),
        'role' => a.roleName.toLowerCase().compareTo(b.roleName.toLowerCase()),
        _ => a.accountId.compareTo(b.accountId),
      };
      return _sortAscending ? comparison : -comparison;
    });
    final pageCount = (filtered.length / _pageSize)
        .ceil()
        .clamp(1, 999999)
        .toInt();
    final pageIndex = _pageIndex >= pageCount ? pageCount - 1 : _pageIndex;
    final start = pageIndex * _pageSize;
    final visible = filtered.skip(start).take(_pageSize).toList();

    return ListView(
      key: const Key('admin-accounts-list'),
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.canCreateAccounts && widget.canViewRoles)
          _createAccountCard(l10n),
        TextField(
          key: const Key('admin-account-search'),
          controller: _searchController,
          decoration: InputDecoration(
            labelText: l10n.adminAccountSearch,
            prefixIcon: const Icon(Icons.search),
          ),
          onChanged: (_) => setState(() => _pageIndex = 0),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Text(l10n.adminAccountSortBy),
            const SizedBox(width: 12),
            DropdownButton<String>(
              key: const Key('admin-account-sort'),
              value: _sortBy,
              items: [
                DropdownMenuItem(
                  value: 'accountId',
                  child: Text(l10n.adminAccountSortId),
                ),
                DropdownMenuItem(
                  value: 'status',
                  child: Text(l10n.adminAccountSortStatus),
                ),
                DropdownMenuItem(
                  value: 'role',
                  child: Text(l10n.adminAccountSortRole),
                ),
              ],
              onChanged: (value) => setState(() {
                _sortBy = value ?? 'accountId';
                _pageIndex = 0;
              }),
            ),
            IconButton(
              key: const Key('admin-account-sort-direction'),
              tooltip: _sortAscending
                  ? l10n.adminAccountSortAscending
                  : l10n.adminAccountSortDescending,
              onPressed: () => setState(() => _sortAscending = !_sortAscending),
              icon: Icon(
                _sortAscending ? Icons.arrow_upward : Icons.arrow_downward,
              ),
            ),
          ],
        ),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              l10n.adminAccountsEmpty,
              key: const Key('admin-accounts-filter-empty'),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) => constraints.maxWidth >= 760
                ? _desktopAccountsTable(visible, l10n)
                : Column(
                    key: const Key('admin-accounts-cards'),
                    children: [
                      for (final account in visible)
                        _accountCard(account, l10n),
                    ],
                  ),
          ),
        if (filtered.isNotEmpty)
          Row(
            key: const Key('admin-account-pagination'),
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                key: const Key('admin-account-previous-page'),
                tooltip: l10n.adminAccountPreviousPage,
                onPressed: pageIndex == 0
                    ? null
                    : () => setState(() => _pageIndex--),
                icon: const Icon(Icons.chevron_left),
              ),
              Text(
                l10n.adminAccountPage('${pageIndex + 1}', '$pageCount'),
                key: const Key('admin-account-page-indicator'),
              ),
              IconButton(
                key: const Key('admin-account-next-page'),
                tooltip: l10n.adminAccountNextPage,
                onPressed: pageIndex + 1 >= pageCount
                    ? null
                    : () => setState(() => _pageIndex++),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        if (widget.canAssignRoles && _roles.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                l10n.adminNoDynamicRoles,
                key: const Key('admin-no-dynamic-roles'),
              ),
            ),
          ),
        for (final role in _roles) _rolePermissions(role, l10n),
        if (_assignmentError != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              switch (_assignmentError) {
                'account' => l10n.adminAccountCreateFailed,
                'credential' => l10n.adminCredentialRequestFailed,
                _ => l10n.adminAssignmentFailed,
              },
              key: const Key('admin-assignment-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (_statusMessage != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _createdAccountId == null
                  ? _statusMessage!
                  : l10n.adminAccountCreatedReference(
                      _createdAccountId.toString(),
                    ),
              key: const Key('admin-assignment-status'),
            ),
          ),
      ],
    );
  }

  Widget _desktopAccountsTable(
    List<AdminAccountSummary> accounts,
    AppLocalizations l10n,
  ) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: DataTable(
      key: const Key('admin-accounts-table'),
      dataRowMinHeight: widget.canRequestCredentialApproval ? 184 : 48,
      dataRowMaxHeight: widget.canRequestCredentialApproval ? 220 : 56,
      columns: [
        DataColumn(label: Text(l10n.adminAccountId)),
        DataColumn(label: Text(l10n.adminAccountStatus)),
        DataColumn(label: Text(l10n.adminAccountRole)),
        if (widget.canAssignRoles)
          DataColumn(label: Text(l10n.adminRolePicker)),
        if (widget.canRequestCredentialApproval)
          DataColumn(label: Text(l10n.adminRequestCredentialApproval)),
      ],
      rows: [
        for (final account in accounts)
          DataRow(
            key: ValueKey<int>(account.accountId),
            cells: [
              DataCell(Text('${account.accountId}')),
              DataCell(Text(account.status)),
              DataCell(Text(account.roleName)),
              if (widget.canAssignRoles)
                DataCell(_roleAssignmentControl(account, l10n)),
              if (widget.canRequestCredentialApproval)
                DataCell(_credentialApprovalControl(account, l10n)),
            ],
          ),
      ],
    ),
  );

  Widget _accountCard(AdminAccountSummary account, AppLocalizations l10n) {
    return Card(
      key: Key('admin-account-${account.accountId}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${l10n.adminAccountId}: ${account.accountId}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text('${l10n.adminAccountStatus}: ${account.status}'),
            Text('${l10n.adminAccountRole}: ${account.roleName}'),
            if (widget.canAssignRoles && _roles.isNotEmpty) ...[
              const SizedBox(height: 14),
              _roleAssignmentControl(account, l10n),
            ],
            if (widget.canRequestCredentialApproval) ...[
              _credentialApprovalControl(account, l10n),
            ],
          ],
        ),
      ),
    );
  }

  Widget _credentialApprovalControl(
    AdminAccountSummary account,
    AppLocalizations l10n,
  ) => SizedBox(
    width: 240,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: Key('admin-credential-username-${account.accountId}'),
          controller: _credentialUsernameControllers.putIfAbsent(
            account.accountId,
            TextEditingController.new,
          ),
          decoration: InputDecoration(labelText: l10n.adminCredentialUsername),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: Key('admin-request-credential-approval-${account.accountId}'),
          onPressed: _requestingCredentialApproval.contains(account.accountId)
              ? null
              : () => _requestCredentialApproval(account.accountId),
          child: Text(l10n.adminRequestCredentialApproval),
        ),
        if (_approvalReferences.containsKey(account.accountId))
          Text(
            '${l10n.adminApprovalReference}: ${_approvalReferences[account.accountId]}',
          ),
      ],
    ),
  );

  Widget _createAccountCard(AppLocalizations l10n) => Card(
    key: const Key('admin-create-account-card'),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.adminCreateStaffAccount,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            key: const Key('admin-create-account-role'),
            initialValue:
                _creationRoles
                    .where((role) => role.isStaffRole && !role.isSystemRole)
                    .any(
                      (role) =>
                          role.roleId == _createAccountRoleController.value,
                    )
                ? _createAccountRoleController.value
                : null,
            decoration: InputDecoration(labelText: l10n.adminRolePicker),
            items: [
              for (final role in _creationRoles)
                DropdownMenuItem(
                  value: role.roleId,
                  child: Text(role.displayName),
                ),
            ],
            onChanged: _creatingAccount
                ? null
                : (roleId) => setState(
                    () => _createAccountRoleController.value = roleId,
                  ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: const Key('admin-create-account-status'),
            initialValue: _creationStatuses.contains(_selectedAccountStatus)
                ? _selectedAccountStatus
                : null,
            decoration: InputDecoration(labelText: l10n.adminAccountStatus),
            items: [
              for (final status in _creationStatuses)
                DropdownMenuItem(value: status, child: Text(status)),
            ],
            onChanged: _creatingAccount
                ? null
                : (status) => setState(() => _selectedAccountStatus = status),
          ),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('admin-create-account'),
            onPressed:
                _creatingAccount ||
                    _createAccountRoleController.value == null ||
                    _selectedAccountStatus == null
                ? null
                : _createStaffAccount,
            child: Text(l10n.adminCreateAccount),
          ),
        ],
      ),
    ),
  );

  Future<void> _createStaffAccount() async {
    final roleId = _createAccountRoleController.value;
    final status = _selectedAccountStatus;
    if (roleId == null || status == null) return;
    setState(() {
      _creatingAccount = true;
      _assignmentError = null;
      _statusMessage = null;
      _createdAccountId = null;
    });
    try {
      final created = await widget.service.createStaffAccount(
        roleId: roleId,
        status: status,
      );
      await _load();
      if (mounted)
        setState(() {
          _creatingAccount = false;
          _createdAccountId = created.accountId;
          _statusMessage = AppLocalizations.of(context)!.adminAccountCreated;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _creatingAccount = false;
          _assignmentError = 'account';
        });
    }
  }

  Future<void> _requestCredentialApproval(int accountId) async {
    final username =
        _credentialUsernameControllers[accountId]?.text.trim() ?? '';
    if (username.isEmpty) return;
    setState(() {
      _requestingCredentialApproval.add(accountId);
      _assignmentError = null;
    });
    try {
      final approvalId = await widget.service.requestCredentialApproval(
        targetAccountId: accountId,
        username: username,
      );
      if (mounted)
        setState(() {
          _approvalReferences[accountId] = approvalId;
          _requestingCredentialApproval.remove(accountId);
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _requestingCredentialApproval.remove(accountId);
          _assignmentError = 'credential';
        });
    }
  }

  Widget _roleAssignmentControl(
    AdminAccountSummary account,
    AppLocalizations l10n,
  ) {
    final selectedRoleId = _selectedRoleIds.containsKey(account.accountId)
        ? _selectedRoleIds[account.accountId]
        : _roles.any((role) => role.roleId == account.roleId)
        ? account.roleId
        : null;
    final isAssigning = _assigningAccountIds.contains(account.accountId);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: DropdownButtonFormField<int>(
            key: Key('admin-role-picker-${account.accountId}'),
            initialValue: selectedRoleId,
            isExpanded: true,
            decoration: InputDecoration(labelText: l10n.adminRolePicker),
            items: [
              for (final role in _roles)
                DropdownMenuItem(
                  value: role.roleId,
                  child: Text(role.displayName),
                ),
            ],
            onChanged: isAssigning
                ? null
                : (roleId) {
                    setState(() {
                      _selectedRoleIds[account.accountId] = roleId;
                      _assignmentError = null;
                      _statusMessage = null;
                    });
                  },
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          key: Key('admin-assign-role-${account.accountId}'),
          onPressed:
              isAssigning ||
                  selectedRoleId == null ||
                  selectedRoleId == account.roleId
              ? null
              : () => _assignRole(account.accountId, selectedRoleId),
          child: isAssigning
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.adminAssignRole),
        ),
      ],
    );
  }

  Widget _rolePermissions(AdminRoleSummary role, AppLocalizations l10n) =>
      ExpansionTile(
        key: Key('admin-role-permissions-${role.roleId}'),
        title: Text('${l10n.adminRolePermissions}: ${role.displayName}'),
        onExpansionChanged: (expanded) {
          if (expanded && !_permissionRequests.containsKey(role.roleId)) {
            setState(() {
              _permissionRequests[role.roleId] = widget.service.rolePermissions(
                role.roleId,
              );
            });
          }
        },
        children: [
          if (_permissionRequests[role.roleId] == null)
            const SizedBox.shrink()
          else
            FutureBuilder<List<AdminPermissionSummary>>(
              future: _permissionRequests[role.roleId],
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(),
                  );
                }
                if (snapshot.hasError) {
                  return Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(l10n.adminPermissionsUnavailable),
                  );
                }
                final permissions = snapshot.data ?? const [];
                if (permissions.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(l10n.adminNoPermissions),
                  );
                }
                return Column(
                  children: [
                    for (final permission in permissions)
                      ListTile(
                        dense: true,
                        title: Text(permission.screenKey),
                        trailing: Text(permission.actionKey),
                      ),
                  ],
                );
              },
            ),
        ],
      );

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _assignmentError = null;
      _statusMessage = null;
    });
    try {
      final accounts = await widget.service.listAccounts();
      final creationOptions = widget.canCreateAccounts && widget.canViewRoles
          ? await widget.service.accountCreationOptions()
          : null;
      final roles = widget.canAssignRoles
          ? await widget.service.listRoles()
          : (creationOptions?.roles ?? const <AdminRoleSummary>[]);
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _roles = roles;
        _creationRoles = creationOptions?.roles ?? const [];
        _creationStatuses = creationOptions?.statuses ?? const [];
        if (!_creationStatuses.contains(_selectedAccountStatus)) {
          _selectedAccountStatus = null;
        }
        _selectedRoleIds.removeWhere(
          (accountId, roleId) => !accounts.any(
            (account) =>
                account.accountId == accountId &&
                roles.any((role) => role.roleId == roleId),
          ),
        );
        _loading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'failed';
      });
    }
  }

  Future<void> _assignRole(int accountId, int? roleId) async {
    if (roleId == null) return;
    setState(() {
      _assigningAccountIds.add(accountId);
      _assignmentError = null;
      _statusMessage = null;
    });
    try {
      await widget.service.assignRole(accountId: accountId, roleId: roleId);
      if (!mounted) return;
      setState(() {
        _assigningAccountIds.remove(accountId);
      });
      await _load();
      if (mounted) {
        setState(() {
          _statusMessage = AppLocalizations.of(context)!
              .adminAssignmentComplete;
        });
      }
    } on Object {
      if (!mounted) return;
      setState(() {
        _assigningAccountIds.remove(accountId);
        _assignmentError = 'failed';
      });
    }
  }
}

final class _LoadFailure extends StatelessWidget {
  const _LoadFailure({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: onRetry, child: Text(retryLabel)),
        ],
      ),
    ),
  );
}
