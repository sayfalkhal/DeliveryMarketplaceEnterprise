# اختبار تخزين الكائنات

يوثق هذا الدليل اختبار تكامل S3 محلياً باستخدام خدمة S3Mock مؤقتة، ويربط CI بالخدمة نفسها. تختبر البوابة الأساسية كائناً اصطناعياً، وتختبر T033 صور شعار وغلاف متجر عبر API مع الصلاحيات والتحقق من المحتوى، ثم تحذف الكائنات.

## الخدمة والعزل

- الصورة المثبتة: `adobe/s3mock:3.12.0`، بواجهة S3 عبر HTTP على المنفذ `9090`.
- فحص الجاهزية يطلب `/actuator/health` ويتحقق من حالة `UP`.
- لا يربط Compose أي مجلد أو volume دائم. بيانات الخدمة محلية ومؤقتة وتُحذف عند إيقاف الحاوية.
- الاختبار يستخدم فقط الحاوية المخصصة واسم الحاوية الثابت `delivery-t017-test`. لا تستخدمه مع bucket أو بيانات إنتاجية.
- يهيئ S3Mock bucket الاختبار `delivery-t017-test` عند بدء الحاوية. لا تُضاف ACL أو policy عامة؛ bucket خاص افتراضياً. الاختبار يحذف كائنه، وإيقاف الخدمة يزيل bucket وبياناته المؤقتة.

## الإعداد المحلي

من جذر المستودع، اضبط قيماً اختبارية محلية فقط. القيم أدناه placeholders؛ استبدلها بقيم وهمية جديدة عند الحاجة، ولا تضع مفاتيح حقيقية:

```sh
export S3_ENDPOINT=http://127.0.0.1:9090
export S3_ACCESS_KEY_ID=placeholder-test-access-key
export S3_SECRET_ACCESS_KEY=placeholder-test-secret-key
export S3_BUCKET=delivery-t017-test
export S3_REGION=us-east-1
export S3_USE_PATH_STYLE=true
```

شغّل الخدمة وانتظر healthcheck:

```sh
docker compose -p t017-object-storage -f infra/object-storage/compose.yaml up -d --wait
```

شغّل اختبار T017 من مجلد خدمة API باستخدام Dart 3.14.3 أو أحدث متوافق مع `pubspec.yaml`:

```sh
cd services/api
dart pub get --enforce-lockfile
dart test test/object_storage_smoke_test.dart --reporter expanded
```

تستخدم T033 الخدمة نفسها مع اختبار مستقل لسجلات المتاجر وصلاحيات API. يتطلب الاختبار قاعدة PostgreSQL محلية، وتُضبط حدود الصور صراحةً للاختبار فقط:

```sh
export STORE_MEDIA_MAX_BYTES=5242880
export STORE_MEDIA_ALLOWED_MIME_TYPES=image/jpeg,image/png,image/webp
dart test test/media/store_media_http_test.dart --reporter expanded

# T036 product media compression and visibility integration
export PRODUCT_MEDIA_MAX_INPUT_BYTES=5242880
export PRODUCT_MEDIA_ALLOWED_MIME_TYPES=image/jpeg,image/png,image/webp
export PRODUCT_MEDIA_MAX_DIMENSION=1600
export PRODUCT_MEDIA_JPEG_QUALITY=82
export PRODUCT_MEDIA_WEBP_QUALITY=82
export PRODUCT_MEDIA_PNG_COMPRESSION_LEVEL=6
dart test test/catalog/product_media/ --reporter expanded
```

يتحقق الاختبار من رفع وقراءة وحذف الشعار والغلاف عبر S3Mock، ورفض نوع غير مسموح وحمولة أكبر من الحد، ومنع الرفع والقراءة الإدارية دون الصلاحية. لا يطبع مفاتيح S3 أو مفاتيح الكائنات.

بعد انتهاء الاختبار، أوقف الخدمة واحذف شبكتها:

```sh
cd ../..
docker compose -p t017-object-storage -f infra/object-storage/compose.yaml down
```

## متغيرات الاختبار

| المتغير | مطلوب | القيمة المحلية / الافتراضية |
| --- | --- | --- |
| `S3_ENDPOINT` | نعم | `http://127.0.0.1:9090` محلياً؛ يجب أن يكون عنوان HTTP أو HTTPS مطلقاً |
| `S3_ACCESS_KEY_ID` | نعم | مفتاح placeholder اختباري فقط |
| `S3_SECRET_ACCESS_KEY` | نعم | سر placeholder اختباري فقط |
| `S3_BUCKET` | نعم | `delivery-t017-test` حصراً؛ يرفض الاختبار اسماً آخر |
| `S3_REGION` | لا | `us-east-1` |
| `S3_USE_PATH_STYLE` | لا | `true` |

يتطلب تشغيل API لإدارة صور المتاجر `STORE_MEDIA_MAX_BYTES` و`STORE_MEDIA_ALLOWED_MIME_TYPES`. ويتطلب T036 أيضاً `PRODUCT_MEDIA_MAX_INPUT_BYTES`, `PRODUCT_MEDIA_ALLOWED_MIME_TYPES`, `PRODUCT_MEDIA_MAX_DIMENSION`, `PRODUCT_MEDIA_JPEG_QUALITY`, `PRODUCT_MEDIA_WEBP_QUALITY`, و`PRODUCT_MEDIA_PNG_COMPRESSION_LEVEL`. يجب ضبطها صراحةً؛ لا توجد إعدادات افتراضية. القيم أعلاه لبيئة اختبار معزولة فقط.

لا تمرر بيانات عملاء أو بيانات اعتماد حقيقية. لا يطبع الاختبار قيم المتغيرات عند فشل الإعداد أو الاتصال.
