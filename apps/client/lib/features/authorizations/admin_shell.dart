import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/approvals/approvals_screen.dart';
import 'package:delivery_marketplace_client/features/admin_accounts/admin_accounts_screen.dart';
import 'package:delivery_marketplace_client/features/admin_accounts/admin_roles_screen.dart';
import 'package:delivery_marketplace_client/features/admin_accounts/admin_accounts_service.dart';
import 'package:delivery_marketplace_client/features/admin_branches/admin_branches_screen.dart';
import 'package:delivery_marketplace_client/features/admin_branches/admin_branches_service.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/products/admin_catalog_products_screen.dart';
import 'package:delivery_marketplace_client/features/admin_stores/admin_stores_screen.dart';
import 'package:delivery_marketplace_client/features/admin_stores/admin_stores_service.dart';
import 'package:delivery_marketplace_client/features/admin_stores/media/store_media_service.dart';
import 'package:delivery_marketplace_client/features/audit/suspicious_events_screen.dart';
import 'package:delivery_marketplace_client/features/authorizations/authorization_grant.dart';
import 'package:delivery_marketplace_client/features/authorizations/authorization_service.dart';
import 'package:delivery_marketplace_client/features/sessions/session_screen.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

final class AdminShell extends StatefulWidget {
  const AdminShell({
    super.key,
    required this.apiClient,
    required this.tokenStore,
    this.initialGrants,
    this.accountsScreenKey = 'admin.accounts',
    this.rolesScreenKey = 'admin.roles',
    this.storesScreenKey = 'admin.stores',
    this.storeCategoriesScreenKey = 'admin.store_categories',
    this.productsScreenKey = 'admin.catalog.products',
    this.productCategoriesScreenKey = 'admin.catalog.categories',
    this.approvalsScreenKey = 'admin.approvals',
    this.auditScreenKey = 'admin.audit.suspicious_events',
    required this.onSignedOut,
  });

  final ApiClient apiClient;
  final SessionTokenStore tokenStore;
  final Set<AuthorizationGrant>? initialGrants;
  final String accountsScreenKey;
  final String rolesScreenKey;
  final String storesScreenKey;
  final String storeCategoriesScreenKey;
  final String productsScreenKey;
  final String productCategoriesScreenKey;
  final String approvalsScreenKey;
  final String auditScreenKey;
  final ValueChanged<StoredSessionToken> onSignedOut;

  @override
  State<AdminShell> createState() => _AdminShellState();
}

enum _AdminDestination {
  accounts,
  stores,
  branches,
  catalog,
  roles,
  approvals,
  audit,
  sessions,
}

final class _AdminShellState extends State<AdminShell> {
  late final AuthorizationService _authorizationService;
  Set<AuthorizationGrant> _grants = const {};
  bool _loading = true;
  String? _loadError;
  _AdminDestination? _selected;

  @override
  void initState() {
    super.initState();
    _authorizationService = AuthorizationService(widget.apiClient);
    final initial = widget.initialGrants;
    if (initial != null) {
      _grants = initial;
      _loading = false;
    } else {
      _loadGrants();
    }
  }

  bool _allows(_AdminDestination destination) {
    if (destination == _AdminDestination.stores) return _canOpenStores;
    if (destination == _AdminDestination.catalog) return _canOpenCatalog;
    final screenKey = switch (destination) {
      _AdminDestination.accounts => widget.accountsScreenKey,
      _AdminDestination.stores => widget.storesScreenKey,
      _AdminDestination.branches => widget.storesScreenKey,
      _AdminDestination.catalog => widget.productsScreenKey,
      _AdminDestination.roles => widget.rolesScreenKey,
      _AdminDestination.approvals => widget.approvalsScreenKey,
      _AdminDestination.audit => widget.auditScreenKey,
      _AdminDestination.sessions => null,
    };
    if (screenKey == null) return true;
    return _grants.any((grant) => grant.allows(screenKey, 'view'));
  }

  bool get _canOpenStores =>
      _grants.any((grant) => grant.allows(widget.storesScreenKey, 'view')) ||
      _grants.any(
        (grant) => grant.allows(widget.storeCategoriesScreenKey, 'view'),
      );

  bool get _canOpenCatalog =>
      _grants.any((grant) => grant.allows(widget.productsScreenKey, 'view')) ||
      _grants.any(
        (grant) => grant.allows(widget.productCategoriesScreenKey, 'view'),
      );

  bool get _canOpenApprovalCenter =>
      _allows(_AdminDestination.approvals) ||
      _grants.any((grant) => grant.allows(widget.accountsScreenKey, 'edit'));

  bool _canNavigate(_AdminDestination destination) =>
      destination == _AdminDestination.stores
      ? _canOpenStores
      : destination == _AdminDestination.approvals
      ? _canOpenApprovalCenter
      : _allows(destination);

  Future<void> _loadGrants() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final grants = await _authorizationService.loadEffectiveGrants();
      if (!mounted) return;
      setState(() {
        _grants = grants;
        _loading = false;
        if (_selected != null && !_canNavigate(_selected!)) _selected = null;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _loadError = 'Could not load your current permissions.';
          _selected = null;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (_loading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final hasAdminPermission = _grants.any(
      (grant) =>
          grant.screenKey.startsWith('admin.') && grant.actionKey == 'view',
    );
    if (!hasAdminPermission) {
      return SessionScreen(
        apiClient: widget.apiClient,
        tokenStore: widget.tokenStore,
        onSignedOut: widget.onSignedOut,
      );
    }
    if (_loadError != null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.adminPermissionsLoadFailed,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _loadGrants,
                child: Text(l10n.adminRetry),
              ),
              TextButton(
                onPressed: () =>
                    setState(() => _selected = _AdminDestination.sessions),
                child: Text(l10n.adminSessionsNav),
              ),
            ],
          ),
        ),
      );
    }
    final selected = _selected;
    final content =
        selected == _AdminDestination.accounts &&
            _allows(_AdminDestination.accounts)
        ? AdminAccountsScreen(
            key: const ValueKey('admin-accounts-route'),
            service: AdminAccountsService(widget.apiClient),
            canAssignRoles:
                _grants.any(
                  (grant) => grant.allows(widget.accountsScreenKey, 'edit'),
                ) &&
                _grants.any(
                  (grant) => grant.allows(widget.rolesScreenKey, 'view'),
                ),
            canCreateAccounts: _grants.any(
              (grant) => grant.allows(widget.accountsScreenKey, 'add'),
            ),
            canRequestCredentialApproval: _grants.any(
              (grant) => grant.allows(widget.accountsScreenKey, 'edit'),
            ),
            canViewRoles: _grants.any(
              (grant) => grant.allows(widget.rolesScreenKey, 'view'),
            ),
          )
        : selected == _AdminDestination.roles &&
              _allows(_AdminDestination.roles)
        ? AdminRolesScreen(
            key: const ValueKey('admin-roles-route'),
            service: AdminAccountsService(widget.apiClient),
            manageableGrantKeys: _grants
                .map((grant) => '${grant.screenKey}/${grant.actionKey}')
                .toSet(),
            canCreateRole: _grants.any(
              (grant) => grant.allows(widget.rolesScreenKey, 'add'),
            ),
            canRenameRole: _grants.any(
              (grant) => grant.allows(widget.rolesScreenKey, 'edit'),
            ),
            canManageRolePermissions: _grants.any(
              (grant) => grant.allows(widget.rolesScreenKey, 'edit'),
            ),
          )
        : selected == _AdminDestination.stores && _canOpenStores
        ? AdminStoresScreen(
            key: const ValueKey('admin-stores-route'),
            service: AdminStoresService(widget.apiClient),
            mediaService: StoreMediaService(widget.apiClient),
            canViewStores: _grants.any(
              (grant) => grant.allows(widget.storesScreenKey, 'view'),
            ),
            canCreate: _grants.any(
              (grant) => grant.allows(widget.storesScreenKey, 'add'),
            ),
            canEdit: _grants.any(
              (grant) => grant.allows(widget.storesScreenKey, 'edit'),
            ),
            canDelete: _grants.any(
              (grant) => grant.allows(widget.storesScreenKey, 'delete'),
            ),
            canViewCategories: _grants.any(
              (grant) => grant.allows(widget.storeCategoriesScreenKey, 'view'),
            ),
            canCreateCategory: _grants.any(
              (grant) => grant.allows(widget.storeCategoriesScreenKey, 'add'),
            ),
            canEditCategory: _grants.any(
              (grant) => grant.allows(widget.storeCategoriesScreenKey, 'edit'),
            ),
            canDeleteCategory: _grants.any(
              (grant) =>
                  grant.allows(widget.storeCategoriesScreenKey, 'delete'),
            ),
          )
        : selected == _AdminDestination.catalog && _canOpenCatalog
        ? AdminCatalogProductsScreen(
            key: const ValueKey('admin-catalog-route'),
            apiClient: widget.apiClient,
            canViewProducts: _grants.any(
              (grant) => grant.allows(widget.productsScreenKey, 'view'),
            ),
            canAddProduct: _grants.any(
              (grant) => grant.allows(widget.productsScreenKey, 'add'),
            ),
            canEditProducts: _grants.any(
              (grant) => grant.allows(widget.productsScreenKey, 'edit'),
            ),
            canDeleteProducts: _grants.any(
              (grant) => grant.allows(widget.productsScreenKey, 'delete'),
            ),
            canViewCategories: _grants.any(
              (grant) => grant.allows(widget.productCategoriesScreenKey, 'view'),
            ),
            canAddCategories: _grants.any(
              (grant) => grant.allows(widget.productCategoriesScreenKey, 'add'),
            ),
            canEditCategories: _grants.any(
              (grant) => grant.allows(widget.productCategoriesScreenKey, 'edit'),
            ),
            canDeleteCategories: _grants.any(
              (grant) => grant.allows(widget.productCategoriesScreenKey, 'delete'),
            ),
          )
        : selected == _AdminDestination.approvals && _canOpenApprovalCenter
        ? ApprovalsScreen(
            key: const ValueKey('admin-approvals-route'),
            apiClient: widget.apiClient,
            canViewPending: _allows(_AdminDestination.approvals),
            canReview: _grants.any(
              (grant) => grant.allows(widget.approvalsScreenKey, 'approve'),
            ),
          )
        : selected == _AdminDestination.branches &&
              _allows(_AdminDestination.branches)
        ? AdminBranchesScreen(
            key: const ValueKey('admin-branches-route'),
            service: AdminBranchesService(widget.apiClient),
            canView: _grants.any(
              (grant) => grant.allows(widget.storesScreenKey, 'view'),
            ),
            canCreate: _grants.any(
              (grant) => grant.allows(widget.storesScreenKey, 'add'),
            ),
            canEdit: _grants.any(
              (grant) => grant.allows(widget.storesScreenKey, 'edit'),
            ),
            canDelete: _grants.any(
              (grant) => grant.allows(widget.storesScreenKey, 'delete'),
            ),
          )
        : selected == _AdminDestination.audit &&
              _allows(_AdminDestination.audit)
        ? SuspiciousEventsScreen(
            key: const ValueKey('admin-audit-route'),
            apiClient: widget.apiClient,
          )
        : selected == _AdminDestination.sessions
        ? SessionScreen(
            apiClient: widget.apiClient,
            tokenStore: widget.tokenStore,
            onSignedOut: widget.onSignedOut,
          )
        : _home();
    final destinations = <(_AdminDestination, String, IconData)>[
      if (_allows(_AdminDestination.accounts))
        (
          _AdminDestination.accounts,
          l10n.adminAccountsTitle,
          Icons.manage_accounts_outlined,
        ),
      if (_canOpenStores)
        (
          _AdminDestination.stores,
          l10n.storesTitle,
          Icons.store_mall_directory_outlined,
        ),
      if (_allows(_AdminDestination.branches))
        (_AdminDestination.branches, l10n.branchesTitle, Icons.store_outlined),
      if (_canOpenCatalog)
        (
          _AdminDestination.catalog,
          l10n.catalogTitle,
          Icons.inventory_2_outlined,
        ),
      if (_canOpenApprovalCenter)
        (
          _AdminDestination.approvals,
          l10n.adminApprovalsNav,
          Icons.fact_check_outlined,
        ),
      if (_allows(_AdminDestination.roles))
        (
          _AdminDestination.roles,
          l10n.adminRolesTitle,
          Icons.admin_panel_settings_outlined,
        ),
      if (_allows(_AdminDestination.audit))
        (
          _AdminDestination.audit,
          l10n.adminSecurityNav,
          Icons.security_outlined,
        ),
      (
        _AdminDestination.sessions,
        l10n.adminSessionsNav,
        Icons.devices_outlined,
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.adminAdministration),
        actions: [
          IconButton(
            tooltip: l10n.adminRefreshPermissions,
            onPressed: _loadGrants,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final rail = NavigationRail(
            selectedIndex: selected == null
                ? null
                : destinations.indexWhere((item) => item.$1 == selected),
            onDestinationSelected: (index) {
              final destination = destinations[index].$1;
              if (_canNavigate(destination))
                setState(() => _selected = destination);
            },
            labelType: NavigationRailLabelType.all,
            destinations: [
              for (final item in destinations)
                NavigationRailDestination(
                  icon: Icon(item.$3, key: Key('admin-nav-${item.$1.name}')),
                  label: Text(item.$2),
                ),
            ],
          );
          if (constraints.maxWidth < 650) {
            return Column(
              children: [
                Expanded(child: content),
                NavigationBar(
                  selectedIndex: selected == null
                      ? 0
                      : destinations.indexWhere((item) => item.$1 == selected),
                  onDestinationSelected: (index) {
                    final d = destinations[index].$1;
                    if (_canNavigate(d)) setState(() => _selected = d);
                  },
                  destinations: [
                    for (final item in destinations)
                      NavigationDestination(
                        key: Key('admin-nav-${item.$1.name}'),
                        icon: Icon(item.$3),
                        label: item.$2,
                      ),
                  ],
                ),
              ],
            );
          }
          return Row(
            children: [
              rail,
              const VerticalDivider(width: 1),
              Expanded(child: content),
            ],
          );
        },
      ),
    );
  }

  Widget _home() => Center(
    child:
        _grants.any(
          (grant) =>
              grant.screenKey.startsWith('admin.') && grant.actionKey == 'view',
        )
        ? Text(AppLocalizations.of(context)!.adminChooseArea)
        : Text(AppLocalizations.of(context)!.adminNoAreas),
  );
}
