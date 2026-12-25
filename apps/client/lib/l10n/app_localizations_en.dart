// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Delivery Marketplace';

  @override
  String get authTitle => 'Sign in';

  @override
  String get authCustomer => 'Customer';

  @override
  String get authEmployee => 'Employee';

  @override
  String get authPhoneNumber => 'Phone number';

  @override
  String get authVerificationCode => 'Verification code';

  @override
  String get authUsername => 'Username';

  @override
  String get authPassword => 'Password';

  @override
  String get authSendCode => 'Send code';

  @override
  String get authVerify => 'Verify and sign in';

  @override
  String get authUseAnotherNumber => 'Use another number';

  @override
  String get authEmployeeSignIn => 'Employee sign in';

  @override
  String get authOtpChallengeReady =>
      'Enter the verification code when available.';

  @override
  String get authEnterPhone => 'Enter a valid phone number.';

  @override
  String get authEnterCode => 'Enter the verification code.';

  @override
  String get authEnterEmployeeCredentials =>
      'Enter your username and password.';

  @override
  String get authSignInFailed =>
      'Sign in failed. Check your details and try again.';

  @override
  String get authInvalidResponse => 'The server returned an invalid response.';

  @override
  String get authServiceUnavailable => 'The service is unavailable. Try again.';

  @override
  String get sessionTitle => 'Sessions';

  @override
  String get sessionCurrentDevice => 'This device';

  @override
  String get sessionStartedAt => 'Started';

  @override
  String get sessionExpiresAt => 'Expires';

  @override
  String get sessionRevoke => 'Sign out this session';

  @override
  String get sessionLogOut => 'Sign out';

  @override
  String get sessionEmpty => 'No sessions found.';

  @override
  String get sessionRevoked => 'Session signed out.';

  @override
  String get sessionLoadFailed => 'Could not load sessions. Try again.';

  @override
  String get sessionRevoking => 'Signing out session…';

  @override
  String get adminAccountsTitle => 'Accounts';

  @override
  String get adminAccountsLoadFailed =>
      'Could not load accounts. Check your access and try again.';

  @override
  String get adminAccountsEmpty => 'No accounts found.';

  @override
  String get adminAccountId => 'Account';

  @override
  String get adminAccountStatus => 'Status';

  @override
  String get adminAccountRole => 'Role';

  @override
  String get adminAssignRole => 'Assign role';

  @override
  String get adminRolePicker => 'Select a role';

  @override
  String get adminAssign => 'Assign';

  @override
  String get adminAssignmentFailed => 'Could not assign this role.';

  @override
  String get adminAssignmentComplete => 'Role assignment saved.';

  @override
  String get adminNoDynamicRoles => 'No roles are available for assignment.';

  @override
  String get adminPermissions => 'Permissions';

  @override
  String get adminApprovalsTitle => 'Sensitive approvals';

  @override
  String get adminApprovalsEmpty => 'No pending approvals.';

  @override
  String get adminApprovalsLoadFailed =>
      'Could not load approvals. Check your access and try again.';

  @override
  String get adminApprovalTarget => 'Target';

  @override
  String get adminApprovalRequester => 'Requested by account';

  @override
  String get adminApprovalApprove => 'Approve';

  @override
  String get adminApprovalReject => 'Reject';

  @override
  String get adminApprovalSaving => 'Saving…';

  @override
  String get adminApprovalRecorded => 'Approval recorded.';

  @override
  String get adminApprovalRejected => 'Request rejected.';

  @override
  String get adminApprovalReviewFailed =>
      'Could not review this request. It may have changed; refresh and try again.';

  @override
  String get adminSecurityTitle => 'Security review';

  @override
  String get adminSecurityLoadFailed =>
      'Could not load security events. Check your access and try again.';

  @override
  String get adminSecurityEmpty => 'No events available for review.';

  @override
  String get adminEventId => 'Event';

  @override
  String get adminSystemActor => 'system';

  @override
  String get adminAdministration => 'Administration';

  @override
  String get adminRefreshPermissions => 'Refresh permissions';

  @override
  String get adminApprovalsNav => 'Approvals';

  @override
  String get adminSecurityNav => 'Security events';

  @override
  String get adminSessionsNav => 'Sessions';

  @override
  String get adminChooseArea => 'Choose an authorized administration area.';

  @override
  String get adminNoAreas =>
      'No administration areas are available for this account.';

  @override
  String get adminPermissionsLoadFailed =>
      'Could not load your current permissions.';

  @override
  String get adminRetry => 'Retry';

  @override
  String get adminRolePermissions => 'Role permissions';

  @override
  String get adminPermissionsUnavailable =>
      'Permission details are unavailable.';

  @override
  String get adminNoPermissions => 'No permissions assigned.';

  @override
  String get adminRolesTitle => 'Roles';

  @override
  String get adminRolesLoadFailed => 'Could not load roles.';

  @override
  String get adminRolesEmpty => 'No roles found.';

  @override
  String get adminCreateRole => 'Create role';

  @override
  String get adminRoleKey => 'Role key';

  @override
  String get adminDisplayName => 'Display name';

  @override
  String get adminRenameRole => 'Rename role';

  @override
  String get adminSaveRole => 'Save role';

  @override
  String get adminRoleCreated => 'Role created.';

  @override
  String get adminRoleUpdated => 'Role updated.';

  @override
  String get adminRoleActionFailed => 'Could not save this role.';

  @override
  String get adminRoleGrants => 'Role permissions';

  @override
  String get adminSaveGrants => 'Save permissions';

  @override
  String get adminGrantsSaved => 'Permissions saved.';

  @override
  String get adminRoleSystem => 'System role';

  @override
  String get adminRoleDynamic => 'Dynamic role';

  @override
  String get adminNoGrantablePermissions =>
      'No permissions are available to grant.';

  @override
  String get adminSelectRole => 'Select a role';

  @override
  String get adminRoleKeyRequired => 'Enter a role key.';

  @override
  String get adminAccountSearch => 'Search accounts';

  @override
  String get adminAccountSortBy => 'Sort by';

  @override
  String get adminAccountSortId => 'Account ID';

  @override
  String get adminAccountSortStatus => 'Status';

  @override
  String get adminAccountSortRole => 'Role';

  @override
  String get adminAccountPreviousPage => 'Previous page';

  @override
  String get adminAccountNextPage => 'Next page';

  @override
  String adminAccountPage(Object page, Object total) {
    return 'Page $page of $total';
  }

  @override
  String get adminAccountSortAscending => 'Ascending';

  @override
  String get adminAccountSortDescending => 'Descending';

  @override
  String get adminCreateStaffAccount => 'Create staff account';

  @override
  String get adminCreateAccount => 'Create account';

  @override
  String get adminAccountCreated => 'Account created.';

  @override
  String get adminAccountCreateFailed => 'Could not create this account.';

  @override
  String get adminCredentialUsername => 'New username';

  @override
  String get adminRequestCredentialApproval =>
      'Request credential change approval';

  @override
  String get adminApprovalReference => 'Approval reference';

  @override
  String get adminApprovalPending => 'Waiting for a reviewer.';

  @override
  String get adminApprovalApproved =>
      'Approved. Set the password once to apply this change.';

  @override
  String get adminApprovalRejectedStatus => 'Rejected.';

  @override
  String get adminApprovalConsumed => 'Credentials were set.';

  @override
  String get adminApprovalStatusUnavailable =>
      'Could not load approval status.';

  @override
  String get adminCredentialRequestFailed => 'Could not request approval.';

  @override
  String get adminSetPassword => 'Set password';

  @override
  String get adminOneTimePassword => 'New password';

  @override
  String get adminCredentialsSaved => 'Credentials updated.';

  @override
  String get adminCredentialsSaveFailed =>
      'Could not set credentials. The approval may no longer be usable.';

  @override
  String get adminRequestCredentials => 'Request credential change';

  @override
  String get adminMyRequests => 'My approval requests';

  @override
  String get adminTargetAccount => 'Target account';

  @override
  String adminAccountCreatedReference(Object accountId) {
    return 'Account $accountId created.';
  }

  @override
  String get storesTitle => 'Stores';

  @override
  String get storesLoadFailed => 'Could not load stores.';

  @override
  String get storesEmpty => 'No stores found.';

  @override
  String get storeCreate => 'Create store';

  @override
  String get storeEdit => 'Edit store';

  @override
  String get storeDelete => 'Delete store';

  @override
  String get storeNameArabic => 'Arabic name';

  @override
  String get storeNameEnglish => 'English name';

  @override
  String get storeCategories => 'Categories';

  @override
  String get storeStatus => 'Status';

  @override
  String get storeStatusUnavailable => 'Status unavailable';

  @override
  String get storeVisibility => 'Visibility';

  @override
  String get storeVisible => 'Visible to customers';

  @override
  String get storeHidden => 'Hidden from customers';

  @override
  String get storeOpen => 'Open';

  @override
  String get storeClosed => 'Closed';

  @override
  String get storeSuspended => 'Suspended';

  @override
  String get storeSave => 'Save';

  @override
  String get storeCancel => 'Cancel';

  @override
  String get storeSaved => 'Store saved.';

  @override
  String get storeDeleted => 'Store deleted.';

  @override
  String get storeSaveFailed => 'Could not save this store.';

  @override
  String get storeRequiredFields =>
      'Enter both store names and choose a status and visibility.';

  @override
  String get storeDeleteFailed => 'Could not delete this store.';

  @override
  String get storeCategoryTitle => 'Store categories';

  @override
  String get storeCategoryCreate => 'Create category';

  @override
  String get storeCategoryEdit => 'Edit category';

  @override
  String get storeCategoryDelete => 'Delete category';

  @override
  String get storeCategoryDeleteFailed =>
      'Could not delete this category. It may still be assigned to a store.';

  @override
  String get storeCategoryNameArabic => 'Category Arabic name';

  @override
  String get storeCategoryNameEnglish => 'Category English name';

  @override
  String get storeCategorySaved => 'Category saved.';

  @override
  String get storeCategorySaveFailed => 'Could not save this category.';

  @override
  String get storeCategoryRequiredFields =>
      'Enter both category names before saving.';

  @override
  String get storeCategoryDeleted => 'Category deleted.';

  @override
  String get storeCategoryEmpty => 'No categories found.';

  @override
  String get storeCategoryLoadFailed => 'Could not load store categories.';

  @override
  String get branchesTitle => 'Branches';

  @override
  String get storeLogo => 'Store logo';

  @override
  String get storeCover => 'Cover image';

  @override
  String get storeMediaMissing => 'No image uploaded.';

  @override
  String get storeMediaUpload => 'Upload image';

  @override
  String get storeMediaReplace => 'Replace image';

  @override
  String get storeMediaDelete => 'Delete image';

  @override
  String get storeMediaLoadFailed => 'Could not load this image.';

  @override
  String get storeMediaUploadFailed => 'Could not upload this image.';

  @override
  String get storeMediaDeleteFailed => 'Could not delete this image.';

  @override
  String get storeMediaUploading => 'Uploading image…';

  @override
  String get storeMediaInvalidFile =>
      'Choose a PNG, JPEG, or WebP image within the configured size limit.';

  @override
  String get storeMediaSaved => 'Image saved.';

  @override
  String get branchesStore => 'Store';

  @override
  String get branchesStoreRequired => 'Choose a store to manage its branches.';

  @override
  String get branchesLoadFailed => 'Could not load branches.';

  @override
  String get branchesEmpty => 'No branches found for this store.';

  @override
  String get branchesNoStores => 'No stores found.';

  @override
  String get branchesCreate => 'Add branch';

  @override
  String get branchesEdit => 'Edit branch';

  @override
  String get branchesDelete => 'Delete branch';

  @override
  String get branchAddress => 'Address';

  @override
  String get branchLatitude => 'Latitude';

  @override
  String get branchLongitude => 'Longitude';

  @override
  String get branchPhone => 'Phone';

  @override
  String get branchOpeningHours => 'Opening hours';

  @override
  String get branchDeliveryZone => 'Delivery zone';

  @override
  String get branchVisibility => 'Visibility';

  @override
  String get branchVisible => 'Visible to customers';

  @override
  String get branchHidden => 'Hidden from customers';

  @override
  String get branchSave => 'Save';

  @override
  String get branchCancel => 'Cancel';

  @override
  String get branchSaved => 'Branch saved.';

  @override
  String get branchDeleted => 'Branch deleted.';

  @override
  String get branchSaveFailed => 'Could not save this branch.';

  @override
  String get branchDeleteFailed => 'Could not delete this branch.';

  @override
  String get branchRequiredFields =>
      'Enter the address, phone, hours and zone, and choose visibility.';

  @override
  String get branchInvalidCoordinates =>
      'Enter valid latitude and longitude values. The location is required.';

  @override
  String get catalogTitle => 'Product catalog';

  @override
  String get catalogCategories => 'Categories';

  @override
  String get catalogProducts => 'Products';

  @override
  String get catalogNameArabic => 'Name in Arabic';

  @override
  String get catalogNameEnglish => 'Name in English';

  @override
  String get catalogParentCategory => 'Parent category';

  @override
  String get catalogCreateCategory => 'Add category';

  @override
  String get catalogEditCategory => 'Edit category';

  @override
  String get catalogDeleteCategory => 'Delete category';

  @override
  String get catalogCreateProduct => 'Add product';

  @override
  String get catalogEditProduct => 'Edit product';

  @override
  String get catalogDeleteProduct => 'Delete product';

  @override
  String get catalogBarcode => 'Barcode';

  @override
  String get catalogInternalCode => 'Internal code';

  @override
  String get catalogDescription => 'Description';

  @override
  String get catalogCategory => 'Category';

  @override
  String get catalogSubcategory => 'Subcategory';

  @override
  String get catalogWeightValue => 'Weight';

  @override
  String get catalogWeightUnit => 'Weight unit';

  @override
  String get catalogSizeValue => 'Size';

  @override
  String get catalogSizeUnit => 'Size unit';

  @override
  String get catalogLoadFailed => 'Could not load the product catalog.';

  @override
  String get catalogSaveFailed => 'Could not save this catalog item.';

  @override
  String get catalogDeleteFailed => 'Could not delete this catalog item.';

  @override
  String get catalogEmpty => 'No catalog items found.';

  @override
  String get catalogRequired =>
      'Enter both names, barcode and internal code, then choose a category.';

  @override
  String get catalogRetry => 'Try again.';

  @override
  String get catalogVariants => 'Product options';

  @override
  String get catalogVariantSize => 'Size';

  @override
  String get catalogVariantColor => 'Color';

  @override
  String get catalogVariantFlavor => 'Flavor';

  @override
  String get catalogCreateVariant => 'Add option';

  @override
  String get catalogEditVariant => 'Edit option';

  @override
  String get catalogDeleteVariant => 'Delete option';

  @override
  String get catalogVariantLoadFailed => 'Could not load product options.';

  @override
  String get catalogVariantSaveFailed => 'Could not save this option.';

  @override
  String get catalogVariantDeleteFailed => 'Could not delete this option.';

  @override
  String get catalogVariantEmpty => 'No options have been added.';

  @override
  String get catalogVariantRequired =>
      'Enter both Arabic and English option names and choose a type.';

  @override
  String get catalogVariantConflict =>
      'An option with these names already exists for this product.';

  @override
  String get productMediaTitle => 'Product images';

  @override
  String get productMediaUpload => 'Add image';

  @override
  String get productMediaDelete => 'Remove image';

  @override
  String get productMediaSetPrimary => 'Set as main image';

  @override
  String get productMediaMoveUp => 'Move image earlier';

  @override
  String get productMediaMoveDown => 'Move image later';

  @override
  String get productMediaVisible => 'Visible in catalog';

  @override
  String get productMediaHidden => 'Hidden from catalog';

  @override
  String get productMediaVisibilityFailed =>
      'Could not update product visibility.';

  @override
  String get productMediaEmpty => 'No product images have been added.';

  @override
  String get productMediaLoadFailed => 'Could not load product images.';

  @override
  String get productMediaSaveFailed => 'Could not save this image.';

  @override
  String get productMediaDeleteFailed => 'Could not remove this image.';

  @override
  String get productMediaProcessing => 'Processing image…';

  @override
  String get productMediaPrimary => 'Main image';

  @override
  String get branchItems => 'Branch products';

  @override
  String get branch => 'Branch';

  @override
  String get availability => 'Availability';

  @override
  String get available => 'Available';

  @override
  String get unavailable => 'Unavailable';

  @override
  String get substituteProductId => 'Substitute product ID';

  @override
  String get originalPrice => 'Original price';

  @override
  String get discountedPrice => 'Discounted price';

  @override
  String get priceHistory => 'Price history';

  @override
  String get saveBranchItem => 'Save branch product';

  @override
  String get branchItemSaved => 'Branch product saved.';

  @override
  String get branchItemError => 'Could not save or load branch product.';

  @override
  String get invalidPrice => 'Enter valid positive prices and discounts.';

  @override
  String get noBranchItems => 'No branch products or branches are available.';

  @override
  String get usdCurrency => 'USD';

  @override
  String get lbpCurrency => 'LBP';

  @override
  String get bulkPriceTitle => 'Bulk branch price update';

  @override
  String get bulkPriceSelectAll => 'Select all branch products';

  @override
  String get bulkPriceSelectItems => 'Select products to update';

  @override
  String get bulkPriceReference => 'Change reference';

  @override
  String get bulkPriceApply => 'Apply prices';

  @override
  String get bulkPriceApplied => 'Branch prices updated.';

  @override
  String get bulkPriceNoSelection => 'Select at least one branch product.';

  @override
  String get priceHistoryTitle => 'Price history';

  @override
  String get priceHistoryEmpty => 'No price changes have been recorded.';

  @override
  String get priceHistoryLoadFailed => 'Could not load price history.';

  @override
  String get priceHistoryRetry => 'Retry loading price history';

  @override
  String get priceHistoryChangedByReference => 'Changed by / reference';

  @override
  String get excelImportTitle => 'Import products and branch prices';

  @override
  String get excelImportChooseFile => 'Choose XLSX file';

  @override
  String get excelImportPreview => 'Preview and validate';

  @override
  String get excelImportCommit => 'Import valid file';

  @override
  String get excelImportRetry => 'Retry upload';

  @override
  String get excelImportPreviewFailed => 'Could not preview this workbook.';

  @override
  String get excelImportCommitFailed =>
      'Import failed. Correct the reported rows and retry.';

  @override
  String get excelImportNoFile => 'Choose an XLSX workbook first.';

  @override
  String get excelImportInvalidRows =>
      'Fix all reported rows before importing.';

  @override
  String get excelImportSuccess => 'Products and branch prices imported.';

  @override
  String get excelImportRows => 'Rows';

  @override
  String get excelImportValidRows => 'Valid rows';

  @override
  String get excelImportRow => 'Row';

  @override
  String get excelImportField => 'Field';

  @override
  String get excelImportError => 'Error';

  @override
  String get excelImportFileTooLarge =>
      'The workbook must be 5 MiB or smaller.';

  @override
  String get excelImportRequired => 'This workbook field is required.';

  @override
  String get excelImportNoPermission =>
      'You do not have permission to import catalog data.';

  @override
  String get customerCatalogTitle => 'Stores and catalog';

  @override
  String get customerSelectStore => 'Choose a store';

  @override
  String get customerSelectBranch => 'Choose a branch';

  @override
  String get customerStoresLoadFailed => 'Could not load stores.';

  @override
  String get customerStoresEmpty => 'No stores are available.';

  @override
  String get customerBranchesLoadFailed => 'Could not load branches.';

  @override
  String get customerBranchesEmpty => 'No visible branches are available.';

  @override
  String get customerProductsLoadFailed =>
      'Could not load this branch catalog.';

  @override
  String get customerProductsEmpty => 'No available products in this branch.';

  @override
  String get customerAvailable => 'Available';

  @override
  String get customerProductImage => 'Product image';

  @override
  String get customerNoImage => 'No image';

  @override
  String get customerUsdCurrency => 'USD';

  @override
  String get customerLbpCurrency => 'LBP';

  @override
  String get customerOriginalPrice => 'Original';

  @override
  String get customerDiscountedPrice => 'Current';

  @override
  String get pricingAdminTitle => 'Pricing administration';

  @override
  String get pricingFxTab => 'FX';

  @override
  String get pricingFeesTab => 'Fees';

  @override
  String get pricingAgreementsTab => 'Merchant agreements';

  @override
  String get pricingSubscriptionsTab => 'Subscriptions';

  @override
  String get pricingVersionsEmpty => 'No versions.';

  @override
  String get pricingLoadFailed => 'Could not load pricing data.';

  @override
  String get pricingRequestApproval => 'Request approval';

  @override
  String get pricingApprovalRequested => 'Approval requested.';

  @override
  String get pricingFormTitle => 'Create explicit draft';

  @override
  String get pricingSaveDraft => 'Save draft';

  @override
  String get pricingCancel => 'Cancel';

  @override
  String get pricingSourceCurrency => 'Source currency';

  @override
  String get pricingTargetCurrency => 'Target currency';

  @override
  String get pricingRateNumerator => 'Rate numerator';

  @override
  String get pricingRateDenominator => 'Rate denominator';

  @override
  String get pricingMarginNumerator => 'Margin numerator';

  @override
  String get pricingMarginDenominator => 'Margin denominator';

  @override
  String get pricingRoundingMode => 'Rounding mode';

  @override
  String get pricingEffectiveFrom => 'Effective from (UTC)';

  @override
  String get pricingFxVersionId => 'FX version ID';

  @override
  String get pricingCurrency => 'Currency';

  @override
  String get pricingRegionKey => 'Region key';

  @override
  String get pricingAggregationPolicy => 'Aggregation policy';

  @override
  String get pricingRulesJson => 'Explicit rules JSON';

  @override
  String get pricingPayloadJson => 'Explicit terms JSON';

  @override
  String get pricingCreateAgreement => 'Create agreement draft';

  @override
  String get pricingCreateSubscription => 'Create subscription draft';

  @override
  String get pricingStoreId => 'Store ID';

  @override
  String get pricingBranchId => 'Branch ID';

  @override
  String get pricingScope => 'Scope';

  @override
  String get pricingKind => 'Kind';

  @override
  String get pricingAmountNumerator => 'Amount numerator';

  @override
  String get pricingAmountDenominator => 'Amount denominator';

  @override
  String get pricingPriority => 'Priority';

  @override
  String get pricingSelectionPolicy => 'Selection policy';

  @override
  String get pricingInvoiceBasisKey => 'Invoice basis key';

  @override
  String get pricingIncludeStart => 'Include start';

  @override
  String get pricingEffectiveUntil => 'Effective until (UTC)';

  @override
  String get pricingIncludeEnd => 'Include end';

  @override
  String get pricingSubscriptionStatus => 'Subscription status';

  @override
  String get pricingFeeMinor => 'Fee amount in minor units';

  @override
  String get pricingFeeCurrency => 'Fee currency';

  @override
  String get pricingSubscriptionStoreId => 'Subscription store ID';

  @override
  String get pricingDraft => 'Draft';

  @override
  String get pricingPending => 'Pending approval';

  @override
  String get pricingApproved => 'Approved';

  @override
  String get pricingRejected => 'Rejected';

  @override
  String get pricingVersionReference => 'Version reference';

  @override
  String get pricingCreateFxDraft => 'Create FX draft';

  @override
  String get pricingCreateFeeDraft => 'Create fee draft';

  @override
  String get pricingIsoDateHint => 'Use an explicit ISO 8601 UTC date.';

  @override
  String get pricingFeeRulesHelper =>
      'Enter explicit fee rules; no defaults are inferred.';

  @override
  String get pricingLoadVersions => 'Load versions';

  @override
  String get customerAddressesTitle => 'My delivery addresses';

  @override
  String get customerAddressesNavigation => 'Addresses';

  @override
  String get customerAddressesEmpty => 'You have no saved addresses.';

  @override
  String get customerAddressAdd => 'Add address';

  @override
  String get customerAddressEdit => 'Edit address';

  @override
  String get customerAddressDelete => 'Delete address';

  @override
  String get customerAddressSelect => 'Choose this address';

  @override
  String get customerAddressSelected => 'Selected for this session';

  @override
  String get customerAddressLabel => 'Address label';

  @override
  String get customerAddressText => 'Delivery address details';

  @override
  String get customerAddressLatitude => 'Latitude (optional)';

  @override
  String get customerAddressLongitude => 'Longitude (optional)';

  @override
  String get customerAddressHome => 'Home';

  @override
  String get customerAddressWork => 'Work';

  @override
  String get customerAddressOther => 'Other';

  @override
  String get customerAddressUseDevice => 'Use device location';

  @override
  String get customerAddressDeviceLocated =>
      'Device coordinates added. Enter the address details before saving.';

  @override
  String get customerAddressPermissionDenied =>
      'Location permission was denied. You can still enter the address manually.';

  @override
  String get customerAddressPermissionDeniedForever =>
      'Location permission is blocked in device settings. You can still enter the address manually.';

  @override
  String get customerAddressServiceDisabled =>
      'Device location is turned off. You can still enter the address manually.';

  @override
  String get customerAddressLocationUnavailable =>
      'Device location is unavailable. You can still enter the address manually.';

  @override
  String get customerAddressFetchingLocation => 'Getting device location…';

  @override
  String get customerAddressSave => 'Save address';

  @override
  String get customerAddressCancel => 'Cancel';

  @override
  String get customerAddressLoadFailed =>
      'Could not load addresses. Try again.';

  @override
  String get customerAddressSaveFailed =>
      'Could not save this address. Try again.';

  @override
  String get customerAddressDeleteFailed =>
      'Could not delete this address. Try again.';

  @override
  String get customerAddressDeleteConfirm => 'Delete this saved address?';

  @override
  String get customerAddressSaved => 'Address saved.';

  @override
  String get customerAddressDeleted => 'Address deleted.';

  @override
  String get customerAddressInvalid =>
      'Enter a label and address. Coordinates must be valid and provided together.';

  @override
  String get customerAddressLocationSourceDevice => 'Device location';

  @override
  String get customerAddressLocationSourceManual => 'Manual location';

  @override
  String get customerAddressDeliveryRegion => 'Delivery region';

  @override
  String get customerAddressChooseRegion => 'Choose a delivery region';

  @override
  String get customerAddressRegionsFailed =>
      'Could not load delivery regions. Try again.';

  @override
  String get customerAddressRegionRequired =>
      'Choose an available delivery region before saving.';

  @override
  String get customerAddressRegion => 'Region';

  @override
  String get customerNearbyTitle => 'Nearby stores and branches';

  @override
  String get customerNearbyAddressesFailed =>
      'Could not load your saved addresses. Try again.';

  @override
  String get customerNearbyNoAddresses =>
      'Add a delivery address before looking for nearby branches.';

  @override
  String get customerNearbyChooseAddress => 'Choose a delivery address';

  @override
  String get customerNearbyAddressRequired =>
      'Choose one of your saved addresses to load eligible branches.';

  @override
  String get customerNearbyBranchesFailed =>
      'Could not load branches for this address. Try again.';

  @override
  String get customerNearbyBranchesEmpty =>
      'No open, visible branches serve this address.';

  @override
  String get customerNearbyStraightLineDistance =>
      'Approximate straight-line distance';

  @override
  String get customerNearbyChooseBranch => 'Choose branch';

  @override
  String get customerNearbyBranchSelected => 'Branch selected';

  @override
  String get customerNearbyClosestApproximateBranch =>
      'Closest by approximate straight-line distance';

  @override
  String get customerSearchTitle => 'Search and compare';

  @override
  String get customerSearchHint => 'Product name or barcode';

  @override
  String get customerSearchAction => 'Search';

  @override
  String get customerSearchEmpty => 'No matching products were found.';

  @override
  String get customerSearchFailed => 'Could not search products. Try again.';

  @override
  String get customerCompareSelected => 'Compare selected products';

  @override
  String get customerComparisonTitle => 'Price comparison by store and branch';

  @override
  String get customerCompareFailed =>
      'Could not compare these products. Try again.';

  @override
  String get customerUnavailable => 'Unavailable';

  @override
  String get customerPriceUnavailable => 'Price unavailable';

  @override
  String get customerFavoritesTitle => 'Favorites and offers';

  @override
  String get customerFavoritesSection => 'My favorites';

  @override
  String get customerFavoritesEmpty => 'You have no favorites yet.';

  @override
  String get customerFavoritesUnavailable =>
      'Favorites are unavailable. Try again.';

  @override
  String get customerFavoriteStore => 'Store';

  @override
  String get customerFavoriteProduct => 'Product';

  @override
  String get customerFavoriteAdd => 'Add to favorites';

  @override
  String get customerFavoriteRemove => 'Remove from favorites';

  @override
  String get customerAddFavoriteStore => 'Favorite a visible store';

  @override
  String get customerAddFavoriteProduct => 'Favorite a visible product';

  @override
  String get customerOffersTitle => 'Offers';

  @override
  String get customerOffersUnavailable =>
      'Customer offer eligibility is currently unavailable. No offers are shown.';

  @override
  String get customerOffersSubtitle =>
      'Offers are not applied here. Cart conditions are checked when the cart is priced.';

  @override
  String get customerOffersAddressLabel => 'Choose a saved delivery address';

  @override
  String get customerOffersNoAddress =>
      'Save a delivery address to view offers for its delivery area.';

  @override
  String get customerOffersEmpty =>
      'No eligible offers are available for this address right now.';

  @override
  String get customerOfferAvailable => 'Available for this delivery area';

  @override
  String get customerOfferCheckAtQuote =>
      'Cart conditions must be checked when pricing the cart; a discount is not guaranteed.';

  @override
  String customerOfferMinimumOrderCondition(Object amount, Object currency) {
    return 'Cart subtotal must reach $amount $currency.';
  }

  @override
  String customerOfferBuyXGetYCondition(
    Object buyQuantity,
    Object getQuantity,
  ) {
    return 'Buy $buyQuantity, get $getQuantity additional item(s), subject to quote confirmation.';
  }

  @override
  String get customerOfferFreeDeliveryCondition =>
      'Free delivery is subject to quote confirmation.';

  @override
  String get customerOfferDiscountedDeliveryCondition =>
      'A delivery discount is subject to quote confirmation.';

  @override
  String customerOfferPercentageBenefit(Object percent) {
    return 'Potential $percent% discount, subject to quote confirmation.';
  }

  @override
  String customerOfferFixedBenefit(Object amount, Object currency) {
    return 'Potential fixed discount of $amount $currency, subject to quote confirmation.';
  }

  @override
  String customerOfferBuyXGetYFreeBenefit(
    Object buyProduct,
    Object buyQuantity,
    Object getProduct,
    Object getQuantity,
  ) {
    return 'Buy $buyQuantity of $buyProduct; get $getQuantity additional $getProduct, subject to quote confirmation.';
  }

  @override
  String customerOfferBuyXGetYPercentageBenefit(
    Object buyProduct,
    Object buyQuantity,
    Object getProduct,
    Object getQuantity,
    Object percent,
  ) {
    return 'Buy $buyQuantity of $buyProduct to qualify for $getQuantity additional $getProduct with a potential $percent% benefit.';
  }

  @override
  String customerOfferBuyXGetYFixedBenefit(
    Object amount,
    Object buyProduct,
    Object buyQuantity,
    Object currency,
    Object getProduct,
    Object getQuantity,
  ) {
    return 'Buy $buyQuantity of $buyProduct to qualify for $getQuantity additional $getProduct with a potential benefit of $amount $currency per item.';
  }

  @override
  String get customerOfferFreeDeliveryBenefit =>
      'Free delivery may apply after quote confirmation.';

  @override
  String customerOfferDeliveryPercentageBenefit(Object percent) {
    return 'Potential $percent% delivery discount, subject to quote confirmation.';
  }

  @override
  String customerOfferDeliveryFixedBenefit(Object amount, Object currency) {
    return 'Potential delivery discount of $amount $currency, subject to quote confirmation.';
  }

  @override
  String customerOfferTargetProduct(Object name) {
    return 'Product: $name';
  }

  @override
  String customerOfferTargetStore(Object name) {
    return 'Store: $name';
  }

  @override
  String customerOfferTargetBranch(Object name) {
    return 'Branch: $name';
  }

  @override
  String customerOfferTargetAddress(Object address) {
    return 'Location: $address';
  }

  @override
  String get customerOfferFixedPerCart =>
      'Fixed benefit is counted once per cart.';

  @override
  String get customerOfferFixedPerEligibleUnit =>
      'Fixed benefit is counted per eligible unit.';

  @override
  String get checkoutSettingsTitle => 'Checkout settings';

  @override
  String get checkoutSettingsLoadFailed => 'Could not load checkout settings.';

  @override
  String get checkoutSettingsConfirmationUnavailable =>
      'These settings expose customer choices only. Order confirmation remains unavailable until its order flow is implemented.';

  @override
  String checkoutSettingsRevision(int revision) {
    return 'Settings revision: $revision';
  }

  @override
  String get checkoutSettingsPayment => 'Cash on delivery';

  @override
  String get checkoutSettingsPaymentHelp =>
      'Choose which currencies customers may select for cash on delivery. No payment is collected electronically.';

  @override
  String get checkoutSettingsDelivery => 'Delivery timing';

  @override
  String get checkoutSettingsDeliveryHelp =>
      'Immediate and scheduled delivery are independent options. Disabled or incomplete options stay unavailable.';

  @override
  String get checkoutSettingsImmediate => 'Allow immediate delivery';

  @override
  String get checkoutSettingsScheduled => 'Allow scheduled delivery';

  @override
  String get checkoutSettingsTimezone => 'Timezone: Asia/Beirut';

  @override
  String get checkoutSettingsWindows => 'Available local time windows';

  @override
  String get checkoutSettingsWindowHelp =>
      'Use 24-hour HH:mm times. Add every window customers may choose.';

  @override
  String get checkoutSettingsAddWindow => 'Add time window';

  @override
  String get checkoutSettingsMinimumLead => 'Minimum advance notice';

  @override
  String get checkoutSettingsMinutes => 'Minutes';

  @override
  String get checkoutSettingsMaximumDays => 'Maximum booking horizon';

  @override
  String get checkoutSettingsDays => 'Days ahead';

  @override
  String get checkoutSettingsWeekday => 'Weekday';

  @override
  String get checkoutSettingsStart => 'Start';

  @override
  String get checkoutSettingsEnd => 'End';

  @override
  String get checkoutSettingsRemoveWindow => 'Remove window';

  @override
  String get checkoutSettingsUnknownPrice => 'Custom items without a price';

  @override
  String get checkoutSettingsUnknownPriceHelp =>
      'A custom item is never treated as zero. Confirmation remains blocked until its price is trusted and the customer approves the final quote.';

  @override
  String get checkoutSettingsBlockConfirmation =>
      'Block confirmation until a trusted price is available';

  @override
  String get checkoutSettingsPendingPricing => 'Allow a pending price request';

  @override
  String get checkoutSettingsPendingPricingHelp =>
      'A scoped staff member must set a trusted price; the customer must review and approve the complete updated quote before confirmation.';

  @override
  String get checkoutSettingsSave => 'Save settings';

  @override
  String get checkoutSettingsSaved => 'Settings saved.';

  @override
  String get checkoutSettingsInvalid =>
      'Enter valid windows, a minimum lead time, and a booking horizon before enabling scheduled delivery.';

  @override
  String get checkoutSettingsChanged =>
      'Settings changed elsewhere. Reload before saving again.';

  @override
  String get checkoutSettingsSaveFailed => 'Could not save checkout settings.';

  @override
  String get checkoutSettingsMonday => 'Monday';

  @override
  String get checkoutSettingsTuesday => 'Tuesday';

  @override
  String get checkoutSettingsWednesday => 'Wednesday';

  @override
  String get checkoutSettingsThursday => 'Thursday';

  @override
  String get checkoutSettingsFriday => 'Friday';

  @override
  String get checkoutSettingsSaturday => 'Saturday';

  @override
  String get checkoutSettingsSunday => 'Sunday';
}
