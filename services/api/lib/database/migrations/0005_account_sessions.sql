CREATE TABLE IF NOT EXISTS account_sessions (
  session_id BIGSERIAL PRIMARY KEY,
  account_id BIGINT NOT NULL REFERENCES accounts (account_id),
  device_id TEXT,
  token_hash BYTEA NOT NULL UNIQUE
    CHECK (octet_length(token_hash) = 32),
  created_at TIMESTAMPTZ NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  revoked_at TIMESTAMPTZ,
  CHECK (expires_at > created_at)
);

CREATE INDEX IF NOT EXISTS account_sessions_account_created_idx
  ON account_sessions (account_id, created_at DESC);
