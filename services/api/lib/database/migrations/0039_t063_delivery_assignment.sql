-- T063 delivery assignment permissions, configurable offer timeout, and
-- persisted offer expiry. No timeout duration is selected by this migration.
ALTER TABLE delivery_units
  ADD COLUMN offer_expires_at TIMESTAMPTZ,
  ADD CONSTRAINT delivery_units_offered_deadline_check
    CHECK (status <> 'offered' OR offer_expires_at IS NOT NULL);

CREATE TABLE delivery_assignment_settings (
  settings_id SMALLINT PRIMARY KEY CHECK (settings_id = 1),
  revision BIGINT NOT NULL DEFAULT 0 CHECK (revision >= 0),
  offer_timeout_seconds BIGINT CHECK (offer_timeout_seconds IS NULL OR
                                      offer_timeout_seconds > 0),
  updated_by_account_id BIGINT REFERENCES accounts (account_id)
    ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO delivery_assignment_settings
  (settings_id, revision, offer_timeout_seconds)
VALUES (1, 0, NULL);

CREATE TABLE delivery_assignment_setting_events (
  event_id BIGSERIAL PRIMARY KEY,
  settings_id SMALLINT NOT NULL
    REFERENCES delivery_assignment_settings (settings_id) ON DELETE RESTRICT,
  revision BIGINT NOT NULL CHECK (revision > 0),
  actor_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  offer_timeout_seconds BIGINT CHECK (offer_timeout_seconds IS NULL OR
                                      offer_timeout_seconds > 0),
  occurred_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (settings_id, revision)
);

CREATE OR REPLACE FUNCTION delivery_assignment_setting_event_reject_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'delivery assignment setting events are append-only'
    USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER delivery_assignment_setting_events_append_only_guard
  BEFORE UPDATE OR DELETE ON delivery_assignment_setting_events
  FOR EACH ROW
  EXECUTE FUNCTION delivery_assignment_setting_event_reject_mutation();

CREATE TRIGGER delivery_assignment_setting_events_no_truncate
  BEFORE TRUNCATE ON delivery_assignment_setting_events
  FOR EACH STATEMENT
  EXECUTE FUNCTION delivery_assignment_setting_event_reject_mutation();

REVOKE UPDATE, DELETE, TRUNCATE
  ON delivery_assignment_setting_events FROM PUBLIC;

INSERT INTO permissions (screen_key, action_key)
VALUES
  ('admin.delivery.assignment', 'edit'),
  ('admin.delivery.assignment.settings', 'view'),
  ('admin.delivery.assignment.settings', 'edit'),
  ('delivery.orders.offers', 'view'),
  ('delivery.orders.offers', 'edit')
ON CONFLICT (screen_key, action_key) DO NOTHING;

-- Dispatch policy/settings management is limited to the existing super-admin
-- bootstrap role; per-order dispatch still requires a separately granted,
-- exact dynamic record scope at request time.
INSERT INTO role_permission_grants (role_id, permission_id)
SELECT role.role_id, permission.permission_id
FROM roles AS role
JOIN permissions AS permission
  ON permission.screen_key IN (
       'admin.delivery.assignment',
       'admin.delivery.assignment.settings'
     )
 AND permission.action_key IN ('view', 'edit')
WHERE role.role_key = 'super_admin' AND role.is_system_role
ON CONFLICT (role_id, permission_id) DO NOTHING;

INSERT INTO role_permission_grants (role_id, permission_id)
SELECT role.role_id, permission.permission_id
FROM roles AS role
JOIN permissions AS permission
  ON permission.screen_key = 'delivery.orders.offers'
 AND permission.action_key IN ('view', 'edit')
WHERE role.role_key = 'delivery' AND role.is_system_role
ON CONFLICT (role_id, permission_id) DO NOTHING;

INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
SELECT DISTINCT account.account_id, 'delivery.assignment.settings', 'global'
FROM accounts AS account
JOIN role_permission_grants AS grant_row
  ON grant_row.role_id = account.role_id
JOIN permissions AS permission
  ON permission.permission_id = grant_row.permission_id
WHERE permission.screen_key = 'admin.delivery.assignment.settings'
  AND permission.action_key IN ('view', 'edit')
ON CONFLICT (account_id, resource_key, record_key) DO NOTHING;
