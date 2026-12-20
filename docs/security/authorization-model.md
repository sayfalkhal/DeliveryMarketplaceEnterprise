# نموذج التفويض

يوضح هذا المستند علاقات مخطط الحسابات والتفويض وسلوك `AuthorizationService` كما هو معرّف في ترحيلات قاعدة البيانات وخدمة التفويض. لا يضيف أدواراً أو صلاحيات أو منحاً ابتدائية أو سياسة تشغيلية.

## مخطط العلاقات

```mermaid
erDiagram
    ROLES ||--o{ ACCOUNTS : "role_id"
    ROLES ||--o{ ROLE_PERMISSION_GRANTS : "role_id"
    PERMISSIONS ||--o{ ROLE_PERMISSION_GRANTS : "permission_id"
    ACCOUNTS ||--o{ ACCOUNT_RESOURCE_SCOPES : "account_id"

    ROLES {
        bigint role_id PK
        text role_key UK
        text display_name
        boolean is_system_role
    }

    ACCOUNTS {
        bigint account_id PK
        bigint role_id FK
        text status
    }

    PERMISSIONS {
        bigint permission_id PK
        text screen_key
        text action_key
    }

    ROLE_PERMISSION_GRANTS {
        bigint role_id PK,FK
        bigint permission_id PK,FK
    }

    ACCOUNT_RESOURCE_SCOPES {
        bigint account_id PK,FK
        text resource_key PK
        text record_key PK
    }
```

- يرتبط كل حساب بدور واحد عبر `accounts.role_id → roles.role_id`.
- يفرض جدول `permissions` تفرد الزوج `(screen_key, action_key)`. تربط `role_permission_grants` الأدوار بتعريفات الصلاحيات. مفتاحها الأساسي المركب يمنع تكرار المنح نفسها.
- تربط `account_resource_scopes` الحساب بمفتاح مورد وسجل. مفتاحها الأساسي المركب يمنع تكرار النطاق نفسه.
- لا يوجد في هذا المخطط جدول منح صلاحيات مباشر للحساب. نطاق السجل لا يمنح صلاحية إجراء بحد ذاته.

## سلوك التفويض

يقدّم `AuthorizationService`:

- `allowsAction({accountId, screenKey, action})`: يعيد السماح عند وجود الحساب ودوره ومنح مطابق يربط الدور بصلاحية لها `screen_key` و`action_key` المطابقان.
- `allowsRecordAction({accountId, screenKey, action, resourceKey, recordKey})`: لا يسمح إلا إذا تحقق منح الإجراء أعلاه ووجد نطاق مطابق للحساب والمورد والسجل.
- قيم الإجراء المحددة هي `view` و`add` و`edit` و`delete` و`print`.

السلوك افتراضياً هو الرفض: غياب الحساب أو الدور أو تعريف الصلاحية أو المنح المطابق أو نطاق السجل المطابق ينتج `false`. لا تكفي صلاحية الواجهة أو إخفاء عنصر فيها لإثبات التفويض.
