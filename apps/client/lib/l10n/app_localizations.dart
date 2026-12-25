// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
  ];

  /// Application title displayed to users.
  ///
  /// In en, this message translates to:
  /// **'Delivery Marketplace'**
  String get appTitle;

  /// No description provided for @authTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get authTitle;

  /// No description provided for @authCustomer.
  ///
  /// In en, this message translates to:
  /// **'Customer'**
  String get authCustomer;

  /// No description provided for @authEmployee.
  ///
  /// In en, this message translates to:
  /// **'Employee'**
  String get authEmployee;

  /// No description provided for @authPhoneNumber.
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get authPhoneNumber;

  /// No description provided for @authVerificationCode.
  ///
  /// In en, this message translates to:
  /// **'Verification code'**
  String get authVerificationCode;

  /// No description provided for @authUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get authUsername;

  /// No description provided for @authPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get authPassword;

  /// No description provided for @authSendCode.
  ///
  /// In en, this message translates to:
  /// **'Send code'**
  String get authSendCode;

  /// No description provided for @authVerify.
  ///
  /// In en, this message translates to:
  /// **'Verify and sign in'**
  String get authVerify;

  /// No description provided for @authUseAnotherNumber.
  ///
  /// In en, this message translates to:
  /// **'Use another number'**
  String get authUseAnotherNumber;

  /// No description provided for @authEmployeeSignIn.
  ///
  /// In en, this message translates to:
  /// **'Employee sign in'**
  String get authEmployeeSignIn;

  /// No description provided for @authOtpChallengeReady.
  ///
  /// In en, this message translates to:
  /// **'Enter the verification code when available.'**
  String get authOtpChallengeReady;

  /// No description provided for @authEnterPhone.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid phone number.'**
  String get authEnterPhone;

  /// No description provided for @authEnterCode.
  ///
  /// In en, this message translates to:
  /// **'Enter the verification code.'**
  String get authEnterCode;

  /// No description provided for @authEnterEmployeeCredentials.
  ///
  /// In en, this message translates to:
  /// **'Enter your username and password.'**
  String get authEnterEmployeeCredentials;

  /// No description provided for @authSignInFailed.
  ///
  /// In en, this message translates to:
  /// **'Sign in failed. Check your details and try again.'**
  String get authSignInFailed;

  /// No description provided for @authInvalidResponse.
  ///
  /// In en, this message translates to:
  /// **'The server returned an invalid response.'**
  String get authInvalidResponse;

  /// No description provided for @authServiceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The service is unavailable. Try again.'**
  String get authServiceUnavailable;

  /// No description provided for @sessionTitle.
  ///
  /// In en, this message translates to:
  /// **'Sessions'**
  String get sessionTitle;

  /// No description provided for @sessionCurrentDevice.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get sessionCurrentDevice;

  /// No description provided for @sessionStartedAt.
  ///
  /// In en, this message translates to:
  /// **'Started'**
  String get sessionStartedAt;

  /// No description provided for @sessionExpiresAt.
  ///
  /// In en, this message translates to:
  /// **'Expires'**
  String get sessionExpiresAt;

  /// No description provided for @sessionRevoke.
  ///
  /// In en, this message translates to:
  /// **'Sign out this session'**
  String get sessionRevoke;

  /// No description provided for @sessionLogOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get sessionLogOut;

  /// No description provided for @sessionEmpty.
  ///
  /// In en, this message translates to:
  /// **'No sessions found.'**
  String get sessionEmpty;

  /// No description provided for @sessionRevoked.
  ///
  /// In en, this message translates to:
  /// **'Session signed out.'**
  String get sessionRevoked;

  /// No description provided for @sessionLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load sessions. Try again.'**
  String get sessionLoadFailed;

  /// No description provided for @sessionRevoking.
  ///
  /// In en, this message translates to:
  /// **'Signing out session…'**
  String get sessionRevoking;

  /// No description provided for @adminAccountsTitle.
  ///
  /// In en, this message translates to:
  /// **'Accounts'**
  String get adminAccountsTitle;

  /// No description provided for @adminAccountsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load accounts. Check your access and try again.'**
  String get adminAccountsLoadFailed;

  /// No description provided for @adminAccountsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No accounts found.'**
  String get adminAccountsEmpty;

  /// No description provided for @adminAccountId.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get adminAccountId;

  /// No description provided for @adminAccountStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get adminAccountStatus;

  /// No description provided for @adminAccountRole.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get adminAccountRole;

  /// No description provided for @adminAssignRole.
  ///
  /// In en, this message translates to:
  /// **'Assign role'**
  String get adminAssignRole;

  /// No description provided for @adminRolePicker.
  ///
  /// In en, this message translates to:
  /// **'Select a role'**
  String get adminRolePicker;

  /// No description provided for @adminAssign.
  ///
  /// In en, this message translates to:
  /// **'Assign'**
  String get adminAssign;

  /// No description provided for @adminAssignmentFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not assign this role.'**
  String get adminAssignmentFailed;

  /// No description provided for @adminAssignmentComplete.
  ///
  /// In en, this message translates to:
  /// **'Role assignment saved.'**
  String get adminAssignmentComplete;

  /// No description provided for @adminNoDynamicRoles.
  ///
  /// In en, this message translates to:
  /// **'No roles are available for assignment.'**
  String get adminNoDynamicRoles;

  /// No description provided for @adminPermissions.
  ///
  /// In en, this message translates to:
  /// **'Permissions'**
  String get adminPermissions;

  /// No description provided for @adminApprovalsTitle.
  ///
  /// In en, this message translates to:
  /// **'Sensitive approvals'**
  String get adminApprovalsTitle;

  /// No description provided for @adminApprovalsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No pending approvals.'**
  String get adminApprovalsEmpty;

  /// No description provided for @adminApprovalsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load approvals. Check your access and try again.'**
  String get adminApprovalsLoadFailed;

  /// No description provided for @adminApprovalTarget.
  ///
  /// In en, this message translates to:
  /// **'Target'**
  String get adminApprovalTarget;

  /// No description provided for @adminApprovalRequester.
  ///
  /// In en, this message translates to:
  /// **'Requested by account'**
  String get adminApprovalRequester;

  /// No description provided for @adminApprovalApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get adminApprovalApprove;

  /// No description provided for @adminApprovalReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get adminApprovalReject;

  /// No description provided for @adminApprovalSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get adminApprovalSaving;

  /// No description provided for @adminApprovalRecorded.
  ///
  /// In en, this message translates to:
  /// **'Approval recorded.'**
  String get adminApprovalRecorded;

  /// No description provided for @adminApprovalRejected.
  ///
  /// In en, this message translates to:
  /// **'Request rejected.'**
  String get adminApprovalRejected;

  /// No description provided for @adminApprovalReviewFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not review this request. It may have changed; refresh and try again.'**
  String get adminApprovalReviewFailed;

  /// No description provided for @adminSecurityTitle.
  ///
  /// In en, this message translates to:
  /// **'Security review'**
  String get adminSecurityTitle;

  /// No description provided for @adminSecurityLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load security events. Check your access and try again.'**
  String get adminSecurityLoadFailed;

  /// No description provided for @adminSecurityEmpty.
  ///
  /// In en, this message translates to:
  /// **'No events available for review.'**
  String get adminSecurityEmpty;

  /// No description provided for @adminEventId.
  ///
  /// In en, this message translates to:
  /// **'Event'**
  String get adminEventId;

  /// No description provided for @adminSystemActor.
  ///
  /// In en, this message translates to:
  /// **'system'**
  String get adminSystemActor;

  /// No description provided for @adminAdministration.
  ///
  /// In en, this message translates to:
  /// **'Administration'**
  String get adminAdministration;

  /// No description provided for @adminRefreshPermissions.
  ///
  /// In en, this message translates to:
  /// **'Refresh permissions'**
  String get adminRefreshPermissions;

  /// No description provided for @adminApprovalsNav.
  ///
  /// In en, this message translates to:
  /// **'Approvals'**
  String get adminApprovalsNav;

  /// No description provided for @adminSecurityNav.
  ///
  /// In en, this message translates to:
  /// **'Security events'**
  String get adminSecurityNav;

  /// No description provided for @adminSessionsNav.
  ///
  /// In en, this message translates to:
  /// **'Sessions'**
  String get adminSessionsNav;

  /// No description provided for @adminChooseArea.
  ///
  /// In en, this message translates to:
  /// **'Choose an authorized administration area.'**
  String get adminChooseArea;

  /// No description provided for @adminNoAreas.
  ///
  /// In en, this message translates to:
  /// **'No administration areas are available for this account.'**
  String get adminNoAreas;

  /// No description provided for @adminPermissionsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load your current permissions.'**
  String get adminPermissionsLoadFailed;

  /// No description provided for @adminRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get adminRetry;

  /// No description provided for @adminRolePermissions.
  ///
  /// In en, this message translates to:
  /// **'Role permissions'**
  String get adminRolePermissions;

  /// No description provided for @adminPermissionsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Permission details are unavailable.'**
  String get adminPermissionsUnavailable;

  /// No description provided for @adminNoPermissions.
  ///
  /// In en, this message translates to:
  /// **'No permissions assigned.'**
  String get adminNoPermissions;

  /// No description provided for @adminRolesTitle.
  ///
  /// In en, this message translates to:
  /// **'Roles'**
  String get adminRolesTitle;

  /// No description provided for @adminRolesLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load roles.'**
  String get adminRolesLoadFailed;

  /// No description provided for @adminRolesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No roles found.'**
  String get adminRolesEmpty;

  /// No description provided for @adminCreateRole.
  ///
  /// In en, this message translates to:
  /// **'Create role'**
  String get adminCreateRole;

  /// No description provided for @adminRoleKey.
  ///
  /// In en, this message translates to:
  /// **'Role key'**
  String get adminRoleKey;

  /// No description provided for @adminDisplayName.
  ///
  /// In en, this message translates to:
  /// **'Display name'**
  String get adminDisplayName;

  /// No description provided for @adminRenameRole.
  ///
  /// In en, this message translates to:
  /// **'Rename role'**
  String get adminRenameRole;

  /// No description provided for @adminSaveRole.
  ///
  /// In en, this message translates to:
  /// **'Save role'**
  String get adminSaveRole;

  /// No description provided for @adminRoleCreated.
  ///
  /// In en, this message translates to:
  /// **'Role created.'**
  String get adminRoleCreated;

  /// No description provided for @adminRoleUpdated.
  ///
  /// In en, this message translates to:
  /// **'Role updated.'**
  String get adminRoleUpdated;

  /// No description provided for @adminRoleActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save this role.'**
  String get adminRoleActionFailed;

  /// No description provided for @adminRoleGrants.
  ///
  /// In en, this message translates to:
  /// **'Role permissions'**
  String get adminRoleGrants;

  /// No description provided for @adminSaveGrants.
  ///
  /// In en, this message translates to:
  /// **'Save permissions'**
  String get adminSaveGrants;

  /// No description provided for @adminGrantsSaved.
  ///
  /// In en, this message translates to:
  /// **'Permissions saved.'**
  String get adminGrantsSaved;

  /// No description provided for @adminRoleSystem.
  ///
  /// In en, this message translates to:
  /// **'System role'**
  String get adminRoleSystem;

  /// No description provided for @adminRoleDynamic.
  ///
  /// In en, this message translates to:
  /// **'Dynamic role'**
  String get adminRoleDynamic;

  /// No description provided for @adminNoGrantablePermissions.
  ///
  /// In en, this message translates to:
  /// **'No permissions are available to grant.'**
  String get adminNoGrantablePermissions;

  /// No description provided for @adminSelectRole.
  ///
  /// In en, this message translates to:
  /// **'Select a role'**
  String get adminSelectRole;

  /// No description provided for @adminRoleKeyRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a role key.'**
  String get adminRoleKeyRequired;

  /// No description provided for @adminAccountSearch.
  ///
  /// In en, this message translates to:
  /// **'Search accounts'**
  String get adminAccountSearch;

  /// No description provided for @adminAccountSortBy.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get adminAccountSortBy;

  /// No description provided for @adminAccountSortId.
  ///
  /// In en, this message translates to:
  /// **'Account ID'**
  String get adminAccountSortId;

  /// No description provided for @adminAccountSortStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get adminAccountSortStatus;

  /// No description provided for @adminAccountSortRole.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get adminAccountSortRole;

  /// No description provided for @adminAccountPreviousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get adminAccountPreviousPage;

  /// No description provided for @adminAccountNextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get adminAccountNextPage;

  /// No description provided for @adminAccountPage.
  ///
  /// In en, this message translates to:
  /// **'Page {page} of {total}'**
  String adminAccountPage(Object page, Object total);

  /// No description provided for @adminAccountSortAscending.
  ///
  /// In en, this message translates to:
  /// **'Ascending'**
  String get adminAccountSortAscending;

  /// No description provided for @adminAccountSortDescending.
  ///
  /// In en, this message translates to:
  /// **'Descending'**
  String get adminAccountSortDescending;

  /// No description provided for @adminCreateStaffAccount.
  ///
  /// In en, this message translates to:
  /// **'Create staff account'**
  String get adminCreateStaffAccount;

  /// No description provided for @adminCreateAccount.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get adminCreateAccount;

  /// No description provided for @adminAccountCreated.
  ///
  /// In en, this message translates to:
  /// **'Account created.'**
  String get adminAccountCreated;

  /// No description provided for @adminAccountCreateFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not create this account.'**
  String get adminAccountCreateFailed;

  /// No description provided for @adminCredentialUsername.
  ///
  /// In en, this message translates to:
  /// **'New username'**
  String get adminCredentialUsername;

  /// No description provided for @adminRequestCredentialApproval.
  ///
  /// In en, this message translates to:
  /// **'Request credential change approval'**
  String get adminRequestCredentialApproval;

  /// No description provided for @adminApprovalReference.
  ///
  /// In en, this message translates to:
  /// **'Approval reference'**
  String get adminApprovalReference;

  /// No description provided for @adminApprovalPending.
  ///
  /// In en, this message translates to:
  /// **'Waiting for a reviewer.'**
  String get adminApprovalPending;

  /// No description provided for @adminApprovalApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved. Set the password once to apply this change.'**
  String get adminApprovalApproved;

  /// No description provided for @adminApprovalRejectedStatus.
  ///
  /// In en, this message translates to:
  /// **'Rejected.'**
  String get adminApprovalRejectedStatus;

  /// No description provided for @adminApprovalConsumed.
  ///
  /// In en, this message translates to:
  /// **'Credentials were set.'**
  String get adminApprovalConsumed;

  /// No description provided for @adminApprovalStatusUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not load approval status.'**
  String get adminApprovalStatusUnavailable;

  /// No description provided for @adminCredentialRequestFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not request approval.'**
  String get adminCredentialRequestFailed;

  /// No description provided for @adminSetPassword.
  ///
  /// In en, this message translates to:
  /// **'Set password'**
  String get adminSetPassword;

  /// No description provided for @adminOneTimePassword.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get adminOneTimePassword;

  /// No description provided for @adminCredentialsSaved.
  ///
  /// In en, this message translates to:
  /// **'Credentials updated.'**
  String get adminCredentialsSaved;

  /// No description provided for @adminCredentialsSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not set credentials. The approval may no longer be usable.'**
  String get adminCredentialsSaveFailed;

  /// No description provided for @adminRequestCredentials.
  ///
  /// In en, this message translates to:
  /// **'Request credential change'**
  String get adminRequestCredentials;

  /// No description provided for @adminMyRequests.
  ///
  /// In en, this message translates to:
  /// **'My approval requests'**
  String get adminMyRequests;

  /// No description provided for @adminTargetAccount.
  ///
  /// In en, this message translates to:
  /// **'Target account'**
  String get adminTargetAccount;

  /// No description provided for @adminAccountCreatedReference.
  ///
  /// In en, this message translates to:
  /// **'Account {accountId} created.'**
  String adminAccountCreatedReference(Object accountId);

  /// No description provided for @storesTitle.
  ///
  /// In en, this message translates to:
  /// **'Stores'**
  String get storesTitle;

  /// No description provided for @storesLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load stores.'**
  String get storesLoadFailed;

  /// No description provided for @storesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No stores found.'**
  String get storesEmpty;

  /// No description provided for @storeCreate.
  ///
  /// In en, this message translates to:
  /// **'Create store'**
  String get storeCreate;

  /// No description provided for @storeEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit store'**
  String get storeEdit;

  /// No description provided for @storeDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete store'**
  String get storeDelete;

  /// No description provided for @storeNameArabic.
  ///
  /// In en, this message translates to:
  /// **'Arabic name'**
  String get storeNameArabic;

  /// No description provided for @storeNameEnglish.
  ///
  /// In en, this message translates to:
  /// **'English name'**
  String get storeNameEnglish;

  /// No description provided for @storeCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get storeCategories;

  /// No description provided for @storeStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get storeStatus;

  /// No description provided for @storeStatusUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Status unavailable'**
  String get storeStatusUnavailable;

  /// No description provided for @storeVisibility.
  ///
  /// In en, this message translates to:
  /// **'Visibility'**
  String get storeVisibility;

  /// No description provided for @storeVisible.
  ///
  /// In en, this message translates to:
  /// **'Visible to customers'**
  String get storeVisible;

  /// No description provided for @storeHidden.
  ///
  /// In en, this message translates to:
  /// **'Hidden from customers'**
  String get storeHidden;

  /// No description provided for @storeOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get storeOpen;

  /// No description provided for @storeClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get storeClosed;

  /// No description provided for @storeSuspended.
  ///
  /// In en, this message translates to:
  /// **'Suspended'**
  String get storeSuspended;

  /// No description provided for @storeSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get storeSave;

  /// No description provided for @storeCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get storeCancel;

  /// No description provided for @storeSaved.
  ///
  /// In en, this message translates to:
  /// **'Store saved.'**
  String get storeSaved;

  /// No description provided for @storeDeleted.
  ///
  /// In en, this message translates to:
  /// **'Store deleted.'**
  String get storeDeleted;

  /// No description provided for @storeSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save this store.'**
  String get storeSaveFailed;

  /// No description provided for @storeRequiredFields.
  ///
  /// In en, this message translates to:
  /// **'Enter both store names and choose a status and visibility.'**
  String get storeRequiredFields;

  /// No description provided for @storeDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete this store.'**
  String get storeDeleteFailed;

  /// No description provided for @storeCategoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Store categories'**
  String get storeCategoryTitle;

  /// No description provided for @storeCategoryCreate.
  ///
  /// In en, this message translates to:
  /// **'Create category'**
  String get storeCategoryCreate;

  /// No description provided for @storeCategoryEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit category'**
  String get storeCategoryEdit;

  /// No description provided for @storeCategoryDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete category'**
  String get storeCategoryDelete;

  /// No description provided for @storeCategoryDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete this category. It may still be assigned to a store.'**
  String get storeCategoryDeleteFailed;

  /// No description provided for @storeCategoryNameArabic.
  ///
  /// In en, this message translates to:
  /// **'Category Arabic name'**
  String get storeCategoryNameArabic;

  /// No description provided for @storeCategoryNameEnglish.
  ///
  /// In en, this message translates to:
  /// **'Category English name'**
  String get storeCategoryNameEnglish;

  /// No description provided for @storeCategorySaved.
  ///
  /// In en, this message translates to:
  /// **'Category saved.'**
  String get storeCategorySaved;

  /// No description provided for @storeCategorySaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save this category.'**
  String get storeCategorySaveFailed;

  /// No description provided for @storeCategoryRequiredFields.
  ///
  /// In en, this message translates to:
  /// **'Enter both category names before saving.'**
  String get storeCategoryRequiredFields;

  /// No description provided for @storeCategoryDeleted.
  ///
  /// In en, this message translates to:
  /// **'Category deleted.'**
  String get storeCategoryDeleted;

  /// No description provided for @storeCategoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No categories found.'**
  String get storeCategoryEmpty;

  /// No description provided for @storeCategoryLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load store categories.'**
  String get storeCategoryLoadFailed;

  /// No description provided for @branchesTitle.
  ///
  /// In en, this message translates to:
  /// **'Branches'**
  String get branchesTitle;

  /// No description provided for @storeLogo.
  ///
  /// In en, this message translates to:
  /// **'Store logo'**
  String get storeLogo;

  /// No description provided for @storeCover.
  ///
  /// In en, this message translates to:
  /// **'Cover image'**
  String get storeCover;

  /// No description provided for @storeMediaMissing.
  ///
  /// In en, this message translates to:
  /// **'No image uploaded.'**
  String get storeMediaMissing;

  /// No description provided for @storeMediaUpload.
  ///
  /// In en, this message translates to:
  /// **'Upload image'**
  String get storeMediaUpload;

  /// No description provided for @storeMediaReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace image'**
  String get storeMediaReplace;

  /// No description provided for @storeMediaDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete image'**
  String get storeMediaDelete;

  /// No description provided for @storeMediaLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load this image.'**
  String get storeMediaLoadFailed;

  /// No description provided for @storeMediaUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not upload this image.'**
  String get storeMediaUploadFailed;

  /// No description provided for @storeMediaDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete this image.'**
  String get storeMediaDeleteFailed;

  /// No description provided for @storeMediaUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading image…'**
  String get storeMediaUploading;

  /// No description provided for @storeMediaInvalidFile.
  ///
  /// In en, this message translates to:
  /// **'Choose a PNG, JPEG, or WebP image within the configured size limit.'**
  String get storeMediaInvalidFile;

  /// No description provided for @storeMediaSaved.
  ///
  /// In en, this message translates to:
  /// **'Image saved.'**
  String get storeMediaSaved;

  /// No description provided for @branchesStore.
  ///
  /// In en, this message translates to:
  /// **'Store'**
  String get branchesStore;

  /// No description provided for @branchesStoreRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose a store to manage its branches.'**
  String get branchesStoreRequired;

  /// No description provided for @branchesLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load branches.'**
  String get branchesLoadFailed;

  /// No description provided for @branchesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No branches found for this store.'**
  String get branchesEmpty;

  /// No description provided for @branchesNoStores.
  ///
  /// In en, this message translates to:
  /// **'No stores found.'**
  String get branchesNoStores;

  /// No description provided for @branchesCreate.
  ///
  /// In en, this message translates to:
  /// **'Add branch'**
  String get branchesCreate;

  /// No description provided for @branchesEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit branch'**
  String get branchesEdit;

  /// No description provided for @branchesDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete branch'**
  String get branchesDelete;

  /// No description provided for @branchAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get branchAddress;

  /// No description provided for @branchLatitude.
  ///
  /// In en, this message translates to:
  /// **'Latitude'**
  String get branchLatitude;

  /// No description provided for @branchLongitude.
  ///
  /// In en, this message translates to:
  /// **'Longitude'**
  String get branchLongitude;

  /// No description provided for @branchPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get branchPhone;

  /// No description provided for @branchOpeningHours.
  ///
  /// In en, this message translates to:
  /// **'Opening hours'**
  String get branchOpeningHours;

  /// No description provided for @branchDeliveryZone.
  ///
  /// In en, this message translates to:
  /// **'Delivery zone'**
  String get branchDeliveryZone;

  /// No description provided for @branchVisibility.
  ///
  /// In en, this message translates to:
  /// **'Visibility'**
  String get branchVisibility;

  /// No description provided for @branchVisible.
  ///
  /// In en, this message translates to:
  /// **'Visible to customers'**
  String get branchVisible;

  /// No description provided for @branchHidden.
  ///
  /// In en, this message translates to:
  /// **'Hidden from customers'**
  String get branchHidden;

  /// No description provided for @branchSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get branchSave;

  /// No description provided for @branchCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get branchCancel;

  /// No description provided for @branchSaved.
  ///
  /// In en, this message translates to:
  /// **'Branch saved.'**
  String get branchSaved;

  /// No description provided for @branchDeleted.
  ///
  /// In en, this message translates to:
  /// **'Branch deleted.'**
  String get branchDeleted;

  /// No description provided for @branchSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save this branch.'**
  String get branchSaveFailed;

  /// No description provided for @branchDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete this branch.'**
  String get branchDeleteFailed;

  /// No description provided for @branchRequiredFields.
  ///
  /// In en, this message translates to:
  /// **'Enter the address, phone, hours and zone, and choose visibility.'**
  String get branchRequiredFields;

  /// No description provided for @branchInvalidCoordinates.
  ///
  /// In en, this message translates to:
  /// **'Enter valid latitude and longitude values. The location is required.'**
  String get branchInvalidCoordinates;

  /// No description provided for @catalogTitle.
  ///
  /// In en, this message translates to:
  /// **'Product catalog'**
  String get catalogTitle;

  /// No description provided for @catalogCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get catalogCategories;

  /// No description provided for @catalogProducts.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get catalogProducts;

  /// No description provided for @catalogNameArabic.
  ///
  /// In en, this message translates to:
  /// **'Name in Arabic'**
  String get catalogNameArabic;

  /// No description provided for @catalogNameEnglish.
  ///
  /// In en, this message translates to:
  /// **'Name in English'**
  String get catalogNameEnglish;

  /// No description provided for @catalogParentCategory.
  ///
  /// In en, this message translates to:
  /// **'Parent category'**
  String get catalogParentCategory;

  /// No description provided for @catalogCreateCategory.
  ///
  /// In en, this message translates to:
  /// **'Add category'**
  String get catalogCreateCategory;

  /// No description provided for @catalogEditCategory.
  ///
  /// In en, this message translates to:
  /// **'Edit category'**
  String get catalogEditCategory;

  /// No description provided for @catalogDeleteCategory.
  ///
  /// In en, this message translates to:
  /// **'Delete category'**
  String get catalogDeleteCategory;

  /// No description provided for @catalogCreateProduct.
  ///
  /// In en, this message translates to:
  /// **'Add product'**
  String get catalogCreateProduct;

  /// No description provided for @catalogEditProduct.
  ///
  /// In en, this message translates to:
  /// **'Edit product'**
  String get catalogEditProduct;

  /// No description provided for @catalogDeleteProduct.
  ///
  /// In en, this message translates to:
  /// **'Delete product'**
  String get catalogDeleteProduct;

  /// No description provided for @catalogBarcode.
  ///
  /// In en, this message translates to:
  /// **'Barcode'**
  String get catalogBarcode;

  /// No description provided for @catalogInternalCode.
  ///
  /// In en, this message translates to:
  /// **'Internal code'**
  String get catalogInternalCode;

  /// No description provided for @catalogDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get catalogDescription;

  /// No description provided for @catalogCategory.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get catalogCategory;

  /// No description provided for @catalogSubcategory.
  ///
  /// In en, this message translates to:
  /// **'Subcategory'**
  String get catalogSubcategory;

  /// No description provided for @catalogWeightValue.
  ///
  /// In en, this message translates to:
  /// **'Weight'**
  String get catalogWeightValue;

  /// No description provided for @catalogWeightUnit.
  ///
  /// In en, this message translates to:
  /// **'Weight unit'**
  String get catalogWeightUnit;

  /// No description provided for @catalogSizeValue.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get catalogSizeValue;

  /// No description provided for @catalogSizeUnit.
  ///
  /// In en, this message translates to:
  /// **'Size unit'**
  String get catalogSizeUnit;

  /// No description provided for @catalogLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the product catalog.'**
  String get catalogLoadFailed;

  /// No description provided for @catalogSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save this catalog item.'**
  String get catalogSaveFailed;

  /// No description provided for @catalogDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete this catalog item.'**
  String get catalogDeleteFailed;

  /// No description provided for @catalogEmpty.
  ///
  /// In en, this message translates to:
  /// **'No catalog items found.'**
  String get catalogEmpty;

  /// No description provided for @catalogRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter both names, barcode and internal code, then choose a category.'**
  String get catalogRequired;

  /// No description provided for @catalogRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again.'**
  String get catalogRetry;

  /// No description provided for @catalogVariants.
  ///
  /// In en, this message translates to:
  /// **'Product options'**
  String get catalogVariants;

  /// No description provided for @catalogVariantSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get catalogVariantSize;

  /// No description provided for @catalogVariantColor.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get catalogVariantColor;

  /// No description provided for @catalogVariantFlavor.
  ///
  /// In en, this message translates to:
  /// **'Flavor'**
  String get catalogVariantFlavor;

  /// No description provided for @catalogCreateVariant.
  ///
  /// In en, this message translates to:
  /// **'Add option'**
  String get catalogCreateVariant;

  /// No description provided for @catalogEditVariant.
  ///
  /// In en, this message translates to:
  /// **'Edit option'**
  String get catalogEditVariant;

  /// No description provided for @catalogDeleteVariant.
  ///
  /// In en, this message translates to:
  /// **'Delete option'**
  String get catalogDeleteVariant;

  /// No description provided for @catalogVariantLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load product options.'**
  String get catalogVariantLoadFailed;

  /// No description provided for @catalogVariantSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save this option.'**
  String get catalogVariantSaveFailed;

  /// No description provided for @catalogVariantDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete this option.'**
  String get catalogVariantDeleteFailed;

  /// No description provided for @catalogVariantEmpty.
  ///
  /// In en, this message translates to:
  /// **'No options have been added.'**
  String get catalogVariantEmpty;

  /// No description provided for @catalogVariantRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter both Arabic and English option names and choose a type.'**
  String get catalogVariantRequired;

  /// No description provided for @catalogVariantConflict.
  ///
  /// In en, this message translates to:
  /// **'An option with these names already exists for this product.'**
  String get catalogVariantConflict;

  /// No description provided for @productMediaTitle.
  ///
  /// In en, this message translates to:
  /// **'Product images'**
  String get productMediaTitle;

  /// No description provided for @productMediaUpload.
  ///
  /// In en, this message translates to:
  /// **'Add image'**
  String get productMediaUpload;

  /// No description provided for @productMediaDelete.
  ///
  /// In en, this message translates to:
  /// **'Remove image'**
  String get productMediaDelete;

  /// No description provided for @productMediaSetPrimary.
  ///
  /// In en, this message translates to:
  /// **'Set as main image'**
  String get productMediaSetPrimary;

  /// No description provided for @productMediaMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move image earlier'**
  String get productMediaMoveUp;

  /// No description provided for @productMediaMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move image later'**
  String get productMediaMoveDown;

  /// No description provided for @productMediaVisible.
  ///
  /// In en, this message translates to:
  /// **'Visible in catalog'**
  String get productMediaVisible;

  /// No description provided for @productMediaHidden.
  ///
  /// In en, this message translates to:
  /// **'Hidden from catalog'**
  String get productMediaHidden;

  /// No description provided for @productMediaVisibilityFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not update product visibility.'**
  String get productMediaVisibilityFailed;

  /// No description provided for @productMediaEmpty.
  ///
  /// In en, this message translates to:
  /// **'No product images have been added.'**
  String get productMediaEmpty;

  /// No description provided for @productMediaLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load product images.'**
  String get productMediaLoadFailed;

  /// No description provided for @productMediaSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save this image.'**
  String get productMediaSaveFailed;

  /// No description provided for @productMediaDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not remove this image.'**
  String get productMediaDeleteFailed;

  /// No description provided for @productMediaProcessing.
  ///
  /// In en, this message translates to:
  /// **'Processing image…'**
  String get productMediaProcessing;

  /// No description provided for @productMediaPrimary.
  ///
  /// In en, this message translates to:
  /// **'Main image'**
  String get productMediaPrimary;

  /// No description provided for @branchItems.
  ///
  /// In en, this message translates to:
  /// **'Branch products'**
  String get branchItems;

  /// No description provided for @branch.
  ///
  /// In en, this message translates to:
  /// **'Branch'**
  String get branch;

  /// No description provided for @availability.
  ///
  /// In en, this message translates to:
  /// **'Availability'**
  String get availability;

  /// No description provided for @available.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get available;

  /// No description provided for @unavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get unavailable;

  /// No description provided for @substituteProductId.
  ///
  /// In en, this message translates to:
  /// **'Substitute product ID'**
  String get substituteProductId;

  /// No description provided for @originalPrice.
  ///
  /// In en, this message translates to:
  /// **'Original price'**
  String get originalPrice;

  /// No description provided for @discountedPrice.
  ///
  /// In en, this message translates to:
  /// **'Discounted price'**
  String get discountedPrice;

  /// No description provided for @priceHistory.
  ///
  /// In en, this message translates to:
  /// **'Price history'**
  String get priceHistory;

  /// No description provided for @saveBranchItem.
  ///
  /// In en, this message translates to:
  /// **'Save branch product'**
  String get saveBranchItem;

  /// No description provided for @branchItemSaved.
  ///
  /// In en, this message translates to:
  /// **'Branch product saved.'**
  String get branchItemSaved;

  /// No description provided for @branchItemError.
  ///
  /// In en, this message translates to:
  /// **'Could not save or load branch product.'**
  String get branchItemError;

  /// No description provided for @invalidPrice.
  ///
  /// In en, this message translates to:
  /// **'Enter valid positive prices and discounts.'**
  String get invalidPrice;

  /// No description provided for @noBranchItems.
  ///
  /// In en, this message translates to:
  /// **'No branch products or branches are available.'**
  String get noBranchItems;

  /// No description provided for @usdCurrency.
  ///
  /// In en, this message translates to:
  /// **'USD'**
  String get usdCurrency;

  /// No description provided for @lbpCurrency.
  ///
  /// In en, this message translates to:
  /// **'LBP'**
  String get lbpCurrency;

  /// No description provided for @bulkPriceTitle.
  ///
  /// In en, this message translates to:
  /// **'Bulk branch price update'**
  String get bulkPriceTitle;

  /// No description provided for @bulkPriceSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all branch products'**
  String get bulkPriceSelectAll;

  /// No description provided for @bulkPriceSelectItems.
  ///
  /// In en, this message translates to:
  /// **'Select products to update'**
  String get bulkPriceSelectItems;

  /// No description provided for @bulkPriceReference.
  ///
  /// In en, this message translates to:
  /// **'Change reference'**
  String get bulkPriceReference;

  /// No description provided for @bulkPriceApply.
  ///
  /// In en, this message translates to:
  /// **'Apply prices'**
  String get bulkPriceApply;

  /// No description provided for @bulkPriceApplied.
  ///
  /// In en, this message translates to:
  /// **'Branch prices updated.'**
  String get bulkPriceApplied;

  /// No description provided for @bulkPriceNoSelection.
  ///
  /// In en, this message translates to:
  /// **'Select at least one branch product.'**
  String get bulkPriceNoSelection;

  /// No description provided for @priceHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Price history'**
  String get priceHistoryTitle;

  /// No description provided for @priceHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No price changes have been recorded.'**
  String get priceHistoryEmpty;

  /// No description provided for @priceHistoryLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load price history.'**
  String get priceHistoryLoadFailed;

  /// No description provided for @priceHistoryRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry loading price history'**
  String get priceHistoryRetry;

  /// No description provided for @priceHistoryChangedByReference.
  ///
  /// In en, this message translates to:
  /// **'Changed by / reference'**
  String get priceHistoryChangedByReference;

  /// No description provided for @excelImportTitle.
  ///
  /// In en, this message translates to:
  /// **'Import products and branch prices'**
  String get excelImportTitle;

  /// No description provided for @excelImportChooseFile.
  ///
  /// In en, this message translates to:
  /// **'Choose XLSX file'**
  String get excelImportChooseFile;

  /// No description provided for @excelImportPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview and validate'**
  String get excelImportPreview;

  /// No description provided for @excelImportCommit.
  ///
  /// In en, this message translates to:
  /// **'Import valid file'**
  String get excelImportCommit;

  /// No description provided for @excelImportRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry upload'**
  String get excelImportRetry;

  /// No description provided for @excelImportPreviewFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not preview this workbook.'**
  String get excelImportPreviewFailed;

  /// No description provided for @excelImportCommitFailed.
  ///
  /// In en, this message translates to:
  /// **'Import failed. Correct the reported rows and retry.'**
  String get excelImportCommitFailed;

  /// No description provided for @excelImportNoFile.
  ///
  /// In en, this message translates to:
  /// **'Choose an XLSX workbook first.'**
  String get excelImportNoFile;

  /// No description provided for @excelImportInvalidRows.
  ///
  /// In en, this message translates to:
  /// **'Fix all reported rows before importing.'**
  String get excelImportInvalidRows;

  /// No description provided for @excelImportSuccess.
  ///
  /// In en, this message translates to:
  /// **'Products and branch prices imported.'**
  String get excelImportSuccess;

  /// No description provided for @excelImportRows.
  ///
  /// In en, this message translates to:
  /// **'Rows'**
  String get excelImportRows;

  /// No description provided for @excelImportValidRows.
  ///
  /// In en, this message translates to:
  /// **'Valid rows'**
  String get excelImportValidRows;

  /// No description provided for @excelImportRow.
  ///
  /// In en, this message translates to:
  /// **'Row'**
  String get excelImportRow;

  /// No description provided for @excelImportField.
  ///
  /// In en, this message translates to:
  /// **'Field'**
  String get excelImportField;

  /// No description provided for @excelImportError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get excelImportError;

  /// No description provided for @excelImportFileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The workbook must be 5 MiB or smaller.'**
  String get excelImportFileTooLarge;

  /// No description provided for @excelImportRequired.
  ///
  /// In en, this message translates to:
  /// **'This workbook field is required.'**
  String get excelImportRequired;

  /// No description provided for @excelImportNoPermission.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to import catalog data.'**
  String get excelImportNoPermission;

  /// No description provided for @customerCatalogTitle.
  ///
  /// In en, this message translates to:
  /// **'Stores and catalog'**
  String get customerCatalogTitle;

  /// No description provided for @customerSelectStore.
  ///
  /// In en, this message translates to:
  /// **'Choose a store'**
  String get customerSelectStore;

  /// No description provided for @customerSelectBranch.
  ///
  /// In en, this message translates to:
  /// **'Choose a branch'**
  String get customerSelectBranch;

  /// No description provided for @customerStoresLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load stores.'**
  String get customerStoresLoadFailed;

  /// No description provided for @customerStoresEmpty.
  ///
  /// In en, this message translates to:
  /// **'No stores are available.'**
  String get customerStoresEmpty;

  /// No description provided for @customerBranchesLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load branches.'**
  String get customerBranchesLoadFailed;

  /// No description provided for @customerBranchesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No visible branches are available.'**
  String get customerBranchesEmpty;

  /// No description provided for @customerProductsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load this branch catalog.'**
  String get customerProductsLoadFailed;

  /// No description provided for @customerProductsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No available products in this branch.'**
  String get customerProductsEmpty;

  /// No description provided for @customerAvailable.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get customerAvailable;

  /// No description provided for @customerProductImage.
  ///
  /// In en, this message translates to:
  /// **'Product image'**
  String get customerProductImage;

  /// No description provided for @customerNoImage.
  ///
  /// In en, this message translates to:
  /// **'No image'**
  String get customerNoImage;

  /// No description provided for @customerUsdCurrency.
  ///
  /// In en, this message translates to:
  /// **'USD'**
  String get customerUsdCurrency;

  /// No description provided for @customerLbpCurrency.
  ///
  /// In en, this message translates to:
  /// **'LBP'**
  String get customerLbpCurrency;

  /// No description provided for @customerOriginalPrice.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get customerOriginalPrice;

  /// No description provided for @customerDiscountedPrice.
  ///
  /// In en, this message translates to:
  /// **'Current'**
  String get customerDiscountedPrice;

  /// No description provided for @pricingAdminTitle.
  ///
  /// In en, this message translates to:
  /// **'Pricing administration'**
  String get pricingAdminTitle;

  /// No description provided for @pricingFxTab.
  ///
  /// In en, this message translates to:
  /// **'FX'**
  String get pricingFxTab;

  /// No description provided for @pricingFeesTab.
  ///
  /// In en, this message translates to:
  /// **'Fees'**
  String get pricingFeesTab;

  /// No description provided for @pricingAgreementsTab.
  ///
  /// In en, this message translates to:
  /// **'Merchant agreements'**
  String get pricingAgreementsTab;

  /// No description provided for @pricingSubscriptionsTab.
  ///
  /// In en, this message translates to:
  /// **'Subscriptions'**
  String get pricingSubscriptionsTab;

  /// No description provided for @pricingVersionsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No versions.'**
  String get pricingVersionsEmpty;

  /// No description provided for @pricingLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load pricing data.'**
  String get pricingLoadFailed;

  /// No description provided for @pricingRequestApproval.
  ///
  /// In en, this message translates to:
  /// **'Request approval'**
  String get pricingRequestApproval;

  /// No description provided for @pricingApprovalRequested.
  ///
  /// In en, this message translates to:
  /// **'Approval requested.'**
  String get pricingApprovalRequested;

  /// No description provided for @pricingFormTitle.
  ///
  /// In en, this message translates to:
  /// **'Create explicit draft'**
  String get pricingFormTitle;

  /// No description provided for @pricingSaveDraft.
  ///
  /// In en, this message translates to:
  /// **'Save draft'**
  String get pricingSaveDraft;

  /// No description provided for @pricingCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get pricingCancel;

  /// No description provided for @pricingSourceCurrency.
  ///
  /// In en, this message translates to:
  /// **'Source currency'**
  String get pricingSourceCurrency;

  /// No description provided for @pricingTargetCurrency.
  ///
  /// In en, this message translates to:
  /// **'Target currency'**
  String get pricingTargetCurrency;

  /// No description provided for @pricingRateNumerator.
  ///
  /// In en, this message translates to:
  /// **'Rate numerator'**
  String get pricingRateNumerator;

  /// No description provided for @pricingRateDenominator.
  ///
  /// In en, this message translates to:
  /// **'Rate denominator'**
  String get pricingRateDenominator;

  /// No description provided for @pricingMarginNumerator.
  ///
  /// In en, this message translates to:
  /// **'Margin numerator'**
  String get pricingMarginNumerator;

  /// No description provided for @pricingMarginDenominator.
  ///
  /// In en, this message translates to:
  /// **'Margin denominator'**
  String get pricingMarginDenominator;

  /// No description provided for @pricingRoundingMode.
  ///
  /// In en, this message translates to:
  /// **'Rounding mode'**
  String get pricingRoundingMode;

  /// No description provided for @pricingEffectiveFrom.
  ///
  /// In en, this message translates to:
  /// **'Effective from (UTC)'**
  String get pricingEffectiveFrom;

  /// No description provided for @pricingFxVersionId.
  ///
  /// In en, this message translates to:
  /// **'FX version ID'**
  String get pricingFxVersionId;

  /// No description provided for @pricingCurrency.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get pricingCurrency;

  /// No description provided for @pricingRegionKey.
  ///
  /// In en, this message translates to:
  /// **'Region key'**
  String get pricingRegionKey;

  /// No description provided for @pricingAggregationPolicy.
  ///
  /// In en, this message translates to:
  /// **'Aggregation policy'**
  String get pricingAggregationPolicy;

  /// No description provided for @pricingRulesJson.
  ///
  /// In en, this message translates to:
  /// **'Explicit rules JSON'**
  String get pricingRulesJson;

  /// No description provided for @pricingPayloadJson.
  ///
  /// In en, this message translates to:
  /// **'Explicit terms JSON'**
  String get pricingPayloadJson;

  /// No description provided for @pricingCreateAgreement.
  ///
  /// In en, this message translates to:
  /// **'Create agreement draft'**
  String get pricingCreateAgreement;

  /// No description provided for @pricingCreateSubscription.
  ///
  /// In en, this message translates to:
  /// **'Create subscription draft'**
  String get pricingCreateSubscription;

  /// No description provided for @pricingStoreId.
  ///
  /// In en, this message translates to:
  /// **'Store ID'**
  String get pricingStoreId;

  /// No description provided for @pricingBranchId.
  ///
  /// In en, this message translates to:
  /// **'Branch ID'**
  String get pricingBranchId;

  /// No description provided for @pricingScope.
  ///
  /// In en, this message translates to:
  /// **'Scope'**
  String get pricingScope;

  /// No description provided for @pricingKind.
  ///
  /// In en, this message translates to:
  /// **'Kind'**
  String get pricingKind;

  /// No description provided for @pricingAmountNumerator.
  ///
  /// In en, this message translates to:
  /// **'Amount numerator'**
  String get pricingAmountNumerator;

  /// No description provided for @pricingAmountDenominator.
  ///
  /// In en, this message translates to:
  /// **'Amount denominator'**
  String get pricingAmountDenominator;

  /// No description provided for @pricingPriority.
  ///
  /// In en, this message translates to:
  /// **'Priority'**
  String get pricingPriority;

  /// No description provided for @pricingSelectionPolicy.
  ///
  /// In en, this message translates to:
  /// **'Selection policy'**
  String get pricingSelectionPolicy;

  /// No description provided for @pricingInvoiceBasisKey.
  ///
  /// In en, this message translates to:
  /// **'Invoice basis key'**
  String get pricingInvoiceBasisKey;

  /// No description provided for @pricingIncludeStart.
  ///
  /// In en, this message translates to:
  /// **'Include start'**
  String get pricingIncludeStart;

  /// No description provided for @pricingEffectiveUntil.
  ///
  /// In en, this message translates to:
  /// **'Effective until (UTC)'**
  String get pricingEffectiveUntil;

  /// No description provided for @pricingIncludeEnd.
  ///
  /// In en, this message translates to:
  /// **'Include end'**
  String get pricingIncludeEnd;

  /// No description provided for @pricingSubscriptionStatus.
  ///
  /// In en, this message translates to:
  /// **'Subscription status'**
  String get pricingSubscriptionStatus;

  /// No description provided for @pricingFeeMinor.
  ///
  /// In en, this message translates to:
  /// **'Fee amount in minor units'**
  String get pricingFeeMinor;

  /// No description provided for @pricingFeeCurrency.
  ///
  /// In en, this message translates to:
  /// **'Fee currency'**
  String get pricingFeeCurrency;

  /// No description provided for @pricingSubscriptionStoreId.
  ///
  /// In en, this message translates to:
  /// **'Subscription store ID'**
  String get pricingSubscriptionStoreId;

  /// No description provided for @pricingDraft.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get pricingDraft;

  /// No description provided for @pricingPending.
  ///
  /// In en, this message translates to:
  /// **'Pending approval'**
  String get pricingPending;

  /// No description provided for @pricingApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get pricingApproved;

  /// No description provided for @pricingRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get pricingRejected;

  /// No description provided for @pricingVersionReference.
  ///
  /// In en, this message translates to:
  /// **'Version reference'**
  String get pricingVersionReference;

  /// No description provided for @pricingCreateFxDraft.
  ///
  /// In en, this message translates to:
  /// **'Create FX draft'**
  String get pricingCreateFxDraft;

  /// No description provided for @pricingCreateFeeDraft.
  ///
  /// In en, this message translates to:
  /// **'Create fee draft'**
  String get pricingCreateFeeDraft;

  /// No description provided for @pricingIsoDateHint.
  ///
  /// In en, this message translates to:
  /// **'Use an explicit ISO 8601 UTC date.'**
  String get pricingIsoDateHint;

  /// No description provided for @pricingFeeRulesHelper.
  ///
  /// In en, this message translates to:
  /// **'Enter explicit fee rules; no defaults are inferred.'**
  String get pricingFeeRulesHelper;

  /// No description provided for @pricingLoadVersions.
  ///
  /// In en, this message translates to:
  /// **'Load versions'**
  String get pricingLoadVersions;

  /// No description provided for @customerAddressesTitle.
  ///
  /// In en, this message translates to:
  /// **'My delivery addresses'**
  String get customerAddressesTitle;

  /// No description provided for @customerAddressesNavigation.
  ///
  /// In en, this message translates to:
  /// **'Addresses'**
  String get customerAddressesNavigation;

  /// No description provided for @customerAddressesEmpty.
  ///
  /// In en, this message translates to:
  /// **'You have no saved addresses.'**
  String get customerAddressesEmpty;

  /// No description provided for @customerAddressAdd.
  ///
  /// In en, this message translates to:
  /// **'Add address'**
  String get customerAddressAdd;

  /// No description provided for @customerAddressEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit address'**
  String get customerAddressEdit;

  /// No description provided for @customerAddressDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete address'**
  String get customerAddressDelete;

  /// No description provided for @customerAddressSelect.
  ///
  /// In en, this message translates to:
  /// **'Choose this address'**
  String get customerAddressSelect;

  /// No description provided for @customerAddressSelected.
  ///
  /// In en, this message translates to:
  /// **'Selected for this session'**
  String get customerAddressSelected;

  /// No description provided for @customerAddressLabel.
  ///
  /// In en, this message translates to:
  /// **'Address label'**
  String get customerAddressLabel;

  /// No description provided for @customerAddressText.
  ///
  /// In en, this message translates to:
  /// **'Delivery address details'**
  String get customerAddressText;

  /// No description provided for @customerAddressLatitude.
  ///
  /// In en, this message translates to:
  /// **'Latitude (optional)'**
  String get customerAddressLatitude;

  /// No description provided for @customerAddressLongitude.
  ///
  /// In en, this message translates to:
  /// **'Longitude (optional)'**
  String get customerAddressLongitude;

  /// No description provided for @customerAddressHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get customerAddressHome;

  /// No description provided for @customerAddressWork.
  ///
  /// In en, this message translates to:
  /// **'Work'**
  String get customerAddressWork;

  /// No description provided for @customerAddressOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get customerAddressOther;

  /// No description provided for @customerAddressUseDevice.
  ///
  /// In en, this message translates to:
  /// **'Use device location'**
  String get customerAddressUseDevice;

  /// No description provided for @customerAddressDeviceLocated.
  ///
  /// In en, this message translates to:
  /// **'Device coordinates added. Enter the address details before saving.'**
  String get customerAddressDeviceLocated;

  /// No description provided for @customerAddressPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Location permission was denied. You can still enter the address manually.'**
  String get customerAddressPermissionDenied;

  /// No description provided for @customerAddressPermissionDeniedForever.
  ///
  /// In en, this message translates to:
  /// **'Location permission is blocked in device settings. You can still enter the address manually.'**
  String get customerAddressPermissionDeniedForever;

  /// No description provided for @customerAddressServiceDisabled.
  ///
  /// In en, this message translates to:
  /// **'Device location is turned off. You can still enter the address manually.'**
  String get customerAddressServiceDisabled;

  /// No description provided for @customerAddressLocationUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Device location is unavailable. You can still enter the address manually.'**
  String get customerAddressLocationUnavailable;

  /// No description provided for @customerAddressFetchingLocation.
  ///
  /// In en, this message translates to:
  /// **'Getting device location…'**
  String get customerAddressFetchingLocation;

  /// No description provided for @customerAddressSave.
  ///
  /// In en, this message translates to:
  /// **'Save address'**
  String get customerAddressSave;

  /// No description provided for @customerAddressCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get customerAddressCancel;

  /// No description provided for @customerAddressLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load addresses. Try again.'**
  String get customerAddressLoadFailed;

  /// No description provided for @customerAddressSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save this address. Try again.'**
  String get customerAddressSaveFailed;

  /// No description provided for @customerAddressDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete this address. Try again.'**
  String get customerAddressDeleteFailed;

  /// No description provided for @customerAddressDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this saved address?'**
  String get customerAddressDeleteConfirm;

  /// No description provided for @customerAddressSaved.
  ///
  /// In en, this message translates to:
  /// **'Address saved.'**
  String get customerAddressSaved;

  /// No description provided for @customerAddressDeleted.
  ///
  /// In en, this message translates to:
  /// **'Address deleted.'**
  String get customerAddressDeleted;

  /// No description provided for @customerAddressInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a label and address. Coordinates must be valid and provided together.'**
  String get customerAddressInvalid;

  /// No description provided for @customerAddressLocationSourceDevice.
  ///
  /// In en, this message translates to:
  /// **'Device location'**
  String get customerAddressLocationSourceDevice;

  /// No description provided for @customerAddressLocationSourceManual.
  ///
  /// In en, this message translates to:
  /// **'Manual location'**
  String get customerAddressLocationSourceManual;

  /// No description provided for @customerAddressDeliveryRegion.
  ///
  /// In en, this message translates to:
  /// **'Delivery region'**
  String get customerAddressDeliveryRegion;

  /// No description provided for @customerAddressChooseRegion.
  ///
  /// In en, this message translates to:
  /// **'Choose a delivery region'**
  String get customerAddressChooseRegion;

  /// No description provided for @customerAddressRegionsFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load delivery regions. Try again.'**
  String get customerAddressRegionsFailed;

  /// No description provided for @customerAddressRegionRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose an available delivery region before saving.'**
  String get customerAddressRegionRequired;

  /// No description provided for @customerAddressRegion.
  ///
  /// In en, this message translates to:
  /// **'Region'**
  String get customerAddressRegion;

  /// No description provided for @customerNearbyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nearby stores and branches'**
  String get customerNearbyTitle;

  /// No description provided for @customerNearbyAddressesFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load your saved addresses. Try again.'**
  String get customerNearbyAddressesFailed;

  /// No description provided for @customerNearbyNoAddresses.
  ///
  /// In en, this message translates to:
  /// **'Add a delivery address before looking for nearby branches.'**
  String get customerNearbyNoAddresses;

  /// No description provided for @customerNearbyChooseAddress.
  ///
  /// In en, this message translates to:
  /// **'Choose a delivery address'**
  String get customerNearbyChooseAddress;

  /// No description provided for @customerNearbyAddressRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose one of your saved addresses to load eligible branches.'**
  String get customerNearbyAddressRequired;

  /// No description provided for @customerNearbyBranchesFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load branches for this address. Try again.'**
  String get customerNearbyBranchesFailed;

  /// No description provided for @customerNearbyBranchesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No open, visible branches serve this address.'**
  String get customerNearbyBranchesEmpty;

  /// No description provided for @customerNearbyStraightLineDistance.
  ///
  /// In en, this message translates to:
  /// **'Approximate straight-line distance'**
  String get customerNearbyStraightLineDistance;

  /// No description provided for @customerNearbyChooseBranch.
  ///
  /// In en, this message translates to:
  /// **'Choose branch'**
  String get customerNearbyChooseBranch;

  /// No description provided for @customerNearbyBranchSelected.
  ///
  /// In en, this message translates to:
  /// **'Branch selected'**
  String get customerNearbyBranchSelected;

  /// No description provided for @customerNearbyClosestApproximateBranch.
  ///
  /// In en, this message translates to:
  /// **'Closest by approximate straight-line distance'**
  String get customerNearbyClosestApproximateBranch;

  /// No description provided for @customerSearchTitle.
  ///
  /// In en, this message translates to:
  /// **'Search and compare'**
  String get customerSearchTitle;

  /// No description provided for @customerSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Product name or barcode'**
  String get customerSearchHint;

  /// No description provided for @customerSearchAction.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get customerSearchAction;

  /// No description provided for @customerSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No matching products were found.'**
  String get customerSearchEmpty;

  /// No description provided for @customerSearchFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not search products. Try again.'**
  String get customerSearchFailed;

  /// No description provided for @customerCompareSelected.
  ///
  /// In en, this message translates to:
  /// **'Compare selected products'**
  String get customerCompareSelected;

  /// No description provided for @customerComparisonTitle.
  ///
  /// In en, this message translates to:
  /// **'Price comparison by store and branch'**
  String get customerComparisonTitle;

  /// No description provided for @customerCompareFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not compare these products. Try again.'**
  String get customerCompareFailed;

  /// No description provided for @customerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get customerUnavailable;

  /// No description provided for @customerPriceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Price unavailable'**
  String get customerPriceUnavailable;

  /// No description provided for @customerFavoritesTitle.
  ///
  /// In en, this message translates to:
  /// **'Favorites and offers'**
  String get customerFavoritesTitle;

  /// No description provided for @customerFavoritesSection.
  ///
  /// In en, this message translates to:
  /// **'My favorites'**
  String get customerFavoritesSection;

  /// No description provided for @customerFavoritesEmpty.
  ///
  /// In en, this message translates to:
  /// **'You have no favorites yet.'**
  String get customerFavoritesEmpty;

  /// No description provided for @customerFavoritesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Favorites are unavailable. Try again.'**
  String get customerFavoritesUnavailable;

  /// No description provided for @customerFavoriteStore.
  ///
  /// In en, this message translates to:
  /// **'Store'**
  String get customerFavoriteStore;

  /// No description provided for @customerFavoriteProduct.
  ///
  /// In en, this message translates to:
  /// **'Product'**
  String get customerFavoriteProduct;

  /// No description provided for @customerFavoriteAdd.
  ///
  /// In en, this message translates to:
  /// **'Add to favorites'**
  String get customerFavoriteAdd;

  /// No description provided for @customerFavoriteRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from favorites'**
  String get customerFavoriteRemove;

  /// No description provided for @customerAddFavoriteStore.
  ///
  /// In en, this message translates to:
  /// **'Favorite a visible store'**
  String get customerAddFavoriteStore;

  /// No description provided for @customerAddFavoriteProduct.
  ///
  /// In en, this message translates to:
  /// **'Favorite a visible product'**
  String get customerAddFavoriteProduct;

  /// No description provided for @customerOffersTitle.
  ///
  /// In en, this message translates to:
  /// **'Offers'**
  String get customerOffersTitle;

  /// No description provided for @customerOffersUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Customer offer eligibility is currently unavailable. No offers are shown.'**
  String get customerOffersUnavailable;

  /// No description provided for @customerOffersSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Offers are not applied here. Cart conditions are checked when the cart is priced.'**
  String get customerOffersSubtitle;

  /// No description provided for @customerOffersAddressLabel.
  ///
  /// In en, this message translates to:
  /// **'Choose a saved delivery address'**
  String get customerOffersAddressLabel;

  /// No description provided for @customerOffersNoAddress.
  ///
  /// In en, this message translates to:
  /// **'Save a delivery address to view offers for its delivery area.'**
  String get customerOffersNoAddress;

  /// No description provided for @customerOffersEmpty.
  ///
  /// In en, this message translates to:
  /// **'No eligible offers are available for this address right now.'**
  String get customerOffersEmpty;

  /// No description provided for @customerOfferAvailable.
  ///
  /// In en, this message translates to:
  /// **'Available for this delivery area'**
  String get customerOfferAvailable;

  /// No description provided for @customerOfferCheckAtQuote.
  ///
  /// In en, this message translates to:
  /// **'Cart conditions must be checked when pricing the cart; a discount is not guaranteed.'**
  String get customerOfferCheckAtQuote;

  /// No description provided for @customerOfferMinimumOrderCondition.
  ///
  /// In en, this message translates to:
  /// **'Cart subtotal must reach {amount} {currency}.'**
  String customerOfferMinimumOrderCondition(Object amount, Object currency);

  /// No description provided for @customerOfferBuyXGetYCondition.
  ///
  /// In en, this message translates to:
  /// **'Buy {buyQuantity}, get {getQuantity} additional item(s), subject to quote confirmation.'**
  String customerOfferBuyXGetYCondition(Object buyQuantity, Object getQuantity);

  /// No description provided for @customerOfferFreeDeliveryCondition.
  ///
  /// In en, this message translates to:
  /// **'Free delivery is subject to quote confirmation.'**
  String get customerOfferFreeDeliveryCondition;

  /// No description provided for @customerOfferDiscountedDeliveryCondition.
  ///
  /// In en, this message translates to:
  /// **'A delivery discount is subject to quote confirmation.'**
  String get customerOfferDiscountedDeliveryCondition;

  /// No description provided for @customerOfferPercentageBenefit.
  ///
  /// In en, this message translates to:
  /// **'Potential {percent}% discount, subject to quote confirmation.'**
  String customerOfferPercentageBenefit(Object percent);

  /// No description provided for @customerOfferFixedBenefit.
  ///
  /// In en, this message translates to:
  /// **'Potential fixed discount of {amount} {currency}, subject to quote confirmation.'**
  String customerOfferFixedBenefit(Object amount, Object currency);

  /// No description provided for @customerOfferBuyXGetYFreeBenefit.
  ///
  /// In en, this message translates to:
  /// **'Buy {buyQuantity} of {buyProduct}; get {getQuantity} additional {getProduct}, subject to quote confirmation.'**
  String customerOfferBuyXGetYFreeBenefit(
    Object buyProduct,
    Object buyQuantity,
    Object getProduct,
    Object getQuantity,
  );

  /// No description provided for @customerOfferBuyXGetYPercentageBenefit.
  ///
  /// In en, this message translates to:
  /// **'Buy {buyQuantity} of {buyProduct} to qualify for {getQuantity} additional {getProduct} with a potential {percent}% benefit.'**
  String customerOfferBuyXGetYPercentageBenefit(
    Object buyProduct,
    Object buyQuantity,
    Object getProduct,
    Object getQuantity,
    Object percent,
  );

  /// No description provided for @customerOfferBuyXGetYFixedBenefit.
  ///
  /// In en, this message translates to:
  /// **'Buy {buyQuantity} of {buyProduct} to qualify for {getQuantity} additional {getProduct} with a potential benefit of {amount} {currency} per item.'**
  String customerOfferBuyXGetYFixedBenefit(
    Object amount,
    Object buyProduct,
    Object buyQuantity,
    Object currency,
    Object getProduct,
    Object getQuantity,
  );

  /// No description provided for @customerOfferFreeDeliveryBenefit.
  ///
  /// In en, this message translates to:
  /// **'Free delivery may apply after quote confirmation.'**
  String get customerOfferFreeDeliveryBenefit;

  /// No description provided for @customerOfferDeliveryPercentageBenefit.
  ///
  /// In en, this message translates to:
  /// **'Potential {percent}% delivery discount, subject to quote confirmation.'**
  String customerOfferDeliveryPercentageBenefit(Object percent);

  /// No description provided for @customerOfferDeliveryFixedBenefit.
  ///
  /// In en, this message translates to:
  /// **'Potential delivery discount of {amount} {currency}, subject to quote confirmation.'**
  String customerOfferDeliveryFixedBenefit(Object amount, Object currency);

  /// No description provided for @customerOfferTargetProduct.
  ///
  /// In en, this message translates to:
  /// **'Product: {name}'**
  String customerOfferTargetProduct(Object name);

  /// No description provided for @customerOfferTargetStore.
  ///
  /// In en, this message translates to:
  /// **'Store: {name}'**
  String customerOfferTargetStore(Object name);

  /// No description provided for @customerOfferTargetBranch.
  ///
  /// In en, this message translates to:
  /// **'Branch: {name}'**
  String customerOfferTargetBranch(Object name);

  /// No description provided for @customerOfferTargetAddress.
  ///
  /// In en, this message translates to:
  /// **'Location: {address}'**
  String customerOfferTargetAddress(Object address);

  /// No description provided for @customerOfferFixedPerCart.
  ///
  /// In en, this message translates to:
  /// **'Fixed benefit is counted once per cart.'**
  String get customerOfferFixedPerCart;

  /// No description provided for @customerOfferFixedPerEligibleUnit.
  ///
  /// In en, this message translates to:
  /// **'Fixed benefit is counted per eligible unit.'**
  String get customerOfferFixedPerEligibleUnit;

  /// No description provided for @checkoutSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Checkout settings'**
  String get checkoutSettingsTitle;

  /// No description provided for @checkoutSettingsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load checkout settings.'**
  String get checkoutSettingsLoadFailed;

  /// No description provided for @checkoutSettingsConfirmationUnavailable.
  ///
  /// In en, this message translates to:
  /// **'These settings expose customer choices only. Order confirmation remains unavailable until its order flow is implemented.'**
  String get checkoutSettingsConfirmationUnavailable;

  /// No description provided for @checkoutSettingsRevision.
  ///
  /// In en, this message translates to:
  /// **'Settings revision: {revision}'**
  String checkoutSettingsRevision(int revision);

  /// No description provided for @checkoutSettingsPayment.
  ///
  /// In en, this message translates to:
  /// **'Cash on delivery'**
  String get checkoutSettingsPayment;

  /// No description provided for @checkoutSettingsPaymentHelp.
  ///
  /// In en, this message translates to:
  /// **'Choose which currencies customers may select for cash on delivery. No payment is collected electronically.'**
  String get checkoutSettingsPaymentHelp;

  /// No description provided for @checkoutSettingsDelivery.
  ///
  /// In en, this message translates to:
  /// **'Delivery timing'**
  String get checkoutSettingsDelivery;

  /// No description provided for @checkoutSettingsDeliveryHelp.
  ///
  /// In en, this message translates to:
  /// **'Immediate and scheduled delivery are independent options. Disabled or incomplete options stay unavailable.'**
  String get checkoutSettingsDeliveryHelp;

  /// No description provided for @checkoutSettingsImmediate.
  ///
  /// In en, this message translates to:
  /// **'Allow immediate delivery'**
  String get checkoutSettingsImmediate;

  /// No description provided for @checkoutSettingsScheduled.
  ///
  /// In en, this message translates to:
  /// **'Allow scheduled delivery'**
  String get checkoutSettingsScheduled;

  /// No description provided for @checkoutSettingsTimezone.
  ///
  /// In en, this message translates to:
  /// **'Timezone: Asia/Beirut'**
  String get checkoutSettingsTimezone;

  /// No description provided for @checkoutSettingsWindows.
  ///
  /// In en, this message translates to:
  /// **'Available local time windows'**
  String get checkoutSettingsWindows;

  /// No description provided for @checkoutSettingsWindowHelp.
  ///
  /// In en, this message translates to:
  /// **'Use 24-hour HH:mm times. Add every window customers may choose.'**
  String get checkoutSettingsWindowHelp;

  /// No description provided for @checkoutSettingsAddWindow.
  ///
  /// In en, this message translates to:
  /// **'Add time window'**
  String get checkoutSettingsAddWindow;

  /// No description provided for @checkoutSettingsMinimumLead.
  ///
  /// In en, this message translates to:
  /// **'Minimum advance notice'**
  String get checkoutSettingsMinimumLead;

  /// No description provided for @checkoutSettingsMinutes.
  ///
  /// In en, this message translates to:
  /// **'Minutes'**
  String get checkoutSettingsMinutes;

  /// No description provided for @checkoutSettingsMaximumDays.
  ///
  /// In en, this message translates to:
  /// **'Maximum booking horizon'**
  String get checkoutSettingsMaximumDays;

  /// No description provided for @checkoutSettingsDays.
  ///
  /// In en, this message translates to:
  /// **'Days ahead'**
  String get checkoutSettingsDays;

  /// No description provided for @checkoutSettingsWeekday.
  ///
  /// In en, this message translates to:
  /// **'Weekday'**
  String get checkoutSettingsWeekday;

  /// No description provided for @checkoutSettingsStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get checkoutSettingsStart;

  /// No description provided for @checkoutSettingsEnd.
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get checkoutSettingsEnd;

  /// No description provided for @checkoutSettingsRemoveWindow.
  ///
  /// In en, this message translates to:
  /// **'Remove window'**
  String get checkoutSettingsRemoveWindow;

  /// No description provided for @checkoutSettingsUnknownPrice.
  ///
  /// In en, this message translates to:
  /// **'Custom items without a price'**
  String get checkoutSettingsUnknownPrice;

  /// No description provided for @checkoutSettingsUnknownPriceHelp.
  ///
  /// In en, this message translates to:
  /// **'A custom item is never treated as zero. Confirmation remains blocked until its price is trusted and the customer approves the final quote.'**
  String get checkoutSettingsUnknownPriceHelp;

  /// No description provided for @checkoutSettingsBlockConfirmation.
  ///
  /// In en, this message translates to:
  /// **'Block confirmation until a trusted price is available'**
  String get checkoutSettingsBlockConfirmation;

  /// No description provided for @checkoutSettingsPendingPricing.
  ///
  /// In en, this message translates to:
  /// **'Allow a pending price request'**
  String get checkoutSettingsPendingPricing;

  /// No description provided for @checkoutSettingsPendingPricingHelp.
  ///
  /// In en, this message translates to:
  /// **'A scoped staff member must set a trusted price; the customer must review and approve the complete updated quote before confirmation.'**
  String get checkoutSettingsPendingPricingHelp;

  /// No description provided for @checkoutSettingsSave.
  ///
  /// In en, this message translates to:
  /// **'Save settings'**
  String get checkoutSettingsSave;

  /// No description provided for @checkoutSettingsSaved.
  ///
  /// In en, this message translates to:
  /// **'Settings saved.'**
  String get checkoutSettingsSaved;

  /// No description provided for @checkoutSettingsInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter valid windows, a minimum lead time, and a booking horizon before enabling scheduled delivery.'**
  String get checkoutSettingsInvalid;

  /// No description provided for @checkoutSettingsChanged.
  ///
  /// In en, this message translates to:
  /// **'Settings changed elsewhere. Reload before saving again.'**
  String get checkoutSettingsChanged;

  /// No description provided for @checkoutSettingsSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save checkout settings.'**
  String get checkoutSettingsSaveFailed;

  /// No description provided for @checkoutSettingsMonday.
  ///
  /// In en, this message translates to:
  /// **'Monday'**
  String get checkoutSettingsMonday;

  /// No description provided for @checkoutSettingsTuesday.
  ///
  /// In en, this message translates to:
  /// **'Tuesday'**
  String get checkoutSettingsTuesday;

  /// No description provided for @checkoutSettingsWednesday.
  ///
  /// In en, this message translates to:
  /// **'Wednesday'**
  String get checkoutSettingsWednesday;

  /// No description provided for @checkoutSettingsThursday.
  ///
  /// In en, this message translates to:
  /// **'Thursday'**
  String get checkoutSettingsThursday;

  /// No description provided for @checkoutSettingsFriday.
  ///
  /// In en, this message translates to:
  /// **'Friday'**
  String get checkoutSettingsFriday;

  /// No description provided for @checkoutSettingsSaturday.
  ///
  /// In en, this message translates to:
  /// **'Saturday'**
  String get checkoutSettingsSaturday;

  /// No description provided for @checkoutSettingsSunday.
  ///
  /// In en, this message translates to:
  /// **'Sunday'**
  String get checkoutSettingsSunday;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
