import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/features/approvals/approvals_screen.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/promotion_definitions_screen.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/promotion_definitions_service.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/promotion_coupons_screen.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/promotion_coupons_service.dart';
import 'package:delivery_marketplace_client/features/loyalty_admin/loyalty_programs_screen.dart';
import 'package:delivery_marketplace_client/features/loyalty_admin/loyalty_service.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/feature_copy.dart';
import 'package:delivery_marketplace_client/features/pricing_admin/pricing_admin_screen.dart';
import 'package:delivery_marketplace_client/features/pricing_admin/pricing_admin_service.dart';
import 'package:delivery_marketplace_client/features/checkout_settings/checkout_settings_screen.dart';
import 'package:delivery_marketplace_client/features/checkout_settings/checkout_settings_service.dart';
import 'package:delivery_marketplace_client/features/checkout_settings/checkout_pricing_requests_screen.dart';
import 'package:delivery_marketplace_client/features/checkout_settings/checkout_pricing_requests_service.dart';
import 'package:delivery_marketplace_client/features/delivery_unit_split_admin/delivery_unit_split_admin_screen.dart';
import 'package:delivery_marketplace_client/features/delivery_unit_split_admin/delivery_unit_split_admin_service.dart';
import 'package:delivery_marketplace_client/features/delivery_assignment/delivery_assignment_screen.dart';
import 'package:delivery_marketplace_client/features/delivery_assignment/delivery_assignment_service.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_catalog_service.dart';
import 'package:delivery_marketplace_client/features/purchase_checklist/delivery_purchase_checklist_screen.dart';
import 'package:delivery_marketplace_client/features/purchase_checklist/delivery_purchase_checklist_service.dart';
import 'package:delivery_marketplace_client/features/purchase_change_approval/purchase_change_approval_service.dart';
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
// ignore: deprecated_member_use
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
    this.promotionDefinitionsScreenKey = 'admin.promotions.definitions',
    this.promotionCouponsScreenKey = 'admin.promotions.coupons',
    this.loyaltyProgramsScreenKey = 'admin.loyalty.programs',
    this.pricingFxScreenKey = 'admin.pricing.fx',
    this.pricingFeesScreenKey = 'admin.pricing.fees',
    this.pricingAgreementsScreenKey = 'admin.pricing.merchant_agreements',
    this.checkoutSettingsScreenKey = 'admin.checkout.settings',
    this.checkoutPricingRequestsScreenKey = 'admin.checkout.custom_item_prices',
    this.deliveryUnitSplitSettingsScreenKey =
        'admin.delivery_unit.split.settings',
    this.deliveryUnitSplitScreenKey = 'admin.delivery_unit.split',
    this.deliveryAssignmentScreenKey = 'admin.delivery.assignment',
    this.deliveryAssignmentSettingsScreenKey =
        'admin.delivery.assignment.settings',
    this.deliveryOffersScreenKey = 'delivery.orders.offers',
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
  final String promotionDefinitionsScreenKey;
  final String promotionCouponsScreenKey;
  final String loyaltyProgramsScreenKey;
  final String pricingFxScreenKey;
  final String pricingFeesScreenKey;
  final String pricingAgreementsScreenKey;
  final String checkoutSettingsScreenKey;
  final String checkoutPricingRequestsScreenKey;
  final String deliveryUnitSplitSettingsScreenKey;
  final String deliveryUnitSplitScreenKey;
  final String deliveryAssignmentScreenKey;
  final String deliveryAssignmentSettingsScreenKey;
  final String deliveryOffersScreenKey;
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
  promotions,
  coupons,
  loyalty,
  pricing,
  checkoutSettings,
  checkoutPricingRequests,
  deliveryUnitSplit,
  deliveryAssignment,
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
    if (destination == _AdminDestination.pricing) return _canOpenPricing;
    if (destination == _AdminDestination.promotions) return _canOpenPromotions;
    if (destination == _AdminDestination.coupons) return _canOpenCoupons;
    if (destination == _AdminDestination.loyalty) return _canOpenLoyalty;
    if (destination == _AdminDestination.checkoutSettings) {
      return _canOpenCheckoutSettings;
    }
    if (destination == _AdminDestination.checkoutPricingRequests) {
      return _canOpenCheckoutPricingRequests;
    }
    if (destination == _AdminDestination.deliveryUnitSplit) {
      return _canOpenDeliveryUnitSplit;
    }
    if (destination == _AdminDestination.deliveryAssignment) {
      return _canOpenDeliveryAssignment;
    }
    final screenKey = switch (destination) {
      _AdminDestination.accounts => widget.accountsScreenKey,
      _AdminDestination.stores => widget.storesScreenKey,
      _AdminDestination.branches => widget.storesScreenKey,
      _AdminDestination.catalog => widget.productsScreenKey,
      _AdminDestination.roles => widget.rolesScreenKey,
      _AdminDestination.approvals => widget.approvalsScreenKey,
      _AdminDestination.audit => widget.auditScreenKey,
      _AdminDestination.promotions => widget.promotionDefinitionsScreenKey,
      _AdminDestination.coupons => widget.promotionCouponsScreenKey,
      _AdminDestination.loyalty => widget.loyaltyProgramsScreenKey,
      _AdminDestination.pricing => null,
      _AdminDestination.checkoutSettings => widget.checkoutSettingsScreenKey,
      _AdminDestination.checkoutPricingRequests =>
        widget.checkoutPricingRequestsScreenKey,
      _AdminDestination.deliveryUnitSplit => widget.deliveryUnitSplitScreenKey,
      _AdminDestination.deliveryAssignment =>
        widget.deliveryAssignmentScreenKey,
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

  bool get _canOpenPricing =>
      _grants.any((g) => g.allows(widget.pricingFxScreenKey, 'view')) ||
      _grants.any((g) => g.allows(widget.pricingFeesScreenKey, 'view')) ||
      _grants.any((g) => g.allows(widget.pricingAgreementsScreenKey, 'view'));

  bool get _canOpenCheckoutSettings =>
      _grants.any((g) => g.allows(widget.checkoutSettingsScreenKey, 'view'));

  bool get _canOpenCheckoutPricingRequests => _grants.any(
    (g) => g.allows(widget.checkoutPricingRequestsScreenKey, 'view'),
  );

  bool get _canOpenDeliveryUnitSplit =>
      _canViewDeliveryUnitSplitSettings || _canSplitDeliveryUnits;

  bool get _canViewDeliveryUnitSplitSettings => _grants.any(
    (grant) => grant.allows(widget.deliveryUnitSplitSettingsScreenKey, 'view'),
  );

  bool get _canEditDeliveryUnitSplitSettings => _grants.any(
    (grant) => grant.allows(widget.deliveryUnitSplitSettingsScreenKey, 'edit'),
  );

  bool get _canSplitDeliveryUnits => _grants.any(
    (grant) => grant.allows(widget.deliveryUnitSplitScreenKey, 'edit'),
  );

  bool get _canOpenDeliveryAssignment =>
      _canOfferDeliveryAssignments ||
      _canReviewDeliveryOffers ||
      _canViewDeliveryAssignmentSettings ||
      _canEditDeliveryAssignmentSettings;

  bool get _canOfferDeliveryAssignments => _grants.any(
    (grant) => grant.allows(widget.deliveryAssignmentScreenKey, 'edit'),
  );

  bool get _canReviewDeliveryOffers =>
      _grants.any(
        (grant) => grant.allows(widget.deliveryOffersScreenKey, 'view'),
      ) ||
      _grants.any(
        (grant) => grant.allows(widget.deliveryOffersScreenKey, 'edit'),
      );

  bool get _canViewDeliveryAssignmentSettings => _grants.any(
    (grant) => grant.allows(widget.deliveryAssignmentSettingsScreenKey, 'view'),
  );

  bool get _canEditDeliveryAssignmentSettings => _grants.any(
    (grant) => grant.allows(widget.deliveryAssignmentSettingsScreenKey, 'edit'),
  );

  bool _hasAction(String key, Set<String> actions) => _grants.any(
    (grant) => grant.screenKey == key && actions.contains(grant.actionKey),
  );

  bool get _canOpenPromotions =>
      _hasAction(widget.promotionDefinitionsScreenKey, const {'view'});

  bool get _canOpenCoupons =>
      _hasAction(widget.promotionCouponsScreenKey, const {'view'});

  bool get _canOpenLoyalty =>
      _hasAction(widget.loyaltyProgramsScreenKey, const {'view'});

  bool get _canReviewApprovals =>
      _grants.any((grant) => grant.allows(widget.approvalsScreenKey, 'view')) ||
      _grants.any(
        (grant) => grant.allows(widget.approvalsScreenKey, 'approve'),
      );

  bool get _canOpenApprovalCenter =>
      _canReviewApprovals ||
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
          grant.screenKey.startsWith('admin.') &&
          (grant.actionKey == 'view' ||
              (grant.screenKey == widget.approvalsScreenKey &&
                  grant.actionKey == 'approve')),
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
              (grant) =>
                  grant.allows(widget.productCategoriesScreenKey, 'view'),
            ),
            canAddCategories: _grants.any(
              (grant) => grant.allows(widget.productCategoriesScreenKey, 'add'),
            ),
            canEditCategories: _grants.any(
              (grant) =>
                  grant.allows(widget.productCategoriesScreenKey, 'edit'),
            ),
            canDeleteCategories: _grants.any(
              (grant) =>
                  grant.allows(widget.productCategoriesScreenKey, 'delete'),
            ),
          )
        : selected == _AdminDestination.approvals && _canOpenApprovalCenter
        ? ApprovalsScreen(
            key: const ValueKey('admin-approvals-route'),
            apiClient: widget.apiClient,
            canViewPending: _canReviewApprovals,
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
        : selected == _AdminDestination.promotions &&
              _allows(_AdminDestination.promotions)
        ? PromotionDefinitionsScreen(
            key: const ValueKey('admin-promotion-definitions-route'),
            service: PromotionDefinitionsService(widget.apiClient),
            canView: _grants.any(
              (g) => g.allows(widget.promotionDefinitionsScreenKey, 'view'),
            ),
            canCreate: _grants.any(
              (g) => g.allows(widget.promotionDefinitionsScreenKey, 'add'),
            ),
            canEdit: _grants.any(
              (g) => g.allows(widget.promotionDefinitionsScreenKey, 'edit'),
            ),
          )
        : selected == _AdminDestination.coupons &&
              _allows(_AdminDestination.coupons)
        ? PromotionCouponsScreen(
            key: const ValueKey('admin-promotion-coupons-route'),
            service: PromotionCouponsService(widget.apiClient),
            canView: _grants.any(
              (g) => g.allows(widget.promotionCouponsScreenKey, 'view'),
            ),
            canCreate: _grants.any(
              (g) => g.allows(widget.promotionCouponsScreenKey, 'add'),
            ),
            canEdit: _grants.any(
              (g) => g.allows(widget.promotionCouponsScreenKey, 'edit'),
            ),
          )
        : selected == _AdminDestination.loyalty &&
              _allows(_AdminDestination.loyalty)
        ? LoyaltyProgramsScreen(
            key: const ValueKey('admin-loyalty-programs-route'),
            service: LoyaltyAdminService(widget.apiClient),
            canView: _grants.any(
              (g) => g.allows(widget.loyaltyProgramsScreenKey, 'view'),
            ),
            canCreate: _grants.any(
              (g) => g.allows(widget.loyaltyProgramsScreenKey, 'add'),
            ),
            canEdit: _grants.any(
              (g) => g.allows(widget.loyaltyProgramsScreenKey, 'edit'),
            ),
            canApprove: _grants.any(
              (g) => g.allows(widget.loyaltyProgramsScreenKey, 'approve'),
            ),
          )
        : selected == _AdminDestination.pricing && _canOpenPricing
        ? AdminPricingScreen(
            key: const ValueKey('admin-pricing-route'),
            service: AdminPricingService(widget.apiClient),
            canViewFx: _grants.any(
              (g) => g.allows(widget.pricingFxScreenKey, 'view'),
            ),
            canCreateFx: _grants.any(
              (g) => g.allows(widget.pricingFxScreenKey, 'add'),
            ),
            canRequestFxApproval: _grants.any(
              (g) => g.allows(widget.pricingFxScreenKey, 'edit'),
            ),
            canViewFees: _grants.any(
              (g) => g.allows(widget.pricingFeesScreenKey, 'view'),
            ),
            canCreateFees: _grants.any(
              (g) => g.allows(widget.pricingFeesScreenKey, 'add'),
            ),
            canRequestFeesApproval: _grants.any(
              (g) => g.allows(widget.pricingFeesScreenKey, 'edit'),
            ),
            canViewAgreements: _grants.any(
              (g) => g.allows(widget.pricingAgreementsScreenKey, 'view'),
            ),
            canCreateAgreements: _grants.any(
              (g) => g.allows(widget.pricingAgreementsScreenKey, 'add'),
            ),
            canRequestAgreementApproval: _grants.any(
              (g) => g.allows(widget.pricingAgreementsScreenKey, 'edit'),
            ),
            canViewSubscriptions: _grants.any(
              (g) => g.allows(widget.pricingAgreementsScreenKey, 'view'),
            ),
            canCreateSubscriptions: _grants.any(
              (g) => g.allows(widget.pricingAgreementsScreenKey, 'add'),
            ),
            canRequestSubscriptionApproval: _grants.any(
              (g) => g.allows(widget.pricingAgreementsScreenKey, 'edit'),
            ),
          )
        : selected == _AdminDestination.checkoutSettings &&
              _canOpenCheckoutSettings
        ? CheckoutSettingsScreen(
            key: const ValueKey('admin-checkout-settings-route'),
            service: CheckoutSettingsService(widget.apiClient),
            canViewSettings: _grants.any(
              (g) => g.allows(widget.checkoutSettingsScreenKey, 'view'),
            ),
            canEditSettings: _grants.any(
              (g) => g.allows(widget.checkoutSettingsScreenKey, 'edit'),
            ),
          )
        : selected == _AdminDestination.checkoutPricingRequests &&
              _canOpenCheckoutPricingRequests
        ? CheckoutPricingRequestsScreen(
            key: const ValueKey('admin-checkout-pricing-requests-route'),
            service: CheckoutPricingRequestsService(widget.apiClient),
            canViewQueue: _grants.any(
              (g) => g.allows(widget.checkoutPricingRequestsScreenKey, 'view'),
            ),
            canEditPrices: _grants.any(
              (g) => g.allows(widget.checkoutPricingRequestsScreenKey, 'edit'),
            ),
          )
        : selected == _AdminDestination.deliveryUnitSplit &&
              _canOpenDeliveryUnitSplit
        ? DeliveryUnitSplitAdminScreen(
            key: const ValueKey('admin-delivery-unit-split-route'),
            service: DeliveryUnitSplitAdminService(widget.apiClient),
            canViewSettings: _canViewDeliveryUnitSplitSettings,
            canEditSettings: _canEditDeliveryUnitSplitSettings,
            canSplitOrders: _canSplitDeliveryUnits,
          )
        : selected == _AdminDestination.deliveryAssignment &&
              _canOpenDeliveryAssignment
        ? DeliveryAssignmentScreen(
            key: const ValueKey('delivery-assignment-route'),
            service: DeliveryAssignmentService(widget.apiClient),
            canOffer: _canOfferDeliveryAssignments,
            canReviewOffers: _canReviewDeliveryOffers,
            canViewSettings: _canViewDeliveryAssignmentSettings,
            canEditSettings: _canEditDeliveryAssignmentSettings,
            onOfferAccepted: (offer) {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DeliveryPurchaseChecklistScreen(
                    service: DeliveryPurchaseChecklistService(widget.apiClient),
                    purchaseChangeService: PurchaseChangeApprovalService(
                      widget.apiClient,
                    ),
                    catalogService: CustomerCatalogService(widget.apiClient),
                    orderId: offer.orderId,
                    deliveryUnitId: offer.deliveryUnitId,
                  ),
                ),
              );
            },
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
      if (_allows(_AdminDestination.promotions))
        (
          _AdminDestination.promotions,
          featureCopy(context, 'Promotions', 'العروض'),
          Icons.local_offer_outlined,
        ),
      if (_allows(_AdminDestination.coupons))
        (
          _AdminDestination.coupons,
          featureCopy(context, 'Coupons', 'القسائم'),
          Icons.confirmation_number_outlined,
        ),
      if (_allows(_AdminDestination.loyalty))
        (
          _AdminDestination.loyalty,
          featureCopy(context, 'Loyalty', 'الولاء'),
          Icons.stars_outlined,
        ),
      if (_allows(_AdminDestination.pricing))
        (
          _AdminDestination.pricing,
          l10n.pricingAdminTitle,
          Icons.payments_outlined,
        ),
      if (_allows(_AdminDestination.checkoutSettings))
        (
          _AdminDestination.checkoutSettings,
          l10n.checkoutSettingsTitle,
          Icons.tune_outlined,
        ),
      if (_allows(_AdminDestination.checkoutPricingRequests))
        (
          _AdminDestination.checkoutPricingRequests,
          featureCopy(context, 'Custom item prices', 'أسعار الأصناف المخصصة'),
          Icons.price_change_outlined,
        ),
      if (_allows(_AdminDestination.deliveryUnitSplit))
        (
          _AdminDestination.deliveryUnitSplit,
          featureCopy(context, 'Manual order split', 'تقسيم الطلبات يدوياً'),
          Icons.call_split_outlined,
        ),
      if (_allows(_AdminDestination.deliveryAssignment))
        (
          _AdminDestination.deliveryAssignment,
          featureCopy(context, 'Delivery assignment', 'إسناد التوصيل'),
          Icons.local_shipping_outlined,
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
