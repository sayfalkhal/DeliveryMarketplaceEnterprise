-- T065 stores immutable, versioned server-priced purchase-change proposals and
-- the customer's one-time decision for each proposal revision. The original
-- confirmed order snapshot remains untouched; prices live in the referenced
-- B05 quote snapshot and the proposal's evidence snapshot.

CREATE TABLE customer_purchase_change_proposals (
  proposal_id BIGSERIAL PRIMARY KEY,
  order_id BIGINT NOT NULL
    REFERENCES customer_orders (order_id) ON DELETE RESTRICT,
  delivery_unit_id BIGINT NOT NULL,
  proposal_revision BIGINT NOT NULL CHECK (proposal_revision > 0),
  actor_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  event_key TEXT NOT NULL
    CHECK (length(btrim(event_key)) BETWEEN 1 AND 200),
  request_hash TEXT NOT NULL CHECK (request_hash ~ '^[0-9a-f]{64}$'),
  operation_reference TEXT NOT NULL
    CHECK (length(btrim(operation_reference)) BETWEEN 1 AND 200),
  base_order_version BIGINT NOT NULL CHECK (base_order_version >= 0),
  base_unit_version BIGINT NOT NULL CHECK (base_unit_version >= 0),
  actual_revisions JSONB NOT NULL
    CHECK (jsonb_typeof(actual_revisions) = 'object'),
  change_snapshot JSONB NOT NULL
    CHECK (jsonb_typeof(change_snapshot) = 'object'),
  quote_id BIGINT NOT NULL
    REFERENCES quote_snapshots (quote_id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  FOREIGN KEY (delivery_unit_id, order_id)
    REFERENCES delivery_units (delivery_unit_id, order_id) ON DELETE RESTRICT,
  UNIQUE (order_id, delivery_unit_id, proposal_revision),
  UNIQUE (order_id, actor_account_id, event_key)
);

CREATE INDEX customer_purchase_change_proposals_unit_history_idx
  ON customer_purchase_change_proposals
    (delivery_unit_id, proposal_revision DESC, proposal_id DESC);

CREATE TABLE customer_purchase_change_decision_events (
  decision_event_id BIGSERIAL PRIMARY KEY,
  proposal_id BIGINT NOT NULL
    REFERENCES customer_purchase_change_proposals (proposal_id)
    ON DELETE RESTRICT,
  actor_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  expected_proposal_revision BIGINT NOT NULL
    CHECK (expected_proposal_revision > 0),
  decision TEXT NOT NULL CHECK (decision IN ('approved', 'rejected')),
  event_key TEXT NOT NULL
    CHECK (length(btrim(event_key)) BETWEEN 1 AND 200),
  request_hash TEXT NOT NULL CHECK (request_hash ~ '^[0-9a-f]{64}$'),
  operation_reference TEXT NOT NULL
    CHECK (length(btrim(operation_reference)) BETWEEN 1 AND 200),
  occurred_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (proposal_id),
  UNIQUE (proposal_id, actor_account_id, event_key)
);

CREATE INDEX customer_purchase_change_decisions_actor_history_idx
  ON customer_purchase_change_decision_events
    (actor_account_id, occurred_at, decision_event_id);

CREATE OR REPLACE FUNCTION customer_purchase_change_reject_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'customer purchase change history is append-only'
    USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER customer_purchase_change_proposals_append_only_guard
  BEFORE UPDATE OR DELETE ON customer_purchase_change_proposals
  FOR EACH ROW EXECUTE FUNCTION customer_purchase_change_reject_mutation();

CREATE TRIGGER customer_purchase_change_proposals_no_truncate
  BEFORE TRUNCATE ON customer_purchase_change_proposals
  FOR EACH STATEMENT EXECUTE FUNCTION customer_purchase_change_reject_mutation();

CREATE TRIGGER customer_purchase_change_decisions_append_only_guard
  BEFORE UPDATE OR DELETE ON customer_purchase_change_decision_events
  FOR EACH ROW EXECUTE FUNCTION customer_purchase_change_reject_mutation();

CREATE TRIGGER customer_purchase_change_decisions_no_truncate
  BEFORE TRUNCATE ON customer_purchase_change_decision_events
  FOR EACH STATEMENT EXECUTE FUNCTION customer_purchase_change_reject_mutation();

REVOKE UPDATE, DELETE, TRUNCATE
  ON customer_purchase_change_proposals FROM PUBLIC;
REVOKE UPDATE, DELETE, TRUNCATE
  ON customer_purchase_change_decision_events FROM PUBLIC;
