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

CREATE OR REPLACE FUNCTION loyalty_ledger_reject_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'loyalty_ledger_entries is append-only'
    USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER loyalty_ledger_append_only_guard
  BEFORE UPDATE OR DELETE ON loyalty_ledger_entries
  FOR EACH ROW
  EXECUTE FUNCTION loyalty_ledger_reject_mutation();

CREATE TRIGGER loyalty_ledger_no_truncate
  BEFORE TRUNCATE ON loyalty_ledger_entries
  FOR EACH STATEMENT
  EXECUTE FUNCTION loyalty_ledger_reject_mutation();

CREATE OR REPLACE FUNCTION loyalty_program_versions_reject_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF TG_OP = 'DELETE' OR
      OLD.program_version_id IS DISTINCT FROM NEW.program_version_id OR
      OLD.version_number IS DISTINCT FROM NEW.version_number OR
      OLD.configuration IS DISTINCT FROM NEW.configuration OR
      OLD.created_by_account_id IS DISTINCT FROM NEW.created_by_account_id OR
      OLD.created_at IS DISTINCT FROM NEW.created_at THEN
    RAISE EXCEPTION 'loyalty program version snapshots are immutable'
      USING ERRCODE = '55000';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER loyalty_program_versions_immutable_guard
  BEFORE UPDATE OR DELETE ON loyalty_program_versions
  FOR EACH ROW
  EXECUTE FUNCTION loyalty_program_versions_reject_mutation();

CREATE OR REPLACE FUNCTION loyalty_program_versions_no_truncate()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'loyalty_program_versions cannot be truncated'
    USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER loyalty_program_versions_truncate_guard
  BEFORE TRUNCATE ON loyalty_program_versions
  FOR EACH STATEMENT
  EXECUTE FUNCTION loyalty_program_versions_no_truncate();

REVOKE UPDATE, DELETE, TRUNCATE ON loyalty_ledger_entries FROM PUBLIC;
REVOKE DELETE, TRUNCATE ON loyalty_program_versions FROM PUBLIC;
