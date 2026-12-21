CREATE TABLE IF NOT EXISTS audit_events (
  event_id BIGSERIAL PRIMARY KEY,
  actor_account_id BIGINT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  subject_account_id BIGINT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  operation_key TEXT NOT NULL
    CHECK (btrim(operation_key) <> ''),
  occurred_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  result_key TEXT NOT NULL
    CHECK (btrim(result_key) <> '')
);

CREATE INDEX IF NOT EXISTS audit_events_actor_time_idx
  ON audit_events (actor_account_id, occurred_at DESC)
  WHERE actor_account_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS audit_events_subject_time_idx
  ON audit_events (subject_account_id, occurred_at DESC)
  WHERE subject_account_id IS NOT NULL;

CREATE OR REPLACE FUNCTION audit_events_reject_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'audit_events is append-only'
    USING ERRCODE = '55000';
END;
$$;

DROP TRIGGER IF EXISTS audit_events_append_only_guard ON audit_events;
CREATE TRIGGER audit_events_append_only_guard
  BEFORE UPDATE OR DELETE ON audit_events
  FOR EACH ROW
  EXECUTE FUNCTION audit_events_reject_mutation();

DROP TRIGGER IF EXISTS audit_events_no_truncate ON audit_events;
CREATE TRIGGER audit_events_no_truncate
  BEFORE TRUNCATE ON audit_events
  FOR EACH STATEMENT
  EXECUTE FUNCTION audit_events_reject_mutation();

REVOKE UPDATE, DELETE, TRUNCATE ON audit_events FROM PUBLIC;
