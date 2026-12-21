ALTER TABLE roles
  ADD COLUMN IF NOT EXISTS is_staff_role BOOLEAN;

UPDATE roles
SET is_staff_role = CASE role_key
  WHEN 'super_admin' THEN TRUE
  WHEN 'admin' THEN TRUE
  WHEN 'supervisor' THEN TRUE
  WHEN 'data_entry' THEN TRUE
  WHEN 'accountant' THEN TRUE
  WHEN 'customer_support' THEN TRUE
  WHEN 'delivery' THEN FALSE
  WHEN 'customer' THEN FALSE
  ELSE FALSE
END
WHERE is_staff_role IS NULL;

ALTER TABLE roles
  ALTER COLUMN is_staff_role SET NOT NULL;

CREATE TABLE IF NOT EXISTS account_credentials (
  account_id BIGINT PRIMARY KEY REFERENCES accounts (account_id),
  username TEXT NOT NULL UNIQUE CHECK (btrim(username) <> ''),
  password_hash TEXT NOT NULL CHECK (btrim(password_hash) <> '')
);

ALTER TABLE account_sessions
  ADD COLUMN IF NOT EXISTS principal_kind TEXT;

-- Existing sessions were created through customer OTP only. Preserve that
-- provenance; never infer employee identity from a mutable role assignment.
UPDATE account_sessions
SET principal_kind = 'customer'
WHERE principal_kind IS NULL;

ALTER TABLE account_sessions
  ALTER COLUMN principal_kind SET NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'account_sessions_principal_kind_check'
      AND conrelid = 'account_sessions'::regclass
  ) THEN
    ALTER TABLE account_sessions
      ADD CONSTRAINT account_sessions_principal_kind_check
      CHECK (principal_kind IN ('customer', 'employee'));
  END IF;
END
$$;

CREATE TABLE IF NOT EXISTS staff_login_attempts (
  attempt_id BIGSERIAL PRIMARY KEY,
  username_hmac BYTEA NOT NULL
    CHECK (octet_length(username_hmac) = 32),
  attempted_at TIMESTAMPTZ NOT NULL
);

CREATE INDEX IF NOT EXISTS staff_login_attempts_username_time_idx
  ON staff_login_attempts (username_hmac, attempted_at DESC);

CREATE INDEX IF NOT EXISTS staff_login_attempts_time_idx
  ON staff_login_attempts (attempted_at);
