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

  @override
  String get adminAccountsTitle => 'الحسابات';

  @override
  String get adminAccountsLoadFailed =>
      'تعذر تحميل الحسابات. تحقق من صلاحياتك وحاول مجدداً.';

  @override
  String get adminAccountsEmpty => 'لم يتم العثور على حسابات.';

  @override
  String get adminAccountId => 'الحساب';

  @override
  String get adminAccountStatus => 'الحالة';

  @override
  String get adminAccountRole => 'الدور';

  @override
  String get adminAssignRole => 'تعيين دور';

  @override
  String get adminRolePicker => 'اختر دوراً';

  @override
  String get adminAssign => 'تعيين';

  @override
  String get adminAssignmentFailed => 'تعذر تعيين هذا الدور.';

  @override
  String get adminAssignmentComplete => 'تم حفظ تعيين الدور.';

  @override
  String get adminNoDynamicRoles => 'لا توجد أدوار متاحة للتعيين.';

  @override
  String get adminPermissions => 'الصلاحيات';

  @override
  String get adminApprovalsTitle => 'الموافقات الحساسة';

  @override
  String get adminApprovalsEmpty => 'لا توجد موافقات معلقة.';

  @override
  String get adminApprovalsLoadFailed =>
      'تعذر تحميل الموافقات. تحقق من صلاحياتك وحاول مجدداً.';

  @override
  String get adminApprovalTarget => 'الهدف';

  @override
  String get adminApprovalRequester => 'طلبه الحساب';

  @override
  String get adminApprovalApprove => 'موافقة';

  @override
  String get adminApprovalReject => 'رفض';

  @override
  String get adminApprovalSaving => 'جارٍ الحفظ…';

  @override
  String get adminApprovalRecorded => 'تم تسجيل الموافقة.';

  @override
  String get adminApprovalRejected => 'تم رفض الطلب.';

  @override
  String get adminApprovalReviewFailed =>
      'تعذرت مراجعة الطلب. ربما تغير؛ حدّث الصفحة وحاول مجدداً.';

  @override
  String get adminSecurityTitle => 'مراجعة الأمان';

  @override
  String get adminSecurityLoadFailed =>
      'تعذر تحميل أحداث الأمان. تحقق من صلاحياتك وحاول مجدداً.';

  @override
  String get adminSecurityEmpty => 'لا توجد أحداث للمراجعة.';

  @override
  String get adminEventId => 'الحدث';

  @override
  String get adminSystemActor => 'النظام';

  @override
  String get adminAdministration => 'الإدارة';

  @override
  String get adminRefreshPermissions => 'تحديث الصلاحيات';

  @override
  String get adminApprovalsNav => 'الموافقات';

  @override
  String get adminSecurityNav => 'أحداث الأمان';

  @override
  String get adminSessionsNav => 'الجلسات';

  @override
  String get adminChooseArea => 'اختر قسماً إدارياً مصرحاً به.';

  @override
  String get adminNoAreas => 'لا توجد أقسام إدارية متاحة لهذا الحساب.';

  @override
  String get adminPermissionsLoadFailed => 'تعذر تحميل صلاحياتك الحالية.';

  @override
  String get adminRetry => 'إعادة المحاولة';

  @override
  String get adminRolePermissions => 'صلاحيات الدور';

  @override
  String get adminPermissionsUnavailable => 'تفاصيل الصلاحيات غير متاحة.';

  @override
  String get adminNoPermissions => 'لا توجد صلاحيات معينة.';

  @override
  String get adminRolesTitle => 'الأدوار';

  @override
  String get adminRolesLoadFailed => 'تعذر تحميل الأدوار.';

  @override
  String get adminRolesEmpty => 'لم يتم العثور على أدوار.';

  @override
  String get adminCreateRole => 'إنشاء دور';

  @override
  String get adminRoleKey => 'مفتاح الدور';

  @override
  String get adminDisplayName => 'الاسم الظاهر';

  @override
  String get adminRenameRole => 'إعادة تسمية الدور';

  @override
  String get adminSaveRole => 'حفظ الدور';

  @override
  String get adminRoleCreated => 'تم إنشاء الدور.';

  @override
  String get adminRoleUpdated => 'تم تحديث الدور.';

  @override
  String get adminRoleActionFailed => 'تعذر حفظ هذا الدور.';

  @override
  String get adminRoleGrants => 'صلاحيات الدور';

  @override
  String get adminSaveGrants => 'حفظ الصلاحيات';

  @override
  String get adminGrantsSaved => 'تم حفظ الصلاحيات.';

  @override
  String get adminRoleSystem => 'دور نظام';

  @override
  String get adminRoleDynamic => 'دور ديناميكي';

  @override
  String get adminNoGrantablePermissions => 'لا توجد صلاحيات متاحة للمنح.';

  @override
  String get adminSelectRole => 'اختر دوراً';

  @override
  String get adminRoleKeyRequired => 'أدخل مفتاح الدور.';

  @override
  String get adminAccountSearch => 'البحث في الحسابات';

  @override
  String get adminAccountSortBy => 'الترتيب حسب';

  @override
  String get adminAccountSortId => 'معرّف الحساب';

  @override
  String get adminAccountSortStatus => 'الحالة';

  @override
  String get adminAccountSortRole => 'الدور';

  @override
  String get adminAccountPreviousPage => 'الصفحة السابقة';

  @override
  String get adminAccountNextPage => 'الصفحة التالية';

  @override
  String adminAccountPage(Object page, Object total) {
    return 'الصفحة $page من $total';
  }

  @override
  String get adminAccountSortAscending => 'تصاعدي';

  @override
  String get adminAccountSortDescending => 'تنازلي';

  @override
  String get adminCreateStaffAccount => 'إنشاء حساب موظف';

  @override
  String get adminCreateAccount => 'إنشاء حساب';

  @override
  String get adminAccountCreated => 'تم إنشاء الحساب.';

  @override
  String get adminAccountCreateFailed => 'تعذر إنشاء هذا الحساب.';

  @override
  String get adminCredentialUsername => 'اسم المستخدم الجديد';

  @override
  String get adminRequestCredentialApproval =>
      'طلب الموافقة على تغيير بيانات الاعتماد';

  @override
  String get adminApprovalReference => 'مرجع الموافقة';

  @override
  String get adminApprovalPending => 'بانتظار المراجع.';

  @override
  String get adminApprovalApproved =>
      'تمت الموافقة. عيّن كلمة المرور مرة واحدة لتطبيق التغيير.';

  @override
  String get adminApprovalRejectedStatus => 'مرفوض.';

  @override
  String get adminApprovalConsumed => 'تم تعيين بيانات الاعتماد.';

  @override
  String get adminApprovalStatusUnavailable => 'تعذر تحميل حالة الموافقة.';

  @override
  String get adminCredentialRequestFailed => 'تعذر طلب الموافقة.';

  @override
  String get adminSetPassword => 'تعيين كلمة المرور';

  @override
  String get adminOneTimePassword => 'كلمة المرور الجديدة';

  @override
  String get adminCredentialsSaved => 'تم تحديث بيانات الاعتماد.';

  @override
  String get adminCredentialsSaveFailed =>
      'تعذر تعيين بيانات الاعتماد. ربما لم تعد الموافقة صالحة.';

  @override
  String get adminRequestCredentials => 'طلب تغيير بيانات الاعتماد';

  @override
  String get adminMyRequests => 'طلبات الموافقة الخاصة بي';

  @override
  String get adminTargetAccount => 'الحساب المستهدف';

  @override
  String adminAccountCreatedReference(Object accountId) {
    return 'تم إنشاء الحساب $accountId.';
  }

  @override
  String get storesTitle => 'المتاجر';

  @override
  String get storesLoadFailed => 'تعذر تحميل المتاجر.';

  @override
  String get storesEmpty => 'لا توجد متاجر.';

  @override
  String get storeCreate => 'إنشاء متجر';

  @override
  String get storeEdit => 'تعديل المتجر';

  @override
  String get storeDelete => 'حذف المتجر';

  @override
  String get storeNameArabic => 'الاسم بالعربية';

  @override
  String get storeNameEnglish => 'الاسم بالإنكليزية';

  @override
  String get storeCategories => 'التصنيفات';

  @override
  String get storeStatus => 'الحالة';

  @override
  String get storeStatusUnavailable => 'الحالة غير متاحة';

  @override
  String get storeVisibility => 'الظهور';

  @override
  String get storeVisible => 'ظاهر للزبائن';

  @override
  String get storeHidden => 'مخفي عن الزبائن';

  @override
  String get storeOpen => 'مفتوح';

  @override
  String get storeClosed => 'مغلق';

  @override
  String get storeSuspended => 'موقوف';

  @override
  String get storeSave => 'حفظ';

  @override
  String get storeCancel => 'إلغاء';

  @override
  String get storeSaved => 'تم حفظ المتجر.';

  @override
  String get storeDeleted => 'تم حذف المتجر.';

  @override
  String get storeSaveFailed => 'تعذر حفظ المتجر.';

  @override
  String get storeRequiredFields =>
      'أدخل اسمي المتجر واختر الحالة وخيار الظهور.';

  @override
  String get storeDeleteFailed => 'تعذر حذف المتجر.';

  @override
  String get storeCategoryTitle => 'تصنيفات المتاجر';

  @override
  String get storeCategoryCreate => 'إنشاء تصنيف';

  @override
  String get storeCategoryEdit => 'تعديل التصنيف';

  @override
  String get storeCategoryDelete => 'حذف التصنيف';

  @override
  String get storeCategoryDeleteFailed =>
      'تعذر حذف التصنيف. قد يكون مرتبطاً بمتجر.';

  @override
  String get storeCategoryNameArabic => 'اسم التصنيف بالعربية';

  @override
  String get storeCategoryNameEnglish => 'اسم التصنيف بالإنكليزية';

  @override
  String get storeCategorySaved => 'تم حفظ التصنيف.';

  @override
  String get storeCategorySaveFailed => 'تعذر حفظ التصنيف.';

  @override
  String get storeCategoryRequiredFields => 'أدخل اسمي التصنيف قبل الحفظ.';

  @override
  String get storeCategoryDeleted => 'تم حذف التصنيف.';

  @override
  String get storeCategoryEmpty => 'لا توجد تصنيفات.';

  @override
  String get storeCategoryLoadFailed => 'تعذر تحميل تصنيفات المتاجر.';

  @override
  String get branchesTitle => 'الفروع';

  @override
  String get storeLogo => 'شعار المتجر';

  @override
  String get storeCover => 'صورة الغلاف';

  @override
  String get storeMediaMissing => 'لم تُرفع صورة.';

  @override
  String get storeMediaUpload => 'رفع صورة';

  @override
  String get storeMediaReplace => 'استبدال الصورة';

  @override
  String get storeMediaDelete => 'حذف الصورة';

  @override
  String get storeMediaLoadFailed => 'تعذر تحميل الصورة.';

  @override
  String get storeMediaUploadFailed => 'تعذر رفع الصورة.';

  @override
  String get storeMediaDeleteFailed => 'تعذر حذف الصورة.';

  @override
  String get storeMediaUploading => 'جارٍ رفع الصورة…';

  @override
  String get storeMediaInvalidFile =>
      'اختر صورة PNG أو JPEG أو WebP ضمن حد الحجم المُعدّ.';

  @override
  String get storeMediaSaved => 'تم حفظ الصورة.';

  @override
  String get branchesStore => 'المتجر';

  @override
  String get branchesStoreRequired => 'اختر متجراً لإدارة فروعه.';

  @override
  String get branchesLoadFailed => 'تعذر تحميل الفروع.';

  @override
  String get branchesEmpty => 'لا توجد فروع لهذا المتجر.';

  @override
  String get branchesNoStores => 'لا توجد متاجر.';

  @override
  String get branchesCreate => 'إضافة فرع';

  @override
  String get branchesEdit => 'تعديل الفرع';

  @override
  String get branchesDelete => 'حذف الفرع';

  @override
  String get branchAddress => 'العنوان';

  @override
  String get branchLatitude => 'خط العرض';

  @override
  String get branchLongitude => 'خط الطول';

  @override
  String get branchPhone => 'الهاتف';

  @override
  String get branchOpeningHours => 'ساعات العمل';

  @override
  String get branchDeliveryZone => 'منطقة التوصيل';

  @override
  String get branchVisibility => 'الظهور';

  @override
  String get branchVisible => 'ظاهر للزبائن';

  @override
  String get branchHidden => 'مخفي عن الزبائن';

  @override
  String get branchSave => 'حفظ';

  @override
  String get branchCancel => 'إلغاء';

  @override
  String get branchSaved => 'تم حفظ الفرع.';

  @override
  String get branchDeleted => 'تم حذف الفرع.';

  @override
  String get branchSaveFailed => 'تعذر حفظ الفرع.';

  @override
  String get branchDeleteFailed => 'تعذر حذف الفرع.';

  @override
  String get branchRequiredFields =>
      'أدخل العنوان والهاتف وساعات العمل ومنطقة التوصيل، واختر الظهور.';

  @override
  String get branchInvalidCoordinates =>
      'أدخل قيمتي خط عرض وخط طول صحيحتين. الموقع مطلوب.';

  @override
  String get catalogTitle => 'كتالوج المنتجات';

  @override
  String get catalogCategories => 'الفئات';

  @override
  String get catalogProducts => 'المنتجات';

  @override
  String get catalogNameArabic => 'الاسم بالعربية';

  @override
  String get catalogNameEnglish => 'الاسم بالإنكليزية';

  @override
  String get catalogParentCategory => 'الفئة الرئيسية';

  @override
  String get catalogCreateCategory => 'إضافة فئة';

  @override
  String get catalogEditCategory => 'تعديل الفئة';

  @override
  String get catalogDeleteCategory => 'حذف الفئة';

  @override
  String get catalogCreateProduct => 'إضافة منتج';

  @override
  String get catalogEditProduct => 'تعديل المنتج';

  @override
  String get catalogDeleteProduct => 'حذف المنتج';

  @override
  String get catalogBarcode => 'الباركود';

  @override
  String get catalogInternalCode => 'الرمز الداخلي';

  @override
  String get catalogDescription => 'الوصف';

  @override
  String get catalogCategory => 'الفئة';

  @override
  String get catalogSubcategory => 'الفئة الفرعية';

  @override
  String get catalogWeightValue => 'الوزن';

  @override
  String get catalogWeightUnit => 'وحدة الوزن';

  @override
  String get catalogSizeValue => 'الحجم';

  @override
  String get catalogSizeUnit => 'وحدة الحجم';

  @override
  String get catalogLoadFailed => 'تعذر تحميل كتالوج المنتجات.';

  @override
  String get catalogSaveFailed => 'تعذر حفظ عنصر الكتالوج.';

  @override
  String get catalogDeleteFailed => 'تعذر حذف عنصر الكتالوج.';

  @override
  String get catalogEmpty => 'لا توجد عناصر في الكتالوج.';

  @override
  String get catalogRequired =>
      'أدخل الاسمين والباركود والرمز الداخلي، ثم اختر فئة.';

  @override
  String get catalogRetry => 'أعد المحاولة.';

  @override
  String get catalogVariants => 'خيارات المنتج';

  @override
  String get catalogVariantSize => 'الحجم';

  @override
  String get catalogVariantColor => 'اللون';

  @override
  String get catalogVariantFlavor => 'النكهة';

  @override
  String get catalogCreateVariant => 'إضافة خيار';

  @override
  String get catalogEditVariant => 'تعديل الخيار';

  @override
  String get catalogDeleteVariant => 'حذف الخيار';

  @override
  String get catalogVariantLoadFailed => 'تعذر تحميل خيارات المنتج.';

  @override
  String get catalogVariantSaveFailed => 'تعذر حفظ هذا الخيار.';

  @override
  String get catalogVariantDeleteFailed => 'تعذر حذف هذا الخيار.';

  @override
  String get catalogVariantEmpty => 'لم تتم إضافة خيارات.';

  @override
  String get catalogVariantRequired =>
      'أدخل اسم الخيار بالعربية والإنكليزية واختر نوعه.';

  @override
  String get catalogVariantConflict =>
      'يوجد خيار بالاسمين نفسيهما لهذا المنتج.';

  @override
  String get productMediaTitle => 'صور المنتج';

  @override
  String get productMediaUpload => 'إضافة صورة';

  @override
  String get productMediaDelete => 'إزالة الصورة';

  @override
  String get productMediaSetPrimary => 'تعيين كصورة رئيسية';

  @override
  String get productMediaMoveUp => 'تقديم الصورة';

  @override
  String get productMediaMoveDown => 'تأخير الصورة';

  @override
  String get productMediaVisible => 'ظاهر في الكتالوج';

  @override
  String get productMediaHidden => 'مخفي من الكتالوج';

  @override
  String get productMediaVisibilityFailed => 'تعذر تحديث ظهور المنتج.';

  @override
  String get productMediaEmpty => 'لم تتم إضافة صور للمنتج.';

  @override
  String get productMediaLoadFailed => 'تعذر تحميل صور المنتج.';

  @override
  String get productMediaSaveFailed => 'تعذر حفظ هذه الصورة.';

  @override
  String get productMediaDeleteFailed => 'تعذرت إزالة هذه الصورة.';

  @override
  String get productMediaProcessing => 'جارٍ تجهيز الصورة…';

  @override
  String get productMediaPrimary => 'الصورة الرئيسية';

  @override
  String get branchItems => 'منتجات الفروع';

  @override
  String get branch => 'الفرع';

  @override
  String get availability => 'التوفر';

  @override
  String get available => 'متوفر';

  @override
  String get unavailable => 'غير متوفر';

  @override
  String get substituteProductId => 'معرّف المنتج البديل';

  @override
  String get originalPrice => 'السعر الأصلي';

  @override
  String get discountedPrice => 'السعر بعد الحسم';

  @override
  String get priceHistory => 'سجل الأسعار';

  @override
  String get saveBranchItem => 'حفظ منتج الفرع';

  @override
  String get branchItemSaved => 'تم حفظ منتج الفرع.';

  @override
  String get branchItemError => 'تعذر تحميل منتج الفرع أو حفظه.';

  @override
  String get invalidPrice => 'أدخل أسعاراً وخصومات موجبة وصحيحة.';

  @override
  String get noBranchItems => 'لا توجد فروع أو منتجات فروع متاحة.';

  @override
  String get usdCurrency => 'دولار أمريكي';

  @override
  String get lbpCurrency => 'ليرة لبنانية';

  @override
  String get bulkPriceTitle => 'تعديل أسعار الفروع جماعياً';

  @override
  String get bulkPriceSelectAll => 'تحديد جميع منتجات الفرع';

  @override
  String get bulkPriceSelectItems => 'اختر المنتجات المطلوب تعديلها';

  @override
  String get bulkPriceReference => 'مرجع التعديل';

  @override
  String get bulkPriceApply => 'تطبيق الأسعار';

  @override
  String get bulkPriceApplied => 'تم تحديث أسعار الفرع.';

  @override
  String get bulkPriceNoSelection => 'اختر منتجاً واحداً على الأقل من الفرع.';

  @override
  String get priceHistoryTitle => 'سجل الأسعار';

  @override
  String get priceHistoryEmpty => 'لم تُسجل تغييرات أسعار.';

  @override
  String get priceHistoryLoadFailed => 'تعذر تحميل سجل الأسعار.';

  @override
  String get priceHistoryRetry => 'إعادة محاولة تحميل سجل الأسعار';

  @override
  String get priceHistoryChangedByReference => 'عدّل بواسطة / المرجع';

  @override
  String get excelImportTitle => 'استيراد المنتجات وأسعار الفروع';

  @override
  String get excelImportChooseFile => 'اختيار ملف XLSX';

  @override
  String get excelImportPreview => 'معاينة وتحقق';

  @override
  String get excelImportCommit => 'استيراد الملف الصحيح';

  @override
  String get excelImportRetry => 'إعادة محاولة الرفع';

  @override
  String get excelImportPreviewFailed => 'تعذرت معاينة المصنف.';

  @override
  String get excelImportCommitFailed =>
      'تعذر الاستيراد. صحح الصفوف المذكورة ثم أعد المحاولة.';

  @override
  String get excelImportNoFile => 'اختر مصنف XLSX أولاً.';

  @override
  String get excelImportInvalidRows =>
      'صحح جميع الصفوف المذكورة قبل الاستيراد.';

  @override
  String get excelImportSuccess => 'تم استيراد المنتجات وأسعار الفروع.';

  @override
  String get excelImportRows => 'الصفوف';

  @override
  String get excelImportValidRows => 'الصفوف الصحيحة';

  @override
  String get excelImportRow => 'الصف';

  @override
  String get excelImportField => 'الحقل';

  @override
  String get excelImportError => 'الخطأ';

  @override
  String get excelImportFileTooLarge => 'يجب ألا يتجاوز حجم المصنف 5 ميبيبايت.';

  @override
  String get excelImportRequired => 'هذا الحقل مطلوب في المصنف.';

  @override
  String get excelImportNoPermission =>
      'ليست لديك صلاحية استيراد بيانات الكتالوج.';

  @override
  String get customerCatalogTitle => 'المتاجر والكتالوج';

  @override
  String get customerSelectStore => 'اختر متجراً';

  @override
  String get customerSelectBranch => 'اختر فرعاً';

  @override
  String get customerStoresLoadFailed => 'تعذر تحميل المتاجر.';

  @override
  String get customerStoresEmpty => 'لا توجد متاجر متاحة.';

  @override
  String get customerBranchesLoadFailed => 'تعذر تحميل الفروع.';

  @override
  String get customerBranchesEmpty => 'لا توجد فروع ظاهرة.';

  @override
  String get customerProductsLoadFailed => 'تعذر تحميل كتالوج هذا الفرع.';

  @override
  String get customerProductsEmpty => 'لا توجد منتجات متاحة في هذا الفرع.';

  @override
  String get customerAvailable => 'متوفر';

  @override
  String get customerProductImage => 'صورة المنتج';

  @override
  String get customerNoImage => 'لا توجد صورة';

  @override
  String get customerUsdCurrency => 'دولار أمريكي';

  @override
  String get customerLbpCurrency => 'ليرة لبنانية';

  @override
  String get customerOriginalPrice => 'السعر الأصلي';

  @override
  String get customerDiscountedPrice => 'السعر الحالي';

  @override
  String get pricingAdminTitle => 'إدارة التسعير';

  @override
  String get pricingFxTab => 'الصرف';

  @override
  String get pricingFeesTab => 'الرسوم';

  @override
  String get pricingAgreementsTab => 'اتفاقيات التجار';

  @override
  String get pricingSubscriptionsTab => 'الاشتراكات';

  @override
  String get pricingVersionsEmpty => 'لا توجد إصدارات.';

  @override
  String get pricingLoadFailed => 'تعذر تحميل بيانات التسعير.';

  @override
  String get pricingRequestApproval => 'طلب الموافقة';

  @override
  String get pricingApprovalRequested => 'تم طلب الموافقة.';

  @override
  String get pricingFormTitle => 'إنشاء مسودة صريحة';

  @override
  String get pricingSaveDraft => 'حفظ المسودة';

  @override
  String get pricingCancel => 'إلغاء';

  @override
  String get pricingSourceCurrency => 'عملة المصدر';

  @override
  String get pricingTargetCurrency => 'عملة الهدف';

  @override
  String get pricingRateNumerator => 'بسط السعر';

  @override
  String get pricingRateDenominator => 'مقام السعر';

  @override
  String get pricingMarginNumerator => 'بسط الهامش';

  @override
  String get pricingMarginDenominator => 'مقام الهامش';

  @override
  String get pricingRoundingMode => 'طريقة التقريب';

  @override
  String get pricingEffectiveFrom => 'ساري من (UTC)';

  @override
  String get pricingFxVersionId => 'معرّف إصدار الصرف';

  @override
  String get pricingCurrency => 'العملة';

  @override
  String get pricingRegionKey => 'مفتاح المنطقة';

  @override
  String get pricingAggregationPolicy => 'سياسة التجميع';

  @override
  String get pricingRulesJson => 'JSON القواعد الصريحة';

  @override
  String get pricingPayloadJson => 'JSON الشروط الصريحة';

  @override
  String get pricingCreateAgreement => 'إنشاء مسودة اتفاقية';

  @override
  String get pricingCreateSubscription => 'إنشاء مسودة اشتراك';

  @override
  String get pricingStoreId => 'معرّف المتجر';

  @override
  String get pricingBranchId => 'معرّف الفرع';

  @override
  String get pricingScope => 'النطاق';

  @override
  String get pricingKind => 'النوع';

  @override
  String get pricingAmountNumerator => 'بسط المبلغ';

  @override
  String get pricingAmountDenominator => 'مقام المبلغ';

  @override
  String get pricingPriority => 'الأولوية';

  @override
  String get pricingSelectionPolicy => 'سياسة الاختيار';

  @override
  String get pricingInvoiceBasisKey => 'مفتاح أساس الفاتورة';

  @override
  String get pricingIncludeStart => 'تضمين البداية';

  @override
  String get pricingEffectiveUntil => 'ساري حتى (UTC)';

  @override
  String get pricingIncludeEnd => 'تضمين النهاية';

  @override
  String get pricingSubscriptionStatus => 'حالة الاشتراك';

  @override
  String get pricingFeeMinor => 'مبلغ الرسم بوحداته الصغرى';

  @override
  String get pricingFeeCurrency => 'عملة الرسم';

  @override
  String get pricingSubscriptionStoreId => 'معرّف متجر الاشتراك';

  @override
  String get pricingDraft => 'مسودة';

  @override
  String get pricingPending => 'بانتظار الموافقة';

  @override
  String get pricingApproved => 'معتمد';

  @override
  String get pricingRejected => 'مرفوض';

  @override
  String get pricingVersionReference => 'مرجع الإصدار';

  @override
  String get pricingCreateFxDraft => 'إنشاء مسودة صرف';

  @override
  String get pricingCreateFeeDraft => 'إنشاء مسودة رسم';

  @override
  String get pricingIsoDateHint => 'استخدم تاريخ UTC صريحاً وفق ISO 8601.';

  @override
  String get pricingFeeRulesHelper =>
      'أدخل قواعد الرسوم صراحةً؛ لا تُستنتج قيم افتراضية.';

  @override
  String get pricingLoadVersions => 'تحميل الإصدارات';

  @override
  String get customerAddressesTitle => 'عناويني للتوصيل';

  @override
  String get customerAddressesNavigation => 'العناوين';

  @override
  String get customerAddressesEmpty => 'لا توجد عناوين محفوظة.';

  @override
  String get customerAddressAdd => 'إضافة عنوان';

  @override
  String get customerAddressEdit => 'تعديل العنوان';

  @override
  String get customerAddressDelete => 'حذف العنوان';

  @override
  String get customerAddressSelect => 'اختيار هذا العنوان';

  @override
  String get customerAddressSelected => 'مختار لهذه الجلسة';

  @override
  String get customerAddressLabel => 'تسمية العنوان';

  @override
  String get customerAddressText => 'تفاصيل عنوان التوصيل';

  @override
  String get customerAddressLatitude => 'خط العرض (اختياري)';

  @override
  String get customerAddressLongitude => 'خط الطول (اختياري)';

  @override
  String get customerAddressHome => 'المنزل';

  @override
  String get customerAddressWork => 'العمل';

  @override
  String get customerAddressOther => 'آخر';

  @override
  String get customerAddressUseDevice => 'استخدام موقع الجهاز';

  @override
  String get customerAddressDeviceLocated =>
      'أُضيفت إحداثيات الجهاز. أدخل تفاصيل العنوان قبل الحفظ.';

  @override
  String get customerAddressPermissionDenied =>
      'رُفض إذن الموقع. يمكنك إدخال العنوان يدوياً.';

  @override
  String get customerAddressPermissionDeniedForever =>
      'إذن الموقع محظور من إعدادات الجهاز. يمكنك إدخال العنوان يدوياً.';

  @override
  String get customerAddressServiceDisabled =>
      'موقع الجهاز متوقف. يمكنك إدخال العنوان يدوياً.';

  @override
  String get customerAddressLocationUnavailable =>
      'موقع الجهاز غير متاح. يمكنك إدخال العنوان يدوياً.';

  @override
  String get customerAddressFetchingLocation => 'جارٍ تحديد موقع الجهاز…';

  @override
  String get customerAddressSave => 'حفظ العنوان';

  @override
  String get customerAddressCancel => 'إلغاء';

  @override
  String get customerAddressLoadFailed => 'تعذر تحميل العناوين. حاول مجدداً.';

  @override
  String get customerAddressSaveFailed => 'تعذر حفظ العنوان. حاول مجدداً.';

  @override
  String get customerAddressDeleteFailed => 'تعذر حذف العنوان. حاول مجدداً.';

  @override
  String get customerAddressDeleteConfirm => 'هل تريد حذف هذا العنوان المحفوظ؟';

  @override
  String get customerAddressSaved => 'تم حفظ العنوان.';

  @override
  String get customerAddressDeleted => 'تم حذف العنوان.';

  @override
  String get customerAddressInvalid =>
      'أدخل تسمية وعنواناً صالحين. يجب إدخال الإحداثيين معاً وبقيم صحيحة.';

  @override
  String get customerAddressLocationSourceDevice => 'موقع الجهاز';

  @override
  String get customerAddressLocationSourceManual => 'موقع يدوي';

  @override
  String get customerAddressDeliveryRegion => 'منطقة التوصيل';

  @override
  String get customerAddressChooseRegion => 'اختر منطقة توصيل';

  @override
  String get customerAddressRegionsFailed =>
      'تعذر تحميل مناطق التوصيل. حاول مجدداً.';

  @override
  String get customerAddressRegionRequired =>
      'اختر منطقة توصيل متاحة قبل الحفظ.';

  @override
  String get customerAddressRegion => 'المنطقة';

  @override
  String get customerNearbyTitle => 'المتاجر والفروع القريبة';

  @override
  String get customerNearbyAddressesFailed =>
      'تعذر تحميل عناوينك المحفوظة. حاول مجدداً.';

  @override
  String get customerNearbyNoAddresses =>
      'أضف عنوان توصيل قبل البحث عن الفروع القريبة.';

  @override
  String get customerNearbyChooseAddress => 'اختر عنوان توصيل';

  @override
  String get customerNearbyAddressRequired =>
      'اختر أحد عناوينك المحفوظة لتحميل الفروع المتاحة.';

  @override
  String get customerNearbyBranchesFailed =>
      'تعذر تحميل فروع هذا العنوان. حاول مجدداً.';

  @override
  String get customerNearbyBranchesEmpty =>
      'لا توجد فروع مفتوحة وظاهرة تخدم هذا العنوان.';

  @override
  String get customerNearbyStraightLineDistance => 'مسافة تقريبية بخط مستقيم';

  @override
  String get customerNearbyChooseBranch => 'اختيار الفرع';

  @override
  String get customerNearbyBranchSelected => 'تم اختيار الفرع لهذه الجلسة';

  @override
  String get customerNearbyClosestApproximateBranch =>
      'الأقرب حسب المسافة التقريبية بخط مستقيم';

  @override
  String get customerSearchTitle => 'البحث والمقارنة';

  @override
  String get customerSearchHint => 'اسم الصنف أو باركوده';

  @override
  String get customerSearchAction => 'بحث';

  @override
  String get customerSearchEmpty => 'لم يتم العثور على أصناف مطابقة.';

  @override
  String get customerSearchFailed => 'تعذر البحث عن الأصناف. حاول مجدداً.';

  @override
  String get customerCompareSelected => 'مقارنة الأصناف المحددة';

  @override
  String get customerComparisonTitle => 'مقارنة الأسعار حسب المتجر والفرع';

  @override
  String get customerCompareFailed => 'تعذرت مقارنة هذه الأصناف. حاول مجدداً.';

  @override
  String get customerUnavailable => 'غير متوفر';

  @override
  String get customerPriceUnavailable => 'السعر غير متوفر';

  @override
  String get customerFavoritesTitle => 'المفضلة والعروض';

  @override
  String get customerFavoritesSection => 'مفضلتي';

  @override
  String get customerFavoritesEmpty => 'ليس لديك عناصر مفضلة بعد.';

  @override
  String get customerFavoritesUnavailable => 'المفضلة غير متاحة. حاول مجدداً.';

  @override
  String get customerFavoriteStore => 'متجر';

  @override
  String get customerFavoriteProduct => 'صنف';

  @override
  String get customerFavoriteAdd => 'إضافة إلى المفضلة';

  @override
  String get customerFavoriteRemove => 'إزالة من المفضلة';

  @override
  String get customerAddFavoriteStore => 'أضف متجراً ظاهراً إلى المفضلة';

  @override
  String get customerAddFavoriteProduct => 'أضف صنفاً ظاهراً إلى المفضلة';

  @override
  String get customerOffersTitle => 'العروض';

  @override
  String get customerOffersUnavailable =>
      'أهلية عروض الزبائن غير متاحة حالياً. لا تظهر أي عروض.';

  @override
  String get customerOffersSubtitle =>
      'لا تُطبّق العروض هنا. تُفحص شروط السلة عند تسعيرها.';

  @override
  String get customerOffersAddressLabel => 'اختر عنوان توصيل محفوظاً';

  @override
  String get customerOffersNoAddress =>
      'احفظ عنوان توصيل لعرض العروض المتاحة لمنطقة توصيله.';

  @override
  String get customerOffersEmpty => 'لا توجد عروض مؤهلة لهذا العنوان حالياً.';

  @override
  String get customerOfferAvailable => 'متاح لمنطقة التوصيل هذه';

  @override
  String get customerOfferCheckAtQuote =>
      'يجب فحص شروط السلة عند تسعيرها؛ الخصم غير مضمون.';

  @override
  String customerOfferMinimumOrderCondition(Object amount, Object currency) {
    return 'يجب أن يصل مجموع السلة إلى $amount $currency.';
  }

  @override
  String customerOfferBuyXGetYCondition(
    Object buyQuantity,
    Object getQuantity,
  ) {
    return 'اشترِ $buyQuantity واحصل على $getQuantity صنف إضافي، وفق تأكيد التسعير.';
  }

  @override
  String get customerOfferFreeDeliveryCondition =>
      'التوصيل المجاني مشروط بتأكيد التسعير.';

  @override
  String get customerOfferDiscountedDeliveryCondition =>
      'خصم التوصيل مشروط بتأكيد التسعير.';

  @override
  String customerOfferPercentageBenefit(Object percent) {
    return 'خصم محتمل بنسبة $percent٪، رهناً بتأكيد التسعير.';
  }

  @override
  String customerOfferFixedBenefit(Object amount, Object currency) {
    return 'خصم ثابت محتمل بقيمة $amount $currency، رهناً بتأكيد التسعير.';
  }

  @override
  String customerOfferBuyXGetYFreeBenefit(
    Object buyProduct,
    Object buyQuantity,
    Object getProduct,
    Object getQuantity,
  ) {
    return 'اشترِ $buyQuantity من $buyProduct واحصل على $getQuantity إضافي من $getProduct، رهناً بتأكيد التسعير.';
  }

  @override
  String customerOfferBuyXGetYPercentageBenefit(
    Object buyProduct,
    Object buyQuantity,
    Object getProduct,
    Object getQuantity,
    Object percent,
  ) {
    return 'اشترِ $buyQuantity من $buyProduct للتأهل إلى $getQuantity إضافي من $getProduct مع منفعة محتملة بنسبة $percent٪.';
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
    return 'اشترِ $buyQuantity من $buyProduct للتأهل إلى $getQuantity إضافي من $getProduct مع منفعة محتملة بقيمة $amount $currency لكل صنف.';
  }

  @override
  String get customerOfferFreeDeliveryBenefit =>
      'قد ينطبق التوصيل المجاني بعد تأكيد التسعير.';

  @override
  String customerOfferDeliveryPercentageBenefit(Object percent) {
    return 'خصم محتمل على التوصيل بنسبة $percent٪، رهناً بتأكيد التسعير.';
  }

  @override
  String customerOfferDeliveryFixedBenefit(Object amount, Object currency) {
    return 'خصم محتمل على التوصيل بقيمة $amount $currency، رهناً بتأكيد التسعير.';
  }

  @override
  String customerOfferTargetProduct(Object name) {
    return 'الصنف: $name';
  }

  @override
  String customerOfferTargetStore(Object name) {
    return 'المتجر: $name';
  }

  @override
  String customerOfferTargetBranch(Object name) {
    return 'الفرع: $name';
  }

  @override
  String customerOfferTargetAddress(Object address) {
    return 'الموقع: $address';
  }

  @override
  String get customerOfferFixedPerCart => 'يُحتسب الخصم الثابت مرة لكل سلة.';

  @override
  String get customerOfferFixedPerEligibleUnit =>
      'يُحتسب الخصم الثابت لكل وحدة مؤهلة.';

  @override
  String get checkoutSettingsTitle => 'إعدادات إتمام الطلب';

  @override
  String get checkoutSettingsLoadFailed => 'تعذر تحميل إعدادات إتمام الطلب.';

  @override
  String get checkoutSettingsConfirmationUnavailable =>
      'تعرض هذه الإعدادات خيارات الزبون فقط. يظل تأكيد الطلب غير متاح حتى تنفيذ تدفق الطلب.';

  @override
  String checkoutSettingsRevision(int revision) {
    return 'إصدار الإعدادات: $revision';
  }

  @override
  String get checkoutSettingsPayment => 'الدفع عند التسليم';

  @override
  String get checkoutSettingsPaymentHelp =>
      'اختر العملات التي يمكن للزبون تحديدها للدفع عند التسليم. لا يُحصّل أي دفع إلكتروني.';

  @override
  String get checkoutSettingsDelivery => 'وقت التوصيل';

  @override
  String get checkoutSettingsDeliveryHelp =>
      'التوصيل الفوري والمجدول خياران مستقلان. تبقى الخيارات المعطلة أو غير المكتملة غير متاحة.';

  @override
  String get checkoutSettingsImmediate => 'السماح بالتوصيل الفوري';

  @override
  String get checkoutSettingsScheduled => 'السماح بالتوصيل المجدول';

  @override
  String get checkoutSettingsTimezone => 'المنطقة الزمنية: Asia/Beirut';

  @override
  String get checkoutSettingsWindows => 'نوافذ الوقت المحلية المتاحة';

  @override
  String get checkoutSettingsWindowHelp =>
      'استخدم تنسيق 24 ساعة HH:mm وأضف كل نافذة يمكن للزبون اختيارها.';

  @override
  String get checkoutSettingsAddWindow => 'إضافة نافذة وقت';

  @override
  String get checkoutSettingsMinimumLead => 'أقل مهلة مسبقة';

  @override
  String get checkoutSettingsMinutes => 'دقيقة';

  @override
  String get checkoutSettingsMaximumDays => 'أقصى أفق للحجز';

  @override
  String get checkoutSettingsDays => 'يوماً من الآن';

  @override
  String get checkoutSettingsWeekday => 'يوم الأسبوع';

  @override
  String get checkoutSettingsStart => 'البداية';

  @override
  String get checkoutSettingsEnd => 'النهاية';

  @override
  String get checkoutSettingsRemoveWindow => 'إزالة النافذة';

  @override
  String get checkoutSettingsUnknownPrice => 'عناصر مخصصة بلا سعر';

  @override
  String get checkoutSettingsUnknownPriceHelp =>
      'لا يُعامل الصنف المخصص كسعر صفر. يبقى التأكيد ممنوعاً حتى اعتماد سعره وموافقة الزبون على التسعير النهائي.';

  @override
  String get checkoutSettingsBlockConfirmation =>
      'منع التأكيد حتى توفر سعر موثوق';

  @override
  String get checkoutSettingsPendingPricing => 'السماح بطلب تسعير معلّق';

  @override
  String get checkoutSettingsPendingPricingHelp =>
      'يحدد موظف مخوّل سعراً موثوقاً، ثم يراجع الزبون التسعير المحدّث كاملاً ويوافق عليه قبل التأكيد.';

  @override
  String get checkoutSettingsSave => 'حفظ الإعدادات';

  @override
  String get checkoutSettingsSaved => 'حُفظت الإعدادات.';

  @override
  String get checkoutSettingsInvalid =>
      'أدخل نوافذ وقت ومهلة مسبقة وأفق حجز صالحاً قبل تفعيل التوصيل المجدول.';

  @override
  String get checkoutSettingsChanged =>
      'تغيّرت الإعدادات من مكان آخر. أعد تحميلها قبل الحفظ.';

  @override
  String get checkoutSettingsSaveFailed => 'تعذر حفظ إعدادات إتمام الطلب.';

  @override
  String get checkoutSettingsMonday => 'الإثنين';

  @override
  String get checkoutSettingsTuesday => 'الثلاثاء';

  @override
  String get checkoutSettingsWednesday => 'الأربعاء';

  @override
  String get checkoutSettingsThursday => 'الخميس';

  @override
  String get checkoutSettingsFriday => 'الجمعة';

  @override
  String get checkoutSettingsSaturday => 'السبت';

  @override
  String get checkoutSettingsSunday => 'الأحد';
}
