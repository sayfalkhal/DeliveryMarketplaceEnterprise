# قائمة المهام التخطيطية لـB02 — T011–T020

هذه القائمة خطة فقط وليست أوامر تنفيذ أو نتائج اختبارات. لا تبدأ B02 أو T011 قبل اعتماد B01 ودمجها إلى `main` وصدور أمر جديد من المشرف العام. تتكون B02 هنا من عشرة أعمال تأسيسية صغيرة، لكل منها اختبار قبول مستقل. تنفذ المهام بالتسلسل، ويمكن لـW1/W2/W3 العمل بالتوازي داخل المهمة على الملفات المحددة أدناه دون تداخل. الأدلة المذكورة تجمع عند تنفيذ المهمة؛ لا توجد نتائج حالية.

## T011 — هيكل المستودع وCI الأساسي

- **Dependencies:** B01 معتمدة ومدمجة إلى `main`، وأمر جديد صريح لبدء T011.
- **Scope:** توحيد هيكل ملفات المصدر الأساسي وفحص CI أولي؛ لا وظائف منتج ولا إعداد خدمات تشغيلية.
- **W1 — ملكية الملفات:** `README.md` و`.gitignore`.
- **W2 — ملكية الملفات:** `scripts/ci_checks.sh`.
- **W3 — ملكية الملفات:** `.github/workflows/ci.yml`.
- **معيار القبول:** من checkout نظيف، يشغل CI فحوص المستودع المعلنة ويعرض نجاحها؛ ويعيد حالة فشل عند إدخال fixture اختبار غير صالح.
- **الأدلة التي تجمع:** رابط تشغيل CI على commit المهمة، وسجل نجاح، وسجل محاولة سلبية يثبت أن الفحص يمنع الحالة غير الصالحة.

## T012 — هيكل تطبيق Flutter

- **Dependencies:** T011.
- **Scope:** إنشاء تطبيق Flutter فارغ قابل للتشغيل على Android وiOS وWindows؛ لا شاشات أو تدفقات منتج.
- **W1 — ملكية الملفات:** `apps/client/pubspec.yaml` و`apps/client/lib/main.dart`.
- **W2 — ملكية الملفات:** `apps/client/test/shell_test.dart`.
- **W3 — ملكية الملفات:** `apps/client/android/` و`apps/client/ios/` و`apps/client/windows/`.
- **معيار القبول:** يظهر هيكل التطبيق الأساسي في كل منصة؛ تنجح فحوص Flutter واختبار shell، وتنتج محاولة بناء موثقة لكل منصة على runner متوافق معها.
- **الأدلة التي تجمع:** سجلات `flutter analyze` و`flutter test` وسجلات بناء Android/iOS/Windows؛ ولا يعلن توافق منصة قبل مراجعة سجل بنائها.

## T013 — خدمة صحة Dart

- **Dependencies:** T011.
- **Scope:** خدمة Backend صغيرة بـDart تقدم فحص صحة REST فقط، مع حاوية Docker قابلة للبناء؛ لا نطاقات API للمنتج.
- **W1 — ملكية الملفات:** `services/api/pubspec.yaml` و`services/api/bin/server.dart`.
- **W2 — ملكية الملفات:** `services/api/test/health_test.dart`.
- **W3 — ملكية الملفات:** `services/api/Dockerfile`.
- **معيار القبول:** تبدأ الخدمة في بيئة الاختبار، ويعيد فحص الصحة النتيجة المتوقعة؛ ويمكن بناء صورة Docker للخدمة.
- **الأدلة التي تجمع:** سجل `dart test` واختبار HTTP لفحص الصحة وسجل `docker build`.

## T014 — إعداد البيئات والأسرار

- **Dependencies:** T011 وT012 وT013.
- **Scope:** قراءة إعدادات dev/test/prod والتحقق من وجودها دون تضمين أسرار حقيقية في المستودع.
- **W1 — ملكية الملفات:** `apps/client/lib/config/environment.dart`.
- **W2 — ملكية الملفات:** `services/api/lib/config/environment.dart`.
- **W3 — ملكية الملفات:** `.env.example` و`scripts/validate_config.sh` و`scripts/check_public_secrets.sh`.
- **معيار القبول:** يقرأ التطبيق والخادم الإعدادات من البيئة؛ يرفض المدقق إعداداً ناقصاً دون طباعة القيم الحساسة؛ ويحتوي المثال على placeholders غير حقيقية فقط.
- **الأدلة التي تجمع:** نتيجة تحقق إعداد نموذجي، ونتيجة سلبية لإعداد ناقص، وسجل فحص الأسرار على ملفات المهمة.

## T015 — اتصال PostgreSQL وإطار migrations

- **Dependencies:** T011 وT013 وT014.
- **Scope:** وصلة قاعدة PostgreSQL وإطار migrations مرتب مع migration أساس فارغ، دون جداول أعمال أو قواعد منتج.
- **W1 — ملكية الملفات:** `services/api/lib/database/postgres.dart` وإضافة اعتماد PostgreSQL إلى `services/api/pubspec.yaml`.
- **W2 — ملكية الملفات:** `services/api/lib/database/migrations/` ومشغل migrations.
- **W3 — ملكية الملفات:** `services/api/test/database_migration_test.dart`.
- **معيار القبول:** يتصل الاختبار بقاعدة PostgreSQL مؤقتة؛ يطبق migration الأساس ويسجل نسخته؛ وإعادة تشغيل المشغل لا تنشئ تطبيقاً مكرراً لها.
- **الأدلة التي تجمع:** سجل تشغيل PostgreSQL المؤقت، ونتيجة اختبار الاتصال، وسجل نسخ migrations قبل التطبيق وبعده وإعادة التشغيل.

## T016 — اتصال Redis

- **Dependencies:** T011 وT013 وT014.
- **Scope:** إضافة عميل Redis وفحص اتصال تأسيسي؛ لا cache لبيانات أو قرارات منتج.
- **W1 — ملكية الملفات:** `services/api/lib/cache/redis_client.dart` وإضافة اعتماد Redis إلى `services/api/pubspec.yaml`.
- **W2 — ملكية الملفات:** `services/api/test/redis_connectivity_test.dart`.
- **W3 — ملكية الملفات:** `infra/redis/compose.yaml`.
- **معيار القبول:** يتصل الاختبار بخدمة Redis اختبارية وينجح فحص اتصال وكتابة/قراءة قيمة مؤقتة.
- **الأدلة التي تجمع:** سجل تشغيل Redis الاختباري ونتيجة فحص الاتصال والكتابة/القراءة، دون إثبات أداء أو سعة.

## T017 — أساس تخزين S3-compatible

- **Dependencies:** T011 وT013 وT014.
- **Scope:** واجهة تخزين ملفات متوافقة مع S3 وإعداد endpoint من البيئة؛ لا مزود بعينه ولا سياسات احتفاظ أو ملفات منتج.
- **W1 — ملكية الملفات:** `services/api/lib/storage/object_storage.dart` وإضافة اعتماد S3-compatible إلى `services/api/pubspec.yaml`.
- **W2 — ملكية الملفات:** `services/api/test/object_storage_smoke_test.dart`.
- **W3 — ملكية الملفات:** `docs/operations/object-storage-test.md`.
- **معيار القبول:** باستخدام خدمة اختبار متوافقة مع S3 معدة للبيئة، يرفع الاختبار ملفاً ويسترجع المحتوى المطابق للملف الأصلي.
- **الأدلة التي تجمع:** إعداد endpoint غير سري، سجل الرفع والاسترجاع، ونتيجة مقارنة المحتوى؛ ويسجل تعذر خدمة الاختبار كعائق لا كنجاح.

## T018 — رموز التصميم الأساسية

- **Dependencies:** T012.
- **Scope:** إنشاء أساس tokens للألوان والطباعة والمسافات وربطه بموضوع Material 3؛ لا إنشاء شاشات أو قرارات تصميم لميزة منتج.
- **W1 — ملكية الملفات:** `apps/client/lib/theme/design_tokens.dart`.
- **W2 — ملكية الملفات:** `apps/client/lib/theme/app_theme.dart` و`apps/client/lib/main.dart` لربط الموضوع في Flutter shell.
- **W3 — ملكية الملفات:** `apps/client/test/theme/design_tokens_test.dart`.
- **معيار القبول:** يستخدم موضوع التطبيق tokens المعرفة، وينجح اختبار يثبت إتاحتها للوضعين الفاتح والداكن.
- **الأدلة التي تجمع:** نتيجة اختبار Flutter للموضوع ولقطة مراجعة للشاشة الأساسية عند الحاجة، دون إعلان اكتمال تصميم ميزات المنتج.

## T019 — أساس العربية والإنكليزية وRTL/LTR

- **Dependencies:** T012 وT018.
- **Scope:** موارد ترجمة للتطبيق الأساسي وتبديل locale واتجاه تخطيط الواجهة؛ لا ترجمة محتوى ميزات لم يبدأ تنفيذها.
- **W1 — ملكية الملفات:** مورد الترجمة الإنكليزي `apps/client/l10n/app_en.arb`.
- **W2 — ملكية الملفات:** مورد الترجمة العربي `apps/client/l10n/app_ar.arb` و`apps/client/lib/main.dart` لربط locale وموارد الترجمة في Flutter shell.
- **W3 — ملكية الملفات:** إعداد التوليد واختبار الاتجاه `apps/client/l10n.yaml` و`apps/client/test/l10n/locale_direction_test.dart`.
- **معيار القبول:** ينجح اختبار تبديل النص الأساسي بين العربية والإنكليزية، ويصبح اتجاه التطبيق RTL للعربية وLTR للإنكليزية.
- **الأدلة التي تجمع:** نتيجة اختبار locale/direction و`flutter analyze` على تطبيق الأساس.

## T020 — أساس smoke وintegration

- **Dependencies:** T011–T019.
- **Scope:** ربط اختبارات تأسيسية قابلة للتكرار لتشغيل shell وفحص REST وWebSocket واتصال الخدمات التأسيسية؛ لا سيناريوهات شراء أو طلبات أو قواعد عمل.
- **W1 — ملكية الملفات:** `apps/client/integration_test/foundation_smoke_test.dart`.
- **W2 — ملكية الملفات:** `services/api/test/integration/foundation_smoke_test.dart` ومقبس WebSocket تأسيسي بلا أحداث منتج.
- **W3 — ملكية الملفات:** `.github/workflows/foundation-smoke.yml` و`scripts/run_foundation_smoke.sh`.
- **معيار القبول:** يشغل أمر واحد الاختبار على بيئة test مع PostgreSQL وRedis وخدمة S3-compatible، ويفحص shell وREST health وفتح/إغلاق WebSocket؛ ويصدر نتيجة لكل فحص مع حالة فشل واضحة.
- **الأدلة التي تجمع:** سجل التشغيل المتكامل ومخرجات الاختبارات وحالات الخدمات؛ لا تُعد النتيجة نجاحاً قبل توفر السجلات ومراجعتها.
