ALTER TABLE accounts
  ADD COLUMN IF NOT EXISTS phone_number TEXT NULL
  CHECK (phone_number IS NULL OR btrim(phone_number) <> '');

CREATE UNIQUE INDEX IF NOT EXISTS accounts_phone_number_uq
  ON accounts (phone_number)
  WHERE phone_number IS NOT NULL;

CREATE TABLE IF NOT EXISTS customer_otp_challenges (
  challenge_id BIGSERIAL PRIMARY KEY,
  account_id BIGINT NOT NULL REFERENCES accounts (account_id),
  phone_number TEXT NOT NULL CHECK (btrim(phone_number) <> ''),
  code_hmac BYTEA NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  attempt_count INTEGER NOT NULL CHECK (attempt_count >= 0),
  max_attempts INTEGER NOT NULL CHECK (max_attempts > 0),
  sent_at TIMESTAMPTZ,
  consumed_at TIMESTAMPTZ,
  invalidated_at TIMESTAMPTZ,
  CHECK (attempt_count <= max_attempts)
);

CREATE UNIQUE INDEX IF NOT EXISTS customer_otp_one_open_challenge_per_account_uq
  ON customer_otp_challenges (account_id)
  WHERE consumed_at IS NULL AND invalidated_at IS NULL;
