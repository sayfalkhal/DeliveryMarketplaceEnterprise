CREATE TABLE loyalty_program_versions (
  program_version_id BIGSERIAL PRIMARY KEY,
  version_number INTEGER NOT NULL UNIQUE CHECK (version_number > 0),
  configuration JSONB NOT NULL
    CHECK (jsonb_typeof(configuration) = 'object'),
  enabled BOOLEAN NOT NULL DEFAULT FALSE,
  created_by_account_id BIGINT NOT NULL REFERENCES accounts (account_id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX loyalty_program_one_enabled_version_uq
  ON loyalty_program_versions (enabled) WHERE enabled;

CREATE TABLE loyalty_customer_balances (
  customer_account_id BIGINT PRIMARY KEY REFERENCES accounts (account_id),
  points_balance BIGINT NOT NULL DEFAULT 0 CHECK (points_balance >= 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE loyalty_ledger_entries (
  loyalty_entry_id BIGSERIAL PRIMARY KEY,
  customer_account_id BIGINT NOT NULL REFERENCES accounts (account_id),
  program_version_id BIGINT NOT NULL
    REFERENCES loyalty_program_versions (program_version_id),
  source_key TEXT NOT NULL
    CHECK (btrim(source_key) <> '' AND length(source_key) <= 128),
  source_reference TEXT NOT NULL
    CHECK (btrim(source_reference) <> '' AND length(source_reference) <= 256),
  event_kind TEXT NOT NULL CHECK (event_kind IN ('earn', 'redeem', 'refund')),
  points_delta BIGINT NOT NULL CHECK (points_delta <> 0),
  balance_after BIGINT NOT NULL CHECK (balance_after >= 0),
  occurred_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (customer_account_id, source_key, source_reference),
  CHECK (
    (event_kind IN ('earn', 'refund') AND points_delta > 0)
    OR (event_kind = 'redeem' AND points_delta < 0)
  )
);

CREATE INDEX loyalty_ledger_customer_history_idx
  ON loyalty_ledger_entries (customer_account_id, loyalty_entry_id DESC);

INSERT INTO permissions (screen_key, action_key)
VALUES
  ('admin.loyalty.programs', 'view'),
  ('admin.loyalty.programs', 'add'),
  ('admin.loyalty.programs', 'edit'),
  ('admin.loyalty.programs', 'approve')
ON CONFLICT (screen_key, action_key) DO NOTHING;
