CREATE TABLE IF NOT EXISTS permissions (
  permission_id BIGSERIAL PRIMARY KEY,
  screen_key TEXT NOT NULL CHECK (btrim(screen_key) <> ''),
  action_key TEXT NOT NULL CHECK (
    action_key IN ('view', 'add', 'edit', 'delete', 'print')
  ),
  UNIQUE (screen_key, action_key)
);

CREATE TABLE IF NOT EXISTS role_permission_grants (
  role_id BIGINT NOT NULL REFERENCES roles (role_id),
  permission_id BIGINT NOT NULL REFERENCES permissions (permission_id),
  PRIMARY KEY (role_id, permission_id)
);

CREATE TABLE IF NOT EXISTS account_resource_scopes (
  account_id BIGINT NOT NULL REFERENCES accounts (account_id),
  resource_key TEXT NOT NULL CHECK (btrim(resource_key) <> ''),
  record_key TEXT NOT NULL CHECK (btrim(record_key) <> ''),
  PRIMARY KEY (account_id, resource_key, record_key)
);
