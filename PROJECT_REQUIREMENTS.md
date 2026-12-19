# خط أساس متطلبات المشروع

هذا فهرس baseline لوثائق T001–T009، وليس بديلاً عنها. كل مصدر هو المرجع التفصيلي لمتطلباته ومعايير قبوله.

## ثوابت المشروع

- الطلب يصل مباشرة إلى الدلفري؛ لا يُرسل إلى المحل.
- لا يوجد حساب دخول للمحل؛ يدير Admin سجلات المتاجر.
- WhatsApp للتواصل المباشر بين الزبون والدلفري فقط بشأن مشكلة في طلب نشط، ولا يحل محل الطلب أو الإشعارات أو الموافقات داخل التطبيق.
- لا تُستخدم المصادقة الثنائية (2FA).
- لا تُنشأ لوحة HTML لمتابعة التطوير.
- لا تُرسل تقارير دورية كل خمس دقائق.

## فهرس المصادر

| المهمة | الوحدة | المصادر | النطاق |
|---|---|---|---|
| T001 | الحوكمة والميثاق | [AGENTS.md](AGENTS.md) · [PROJECT_CHARTER.md](PROJECT_CHARTER.md) | حوكمة العمل والقرارات الأساسية للمشروع. |
| T002 | الكتالوج والمتاجر | [catalog.md](docs/requirements/catalog.md) · [stores.md](docs/requirements/stores.md) | بيانات المتاجر والفروع والمنتجات وتصنيفها وظهورها. |
| T003 | الطلبات وسلة الزبون | [orders.md](docs/requirements/orders.md) · [customer-cart.md](docs/requirements/customer-cart.md) | دورة الطلب، السلة، الدفع المختار، التوصيل وموافقة الزبون على التغييرات. |
| T004 | الدلفري والخرائط | [couriers.md](docs/requirements/couriers.md) · [maps-tracking.md](docs/requirements/maps-tracking.md) | ملف الدلفري وتوفره وإسناده، المواقع والتتبع والمسارات. |
| T005 | التسعير والمالية | [pricing-compensation.md](docs/requirements/pricing-compensation.md) · [accounting.md](docs/requirements/accounting.md) | رسوم التوصيل والعمولات والتعويضات والقيود والتقارير المالية. |
| T006 | الإشعارات والعروض | [notifications.md](docs/requirements/notifications.md) · [promotions.md](docs/requirements/promotions.md) | الإشعارات والتواصل والعروض والولاء. |
| T007 | الدعم والتقارير | [support-ratings.md](docs/requirements/support-ratings.md) · [admin-reporting.md](docs/requirements/admin-reporting.md) | التقييمات والشكاوى والتذاكر ومعالجة الحالات ولوحات وتقارير الإدارة. |
| T008 | الأدوار والأمن | [roles-permissions.md](docs/requirements/roles-permissions.md) · [security-privacy.md](docs/requirements/security-privacy.md) | الأدوار والصلاحيات وحماية الحسابات والبيانات والعمليات. |
| T009 | التصميم والتقنية والإصدار | [design-ux.md](docs/requirements/design-ux.md) · [technical-release.md](docs/requirements/technical-release.md) | معايير UX والتصميم، التقنيات، التحقق، وإعداد الإصدارات. |

إجمالي المصادر المفهرسة: 18 ملفاً؛ مصدران لكل مهمة من T001 إلى T009.
