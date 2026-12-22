import 'package:delivery_marketplace_client/features/admin_accounts/admin_accounts_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Dynamic role catalogue and per-screen/action grant editor.
final class AdminRolesScreen extends StatefulWidget {
  const AdminRolesScreen({
    super.key,
    required this.service,
    required this.canCreateRole,
    required this.canRenameRole,
    required this.canManageRolePermissions,
    required this.manageableGrantKeys,
  });

  final AdminAccountsService service;
  final bool canCreateRole;
  final bool canRenameRole;
  final bool canManageRolePermissions;

  /// Actor-held grants encoded as `screenKey/actionKey`.
  final Set<String> manageableGrantKeys;

  @override
  State<AdminRolesScreen> createState() => _AdminRolesScreenState();
}

final class _AdminRolesScreenState extends State<AdminRolesScreen> {
  final _roleKeyController = TextEditingController();
  final _displayNameController = TextEditingController();
  final Map<int, TextEditingController> _roleNameControllers = {};
  List<AdminRoleSummary> _roles = const [];
  List<AdminPermissionSummary> _permissions = const [];
  final Map<int, Set<int>> _savedGrantsByRole = {};
  final Map<int, Set<int>> _selectedGrantsByRole = {};
  final Map<int, bool> _grantLoadFailedByRole = {};
  bool _loading = true;
  bool _creating = false;
  final Set<int> _renaming = {};
  final Set<int> _savingGrants = {};
  String? _loadError;
  String? _actionError;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _roleKeyController.dispose();
    _displayNameController.dispose();
    for (final controller in _roleNameControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.adminRolesTitle)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(
                      key: Key('admin-roles-loading'),
                    ),
                  )
                : _loadError != null
                ? _RolesLoadFailure(
                    message: l10n.adminRolesLoadFailed,
                    retryLabel: l10n.adminRetry,
                    onRetry: _load,
                  )
                : ListView(
                    key: const Key('admin-roles-list'),
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (widget.canCreateRole) _createRoleCard(l10n),
                      if (_roles.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            l10n.adminRolesEmpty,
                            key: const Key('admin-roles-empty'),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      for (final role in _roles) _roleCard(role, l10n),
                      if (_actionError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            l10n.adminRoleActionFailed,
                            key: const Key('admin-role-action-error'),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (_statusMessage != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            _statusMessage!,
                            key: const Key('admin-role-status'),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _createRoleCard(AppLocalizations l10n) => Card(
    key: const Key('admin-create-role-card'),
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.adminCreateRole,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('admin-role-key'),
            controller: _roleKeyController,
            enabled: !_creating,
            autocorrect: false,
            decoration: InputDecoration(labelText: l10n.adminRoleKey),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('admin-role-display-name'),
            controller: _displayNameController,
            enabled: !_creating,
            decoration: InputDecoration(labelText: l10n.adminDisplayName),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton(
              key: const Key('admin-create-role'),
              onPressed: _creating ? null : _createRole,
              child: _creating
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.adminCreateRole),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _roleCard(AdminRoleSummary role, AppLocalizations l10n) {
    final canEditRole = !role.isSystemRole;
    final nameController = _roleNameControllers.putIfAbsent(
      role.roleId,
      () => TextEditingController(text: role.displayName),
    );
    final currentGrants = _selectedGrantsByRole[role.roleId] ?? const <int>{};
    final assignedUnmanageable = _permissions.any(
      (permission) =>
          currentGrants.contains(permission.permissionId) &&
          !_canManageGrant(permission),
    );
    final isSaving = _savingGrants.contains(role.roleId);

    return Card(
      key: Key('admin-role-${role.roleId}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        key: Key('admin-role-expansion-${role.roleId}'),
        title: Text(role.displayName),
        subtitle: Text(role.roleKey),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          if (role.isSystemRole)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Chip(label: Text(l10n.adminRoleSystem)),
            )
          else
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Chip(label: Text(l10n.adminRoleDynamic)),
            ),
          if (canEditRole && widget.canRenameRole) ...[
            TextField(
              key: Key('admin-role-name-${role.roleId}'),
              controller: nameController,
              enabled: !_renaming.contains(role.roleId),
              decoration: InputDecoration(labelText: l10n.adminDisplayName),
              onChanged: (_) => setState(() {
                _actionError = null;
                _statusMessage = null;
              }),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton(
                key: Key('admin-rename-role-${role.roleId}'),
                onPressed:
                    _renaming.contains(role.roleId) ||
                        nameController.text.trim().isEmpty ||
                        nameController.text.trim() == role.displayName
                    ? null
                    : () => _renameRole(role, nameController),
                child: Text(l10n.adminRenameRole),
              ),
            ),
          ],
          if (widget.canManageRolePermissions && !role.isSystemRole) ...[
            const Divider(),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                l10n.adminRoleGrants,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 8),
            if (_grantLoadFailedByRole[role.roleId] == true)
              Text(l10n.adminRoleActionFailed)
            else if (!_selectedGrantsByRole.containsKey(role.roleId))
              const CircularProgressIndicator(
                key: Key('admin-role-grants-loading'),
              )
            else if (_permissions.isEmpty)
              Text(l10n.adminNoGrantablePermissions)
            else ...[
              for (final permission in _permissions)
                CheckboxListTile(
                  key: Key(
                    'admin-role-grant-${role.roleId}-${permission.permissionId}',
                  ),
                  value: currentGrants.contains(permission.permissionId),
                  onChanged:
                      canEditRole && !isSaving && _canManageGrant(permission)
                      ? (checked) => _toggleGrant(
                          role.roleId,
                          permission.permissionId,
                          checked ?? false,
                        )
                      : null,
                  title: Text(permission.screenKey),
                  subtitle: Text(permission.actionKey),
                  controlAffinity: ListTileControlAffinity.leading,
                  dense: true,
                ),
              if (canEditRole)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FilledButton(
                    key: Key('admin-save-grants-${role.roleId}'),
                    onPressed:
                        isSaving ||
                            !_grantsChanged(role.roleId) ||
                            assignedUnmanageable
                        ? null
                        : () => _saveGrants(role.roleId),
                    child: isSaving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(l10n.adminSaveGrants),
                  ),
                ),
            ],
          ],
          if (!widget.canManageRolePermissions)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(l10n.adminSelectRole),
            ),
        ],
      ),
    );
  }

  bool _canManageGrant(AdminPermissionSummary permission) => widget
      .manageableGrantKeys
      .contains('${permission.screenKey}/${permission.actionKey}');

  bool _grantsChanged(int roleId) {
    final current = _selectedGrantsByRole[roleId];
    final saved = _savedGrantsByRole[roleId];
    if (current == null || saved == null) {
      return false;
    }
    return current.length != saved.length || !current.containsAll(saved);
  }

  void _toggleGrant(int roleId, int permissionId, bool checked) {
    setState(() {
      final selected = Set<int>.from(
        _selectedGrantsByRole[roleId] ?? const <int>{},
      );
      if (checked) {
        selected.add(permissionId);
      } else {
        selected.remove(permissionId);
      }
      _selectedGrantsByRole[roleId] = selected;
      _actionError = null;
      _statusMessage = null;
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _actionError = null;
      _statusMessage = null;
    });
    try {
      final roles = await widget.service.listRoles();
      final permissions = widget.canManageRolePermissions
          ? await widget.service.listPermissions()
          : const <AdminPermissionSummary>[];
      final dynamicRoles = roles.where((role) => !role.isSystemRole);
      final grantResults = widget.canManageRolePermissions
          ? await Future.wait(
              dynamicRoles.map((role) async {
                try {
                  return MapEntry(
                    role.roleId,
                    await widget.service.rolePermissions(role.roleId),
                  );
                } on Object {
                  return MapEntry(role.roleId, null);
                }
              }),
            )
          : const <MapEntry<int, List<AdminPermissionSummary>?>>[];
      if (!mounted) return;
      for (final role in roles) {
        _roleNameControllers.putIfAbsent(
          role.roleId,
          () => TextEditingController(text: role.displayName),
        );
      }
      setState(() {
        _roles = roles;
        _permissions = permissions;
        _selectedGrantsByRole.clear();
        _savedGrantsByRole.clear();
        _grantLoadFailedByRole.clear();
        for (final result in grantResults) {
          final rolePermissions = result.value;
          if (rolePermissions == null) {
            _grantLoadFailedByRole[result.key] = true;
            continue;
          }
          final ids = rolePermissions
              .map((permission) => permission.permissionId)
              .toSet();
          _selectedGrantsByRole[result.key] = Set<int>.from(ids);
          _savedGrantsByRole[result.key] = Set<int>.from(ids);
        }
        _loading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _loadError = 'failed';
        _loading = false;
      });
    }
  }

  Future<void> _createRole() async {
    final roleKey = _roleKeyController.text.trim();
    final displayName = _displayNameController.text.trim();
    if (roleKey.isEmpty || displayName.isEmpty) {
      setState(() => _actionError = 'failed');
      return;
    }
    setState(() {
      _creating = true;
      _actionError = null;
      _statusMessage = null;
    });
    try {
      await widget.service.createRole(
        roleKey: roleKey,
        displayName: displayName,
      );
      _roleKeyController.clear();
      _displayNameController.clear();
      await _load();
      if (mounted) {
        setState(() {
          _creating = false;
          _statusMessage = AppLocalizations.of(context)!.adminRoleCreated;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _creating = false;
          _actionError = 'failed';
        });
      }
    }
  }

  Future<void> _renameRole(
    AdminRoleSummary role,
    TextEditingController controller,
  ) async {
    final displayName = controller.text.trim();
    if (displayName.isEmpty) return;
    setState(() {
      _renaming.add(role.roleId);
      _actionError = null;
      _statusMessage = null;
    });
    try {
      await widget.service.renameRole(
        roleId: role.roleId,
        displayName: displayName,
      );
      await _load();
      if (mounted) {
        setState(() {
          _renaming.remove(role.roleId);
          _statusMessage = AppLocalizations.of(context)!.adminRoleUpdated;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _renaming.remove(role.roleId);
          _actionError = 'failed';
        });
      }
    }
  }

  Future<void> _saveGrants(int roleId) async {
    final selected = _selectedGrantsByRole[roleId];
    if (selected == null ||
        selected.any((id) => !_permissionIdIsManageable(id))) {
      return;
    }
    setState(() {
      _savingGrants.add(roleId);
      _actionError = null;
      _statusMessage = null;
    });
    try {
      await widget.service.replaceRolePermissions(
        roleId: roleId,
        permissionIds: selected.toList()..sort(),
      );
      _savedGrantsByRole[roleId] = Set<int>.from(selected);
      if (mounted) {
        setState(() {
          _savingGrants.remove(roleId);
          _statusMessage = AppLocalizations.of(context)!.adminGrantsSaved;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _savingGrants.remove(roleId);
          _actionError = 'failed';
        });
      }
    }
  }

  bool _permissionIdIsManageable(int permissionId) {
    for (final permission in _permissions) {
      if (permission.permissionId == permissionId) {
        return _canManageGrant(permission);
      }
    }
    return false;
  }
}

final class _RolesLoadFailure extends StatelessWidget {
  const _RolesLoadFailure({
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
