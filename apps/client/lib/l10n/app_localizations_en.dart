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
}
