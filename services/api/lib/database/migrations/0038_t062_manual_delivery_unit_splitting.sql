-- T062: explicitly authorized, manually planned delivery-unit splitting.
-- The setting is revisioned and disabled by default. Allocations preserve the
-- immutable order snapshot line identity and quantity; no routing or fee policy
-- is inferred from store/branch metadata.

CREATE TABLE delivery_unit_split_settings (
  settings_id SMALLINT PRIMARY KEY CHECK (settings_id = 1),
  revision BIGINT NOT NULL DEFAULT 0 CHECK (revision >= 0),
  enabled BOOLEAN NOT NULL DEFAULT FALSE,
  updated_by_account_id BIGINT REFERENCES accounts (account_id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO delivery_unit_split_settings (settings_id, revision, enabled)
VALUES (1, 0, FALSE);

INSERT INTO permissions (screen_key, action_key)
VALUES
  ('admin.delivery_unit.split.settings', 'view'),
  ('admin.delivery_unit.split.settings', 'edit'),
  ('admin.delivery_unit.split', 'edit')
ON CONFLICT (screen_key, action_key) DO NOTHING;

-- Only the super-admin gets the initial singleton-settings grants and scope.
-- Per-order split permission and scope must be granted explicitly per account.
INSERT INTO role_permission_grants (role_id, permission_id)
SELECT role.role_id, permission.permission_id
FROM roles AS role
JOIN permissions AS permission
  ON permission.screen_key = 'admin.delivery_unit.split.settings'
 AND permission.action_key IN ('view', 'edit')
WHERE role.role_key = 'super_admin' AND role.is_system_role
ON CONFLICT (role_id, permission_id) DO NOTHING;

-- Super-admin is the bootstrap role for the operation. It still needs the
-- separate, exact per-order resource scope checked in the transaction.
INSERT INTO role_permission_grants (role_id, permission_id)
SELECT role.role_id, permission.permission_id
FROM roles AS role
JOIN permissions AS permission
  ON permission.screen_key = 'admin.delivery_unit.split'
 AND permission.action_key = 'edit'
WHERE role.role_key = 'super_admin' AND role.is_system_role
ON CONFLICT (role_id, permission_id) DO NOTHING;

INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
SELECT DISTINCT account.account_id, 'delivery.unit.split.settings', 'global'
FROM accounts AS account
JOIN role_permission_grants AS role_grant
  ON role_grant.role_id = account.role_id
JOIN permissions AS permission
  ON permission.permission_id = role_grant.permission_id
WHERE permission.screen_key = 'admin.delivery_unit.split.settings'
  AND permission.action_key IN ('view', 'edit')
ON CONFLICT (account_id, resource_key, record_key) DO NOTHING;

ALTER TABLE delivery_units
  ADD COLUMN supersedes_delivery_unit_id BIGINT,
  ADD CONSTRAINT delivery_units_supersedes_not_self_check
    CHECK (supersedes_delivery_unit_id IS NULL OR
           supersedes_delivery_unit_id <> delivery_unit_id),
  ADD CONSTRAINT delivery_units_supersedes_same_order_fk
    FOREIGN KEY (supersedes_delivery_unit_id, order_id)
    REFERENCES delivery_units (delivery_unit_id, order_id) ON DELETE RESTRICT;

CREATE INDEX delivery_units_supersedes_idx
  ON delivery_units (supersedes_delivery_unit_id)
  WHERE supersedes_delivery_unit_id IS NOT NULL;

CREATE TABLE delivery_unit_lines (
  delivery_unit_line_id BIGSERIAL PRIMARY KEY,
  delivery_unit_id BIGINT NOT NULL,
  order_id BIGINT NOT NULL,
  source_line_key TEXT NOT NULL
    CHECK (source_line_key ~ '^(catalog|custom):[1-9][0-9]*$'),
  quantity INTEGER NOT NULL CHECK (quantity > 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  FOREIGN KEY (delivery_unit_id, order_id)
    REFERENCES delivery_units (delivery_unit_id, order_id) ON DELETE RESTRICT,
  UNIQUE (delivery_unit_id, source_line_key)
);

CREATE INDEX delivery_unit_lines_order_idx
  ON delivery_unit_lines (order_id, source_line_key, delivery_unit_id);

-- Preserve the exact first-unit line allocation for all B06/B07 orders.
INSERT INTO delivery_unit_lines
  (delivery_unit_id, order_id, source_line_key, quantity)
SELECT unit.delivery_unit_id, unit.order_id,
       'catalog:' || (line.value ->> 'cartLineId'),
       (line.value ->> 'quantity')::INTEGER
FROM delivery_units AS unit
JOIN customer_orders AS orders ON orders.order_id = unit.order_id
CROSS JOIN LATERAL jsonb_array_elements(
  CASE WHEN jsonb_typeof(orders.snapshot #> '{cart,lines}') = 'array'
    THEN orders.snapshot #> '{cart,lines}' ELSE '[]'::JSONB END
) AS line(value)
WHERE line.value ->> 'cartLineId' ~ '^[1-9][0-9]*$'
  AND line.value ->> 'quantity' ~ '^[1-9][0-9]*$'
ON CONFLICT (delivery_unit_id, source_line_key) DO NOTHING;

INSERT INTO delivery_unit_lines
  (delivery_unit_id, order_id, source_line_key, quantity)
SELECT unit.delivery_unit_id, unit.order_id,
       'custom:' || (line.value ->> 'customLineId'),
       (line.value ->> 'quantity')::INTEGER
FROM delivery_units AS unit
JOIN customer_orders AS orders ON orders.order_id = unit.order_id
CROSS JOIN LATERAL jsonb_array_elements(
  CASE WHEN jsonb_typeof(orders.snapshot #> '{cart,customLines}') = 'array'
    THEN orders.snapshot #> '{cart,customLines}' ELSE '[]'::JSONB END
) AS line(value)
WHERE line.value ->> 'customLineId' ~ '^[1-9][0-9]*$'
  AND line.value ->> 'quantity' ~ '^[1-9][0-9]*$'
ON CONFLICT (delivery_unit_id, source_line_key) DO NOTHING;

CREATE TABLE delivery_unit_split_operations (
  split_operation_id BIGSERIAL PRIMARY KEY,
  order_id BIGINT NOT NULL
    REFERENCES customer_orders (order_id) ON DELETE RESTRICT,
  source_delivery_unit_id BIGINT NOT NULL,
  actor_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  idempotency_key TEXT NOT NULL
    CHECK (length(btrim(idempotency_key)) BETWEEN 1 AND 200),
  request_hash TEXT NOT NULL CHECK (request_hash ~ '^[0-9a-f]{64}$'),
  split_reference TEXT NOT NULL CHECK (btrim(split_reference) <> ''),
  result_snapshot JSONB NOT NULL
    CHECK (jsonb_typeof(result_snapshot) = 'object'),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  FOREIGN KEY (source_delivery_unit_id, order_id)
    REFERENCES delivery_units (delivery_unit_id, order_id) ON DELETE RESTRICT,
  UNIQUE (order_id, actor_account_id, idempotency_key),
  UNIQUE (order_id, split_reference)
);

CREATE INDEX delivery_unit_split_operations_order_idx
  ON delivery_unit_split_operations (order_id, created_at, split_operation_id);

CREATE OR REPLACE FUNCTION delivery_unit_split_reject_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'delivery unit split history is append-only'
    USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER delivery_unit_lines_append_only_guard
  BEFORE UPDATE OR DELETE ON delivery_unit_lines
  FOR EACH ROW EXECUTE FUNCTION delivery_unit_split_reject_mutation();
CREATE TRIGGER delivery_unit_lines_no_truncate
  BEFORE TRUNCATE ON delivery_unit_lines
  FOR EACH STATEMENT EXECUTE FUNCTION delivery_unit_split_reject_mutation();
CREATE TRIGGER delivery_unit_split_operations_append_only_guard
  BEFORE UPDATE OR DELETE ON delivery_unit_split_operations
  FOR EACH ROW EXECUTE FUNCTION delivery_unit_split_reject_mutation();
CREATE TRIGGER delivery_unit_split_operations_no_truncate
  BEFORE TRUNCATE ON delivery_unit_split_operations
  FOR EACH STATEMENT EXECUTE FUNCTION delivery_unit_split_reject_mutation();

REVOKE UPDATE, DELETE, TRUNCATE ON delivery_unit_lines FROM PUBLIC;
REVOKE UPDATE, DELETE, TRUNCATE ON delivery_unit_split_operations FROM PUBLIC;

-- T061's initial-unit event trigger remains the source of the creation event.
-- For T062 it records the real staff actor and the specific manual-split action.
CREATE OR REPLACE FUNCTION customer_order_record_initial_delivery_unit()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
  customer_id BIGINT;
  actor_id BIGINT;
  actor_kind_value TEXT;
  operation_key_value TEXT;
BEGIN
  IF NEW.status <> 'available' THEN
    RETURN NEW;
  END IF;

  SELECT customer_account_id INTO STRICT customer_id
  FROM customer_orders WHERE order_id = NEW.order_id;

  IF nullif(current_setting('app.delivery_unit_actor_account_id', TRUE), '') IS NULL THEN
    IF EXISTS (
      SELECT 1 FROM delivery_units
      WHERE order_id = NEW.order_id AND delivery_unit_id <> NEW.delivery_unit_id
    ) THEN
      RAISE EXCEPTION 'delivery unit creation requires an explicit actor context';
    END IF;
    actor_id := customer_id;
    actor_kind_value := 'customer';
    operation_key_value := 'checkout-create-unit';
  ELSE
    actor_id := current_setting('app.delivery_unit_actor_account_id', TRUE)::BIGINT;
    actor_kind_value := coalesce(
      nullif(current_setting('app.delivery_unit_actor_kind', TRUE), ''),
      'authorized_service'
    );
    operation_key_value := coalesce(
      nullif(current_setting('app.delivery_unit_operation_key', TRUE), ''),
      'checkout-create-unit'
    );
  END IF;

  INSERT INTO customer_order_events
    (order_id, event_key, event_kind, actor_account_id, event_snapshot,
     delivery_unit_id, occurred_at, actor_kind, to_status, operation_key,
     unit_version, order_version, aggregate_to_status)
  SELECT NEW.order_id,
         'delivery-unit:' || NEW.delivery_unit_id || ':available',
         'unit_available',
         actor_id,
         jsonb_build_object(
           'deliveryUnitId', NEW.delivery_unit_id,
           'unitNumber', NEW.unit_number,
           'status', NEW.status,
           'isActive', NEW.is_active,
           'actorKind', actor_kind_value,
           'operationKey', operation_key_value
         ),
         NEW.delivery_unit_id,
         NEW.created_at,
         actor_kind_value,
         NEW.status,
         operation_key_value,
         NEW.state_version,
         orders.execution_version,
         'confirmed'
  FROM customer_orders AS orders
  WHERE orders.order_id = NEW.order_id
  ON CONFLICT (order_id, event_key) DO NOTHING;

  RETURN NEW;
END;
$$;
