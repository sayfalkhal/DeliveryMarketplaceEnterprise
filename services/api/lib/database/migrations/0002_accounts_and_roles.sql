CREATE TABLE IF NOT EXISTS roles (
  role_id BIGSERIAL PRIMARY KEY,
  role_key TEXT NOT NULL UNIQUE CHECK (btrim(role_key) <> ''),
  display_name TEXT NOT NULL CHECK (btrim(display_name) <> ''),
  is_system_role BOOLEAN NOT NULL
);

CREATE TABLE IF NOT EXISTS accounts (
  account_id BIGSERIAL PRIMARY KEY,
  role_id BIGINT NOT NULL REFERENCES roles (role_id),
  status TEXT NOT NULL CHECK (btrim(status) <> '')
);

INSERT INTO roles (role_key, display_name, is_system_role)
VALUES
  ('super_admin', 'Super Admin', TRUE),
  ('admin', 'Admin', TRUE),
  ('supervisor', 'Supervisor', TRUE),
  ('data_entry', 'Data Entry', TRUE),
  ('accountant', 'Accountant', TRUE),
  ('customer_support', 'Customer Support', TRUE),
  ('delivery', 'Delivery', TRUE),
  ('customer', 'Customer', TRUE)
ON CONFLICT (role_key) DO NOTHING;
