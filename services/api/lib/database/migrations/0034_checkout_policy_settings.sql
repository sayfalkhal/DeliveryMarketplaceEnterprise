CREATE TABLE checkout_policy_settings (
  settings_id SMALLINT PRIMARY KEY CHECK (settings_id = 1),
  revision BIGINT NOT NULL CHECK (revision >= 0),
  settings JSONB NOT NULL CHECK (jsonb_typeof(settings) = 'object'),
  updated_by_account_id BIGINT REFERENCES accounts(account_id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO checkout_policy_settings
  (settings_id, revision, settings, updated_by_account_id)
VALUES
  (1, 0, '{
    "payment": {"cashOnDeliveryCurrencies": []},
    "delivery": {
      "immediateEnabled": false,
      "scheduledEnabled": false,
      "timezone": "Asia/Beirut",
      "windows": [],
      "minimumLeadMinutes": null,
      "maximumBookingDays": null
    },
    "customItemPricingPolicy": "block_confirmation"
  }'::jsonb, NULL);

INSERT INTO permissions (screen_key, action_key)
VALUES
  ('admin.checkout.settings', 'view'),
  ('admin.checkout.settings', 'edit')
ON CONFLICT (screen_key, action_key) DO NOTHING;

-- The platform super-admin is the narrow bootstrap authority for this new
-- settings screen. It receives only checkout-settings view/edit grants; it
-- does not grant these actions to other system roles.
INSERT INTO role_permission_grants (role_id, permission_id)
SELECT role.role_id, permission.permission_id
FROM roles AS role
INNER JOIN permissions AS permission
  ON permission.screen_key = 'admin.checkout.settings'
 AND permission.action_key IN ('view', 'edit')
WHERE role.role_key = 'super_admin'
  AND role.is_system_role
ON CONFLICT (role_id, permission_id) DO NOTHING;

-- A screen/action grant is necessary but not sufficient. The singleton is a
-- separate resource scope, only provisioned for accounts that already hold
-- one of its checkout settings grants. New grants require an explicit scope.
INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
SELECT DISTINCT a.account_id, 'checkout.policy.settings', 'global'
FROM accounts AS a
INNER JOIN role_permission_grants AS role_grant
  ON role_grant.role_id = a.role_id
INNER JOIN permissions AS permission
  ON permission.permission_id = role_grant.permission_id
WHERE permission.screen_key = 'admin.checkout.settings'
  AND permission.action_key IN ('view', 'edit')
ON CONFLICT (account_id, resource_key, record_key) DO NOTHING;
