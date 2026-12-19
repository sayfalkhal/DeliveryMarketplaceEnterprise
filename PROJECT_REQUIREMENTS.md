# خط أساس متطلبات المشروع

هذا فهرس لأوامر المتطلبات المتاحة ووثائقها المشتقة. مصدر T001 هو أمر المهمة الأصلي في هذه المحادثة، ومصادر T002–T009 المتاحة هي ملخصات نطاق المالك في GitHub Issues #2 و#4–#10. لم يتوفر في المستودع أو `shared/` ملف مستقل موحد للمتطلبات الأصلية. ملفات `AGENTS.md` و`PROJECT_CHARTER.md` ووثائق `docs/requirements/` مخرجات مشتقة وليست بديلاً عن الأوامر. راجع [مصفوفة التتبع ومعايير القبول](docs/requirements/TRACEABILITY.md) للمطابقة التفصيلية.

## ثوابت المشروع

- الطلب يصل مباشرة إلى الدلفري؛ لا يُرسل إلى المحل.
- لا يوجد حساب دخول للمحل؛ يدير Admin سجلات المتاجر.
- WhatsApp للتواصل المباشر بين الزبون والدلفري فقط بشأن مشكلة في طلب نشط، ولا يحل محل الطلب أو الإشعارات أو الموافقات داخل التطبيق.
- لا تُستخدم المصادقة الثنائية (2FA).
- لا تُنشأ لوحة HTML لمتابعة التطوير.
- لا تُرسل تقارير دورية كل خمس دقائق.

## فهرس مصادر الوحدات ووثائقها المشتقة

| المهمة | مصدر الوحدة المتاح | وثائق المتطلبات المشتقة | النطاق |
|---|---|---|---|
| T001 | أمر T001 الأصلي في هذه المحادثة | [AGENTS.md](AGENTS.md) · [PROJECT_CHARTER.md](PROJECT_CHARTER.md) | الحوكمة والقرارات الأساسية للمشروع. |
| T002 | [Issue #2](https://github.com/sayfalkhal/DeliveryMarketplaceEnterprise/issues/2) | [catalog.md](docs/requirements/catalog.md) · [stores.md](docs/requirements/stores.md) | الكتالوج والمتاجر والفروع والمنتجات. |
| T003 | [Issue #4](https://github.com/sayfalkhal/DeliveryMarketplaceEnterprise/issues/4) | [orders.md](docs/requirements/orders.md) · [customer-cart.md](docs/requirements/customer-cart.md) | دورة الطلب وسلة الزبون. |
| T004 | [Issue #5](https://github.com/sayfalkhal/DeliveryMarketplaceEnterprise/issues/5) | [couriers.md](docs/requirements/couriers.md) · [maps-tracking.md](docs/requirements/maps-tracking.md) | الدلفري والإسناد والخرائط والتتبع. |
| T005 | [Issue #6](https://github.com/sayfalkhal/DeliveryMarketplaceEnterprise/issues/6) | [pricing-compensation.md](docs/requirements/pricing-compensation.md) · [accounting.md](docs/requirements/accounting.md) | التسعير والعمولات والتعويضات والمحاسبة. |
| T006 | [Issue #7](https://github.com/sayfalkhal/DeliveryMarketplaceEnterprise/issues/7) | [notifications.md](docs/requirements/notifications.md) · [promotions.md](docs/requirements/promotions.md) | الإشعارات والتواصل والعروض. |
| T007 | [Issue #8](https://github.com/sayfalkhal/DeliveryMarketplaceEnterprise/issues/8) | [support-ratings.md](docs/requirements/support-ratings.md) · [admin-reporting.md](docs/requirements/admin-reporting.md) | الدعم والتقييمات والتقارير الإدارية. |
| T008 | [Issue #9](https://github.com/sayfalkhal/DeliveryMarketplaceEnterprise/issues/9) | [roles-permissions.md](docs/requirements/roles-permissions.md) · [security-privacy.md](docs/requirements/security-privacy.md) | الأدوار والصلاحيات والأمن والخصوصية. |
| T009 | [Issue #10](https://github.com/sayfalkhal/DeliveryMarketplaceEnterprise/issues/10) | [design-ux.md](docs/requirements/design-ux.md) · [technical-release.md](docs/requirements/technical-release.md) | UX والتقنية والتحقق والإصدار. |

Issue [#12](https://github.com/sayfalkhal/DeliveryMarketplaceEnterprise/issues/12) هو أمر تنفيذ متسلسل ومشروط لـT003–T010 داخل B01، وليس وحدة متطلبات إضافية. لا تمنح هذه القائمة أو وثائق المتطلبات تفويضاً لعمل يتجاوز ذلك الأمر.

المفهرس هنا 18 وثيقة متطلبات مشتقة، بواقع وثيقتين لكل من T001–T009؛ لا يعني ذلك توفر 18 ملفاً أصلياً معتمداً أو اكتمال المطابقة خارج أوامر المهام المتاحة.
