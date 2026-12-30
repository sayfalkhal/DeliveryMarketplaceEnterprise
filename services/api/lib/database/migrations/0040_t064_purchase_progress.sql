-- T064 records delivery-courier branch visits and observed item actuals.
-- Confirmed customer order and unit snapshots remain immutable. This schema
-- stores observations only; customer approval and purchase completion belong
-- to T065/T066.

CREATE TABLE delivery_unit_purchase_progress_events (
  event_id BIGSERIAL PRIMARY KEY,
  order_id BIGINT NOT NULL,
  delivery_unit_id BIGINT NOT NULL,
  actor_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  event_kind TEXT NOT NULL CHECK (event_kind IN ('branch_visit', 'line_actual')),
  event_key TEXT NOT NULL
    CHECK (length(btrim(event_key)) BETWEEN 1 AND 200),
  request_hash TEXT NOT NULL CHECK (request_hash ~ '^[0-9a-f]{64}$'),
  operation_reference TEXT NOT NULL
    CHECK (length(btrim(operation_reference)) BETWEEN 1 AND 200),
  branch_id BIGINT NOT NULL CHECK (branch_id > 0),
  source_line_key TEXT
    CHECK (source_line_key IS NULL OR
           source_line_key ~ '^(catalog|custom):[1-9][0-9]*$'),
  line_revision BIGINT CHECK (line_revision IS NULL OR line_revision > 0),
  actual_quantity BIGINT CHECK (actual_quantity IS NULL OR actual_quantity >= 0),
  actual_unit_price_minor BIGINT
    CHECK (actual_unit_price_minor IS NULL OR actual_unit_price_minor >= 0),
  currency TEXT CHECK (currency IS NULL OR currency IN ('USD', 'LBP')),
  event_snapshot JSONB NOT NULL DEFAULT '{}'::JSONB
    CHECK (jsonb_typeof(event_snapshot) = 'object'),
  occurred_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  FOREIGN KEY (delivery_unit_id, order_id)
    REFERENCES delivery_units (delivery_unit_id, order_id) ON DELETE RESTRICT,
  UNIQUE (order_id, actor_account_id, event_key),
  UNIQUE (delivery_unit_id, source_line_key, line_revision),
  CHECK (
    (event_kind = 'branch_visit' AND source_line_key IS NULL AND
     line_revision IS NULL AND actual_quantity IS NULL AND
     actual_unit_price_minor IS NULL AND currency IS NULL)
    OR
    (event_kind = 'line_actual' AND source_line_key IS NOT NULL AND
     line_revision IS NOT NULL AND actual_quantity IS NOT NULL AND
     ((actual_quantity = 0 AND actual_unit_price_minor IS NULL AND currency IS NULL)
       OR
      (actual_quantity > 0 AND actual_unit_price_minor IS NOT NULL AND
       currency IS NOT NULL)))
  )
);

CREATE INDEX delivery_unit_purchase_progress_events_unit_idx
  ON delivery_unit_purchase_progress_events
    (delivery_unit_id, occurred_at, event_id);

CREATE INDEX delivery_unit_purchase_progress_events_latest_actual_idx
  ON delivery_unit_purchase_progress_events
    (delivery_unit_id, source_line_key, line_revision DESC)
  WHERE event_kind = 'line_actual';

CREATE OR REPLACE FUNCTION delivery_unit_purchase_progress_reject_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'delivery unit purchase progress history is append-only'
    USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER delivery_unit_purchase_progress_append_only_guard
  BEFORE UPDATE OR DELETE ON delivery_unit_purchase_progress_events
  FOR EACH ROW EXECUTE FUNCTION delivery_unit_purchase_progress_reject_mutation();

CREATE TRIGGER delivery_unit_purchase_progress_no_truncate
  BEFORE TRUNCATE ON delivery_unit_purchase_progress_events
  FOR EACH STATEMENT EXECUTE FUNCTION delivery_unit_purchase_progress_reject_mutation();

REVOKE UPDATE, DELETE, TRUNCATE
  ON delivery_unit_purchase_progress_events FROM PUBLIC;

INSERT INTO permissions (screen_key, action_key)
VALUES
  ('delivery.orders.purchase_progress', 'view'),
  ('delivery.orders.purchase_progress', 'edit')
ON CONFLICT (screen_key, action_key) DO NOTHING;

INSERT INTO role_permission_grants (role_id, permission_id)
SELECT role.role_id, permission.permission_id
FROM roles AS role
JOIN permissions AS permission
  ON permission.screen_key = 'delivery.orders.purchase_progress'
 AND permission.action_key IN ('view', 'edit')
WHERE role.role_key = 'delivery' AND role.is_system_role
ON CONFLICT (role_id, permission_id) DO NOTHING;
