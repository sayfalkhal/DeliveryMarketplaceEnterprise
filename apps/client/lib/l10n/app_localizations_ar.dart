// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get appTitle => 'سوق التوصيل';

  @override
  String get authTitle => 'تسجيل الدخول';

  @override
  String get authCustomer => 'عميل';

  @override
  String get authEmployee => 'موظف';

  @override
  String get authPhoneNumber => 'رقم الهاتف';

  @override
  String get authVerificationCode => 'رمز التحقق';

  @override
  String get authUsername => 'اسم المستخدم';

  @override
  String get authPassword => 'كلمة المرور';

  @override
  String get authSendCode => 'إرسال الرمز';

  @override
  String get authVerify => 'تحقق وسجّل الدخول';

  @override
  String get authUseAnotherNumber => 'استخدم رقماً آخر';

  @override
  String get authEmployeeSignIn => 'تسجيل دخول الموظف';

  @override
  String get authOtpChallengeReady => 'أدخل رمز التحقق عند استلامه.';

  @override
  String get authEnterPhone => 'أدخل رقم هاتف صالحاً.';

  @override
  String get authEnterCode => 'أدخل رمز التحقق.';

  @override
  String get authEnterEmployeeCredentials => 'أدخل اسم المستخدم وكلمة المرور.';

  @override
  String get authSignInFailed =>
      'تعذر تسجيل الدخول. تحقق من البيانات وحاول مجدداً.';

  @override
  String get authInvalidResponse => 'أعاد الخادم استجابة غير صالحة.';

  @override
  String get authServiceUnavailable => 'الخدمة غير متاحة. حاول مجدداً.';

  @override
  String get sessionTitle => 'الجلسات';

  @override
  String get sessionCurrentDevice => 'هذا الجهاز';

  @override
  String get sessionStartedAt => 'بدأت';

  @override
  String get sessionExpiresAt => 'تنتهي';

  @override
  String get sessionRevoke => 'إنهاء هذه الجلسة';

  @override
  String get sessionLogOut => 'تسجيل الخروج';

  @override
  String get sessionEmpty => 'لا توجد جلسات.';

  @override
  String get sessionRevoked => 'تم إنهاء الجلسة.';

  @override
  String get sessionLoadFailed => 'تعذر تحميل الجلسات. حاول مجدداً.';

  @override
  String get sessionRevoking => 'جارٍ إنهاء الجلسة…';
}
