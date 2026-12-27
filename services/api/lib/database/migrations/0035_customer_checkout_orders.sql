CREATE TABLE customer_checkout_pricing_requests (
  pricing_request_id BIGSERIAL PRIMARY KEY,
  customer_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  customer_cart_version BIGINT NOT NULL CHECK (customer_cart_version >= 0),
  customer_address_id BIGINT NOT NULL
    REFERENCES customer_addresses (address_id) ON DELETE RESTRICT,
  report_currency TEXT NOT NULL CHECK (report_currency IN ('USD', 'LBP')),
  idempotency_key TEXT NOT NULL
    CHECK (length(btrim(idempotency_key)) BETWEEN 1 AND 200),
  request_hash TEXT NOT NULL CHECK (request_hash ~ '^[0-9a-f]{64}$'),
  request_snapshot JSONB NOT NULL
    CHECK (jsonb_typeof(request_snapshot) = 'object'),
  revision BIGINT NOT NULL DEFAULT 0 CHECK (revision >= 0),
  status TEXT NOT NULL DEFAULT 'pending_pricing'
    CHECK (status IN (
      'pending_pricing', 'priced_waiting_for_customer_quote',
      'converted_to_order', 'cancelled'
    )),
  converted_order_id BIGINT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (
    (status = 'converted_to_order' AND converted_order_id IS NOT NULL)
    OR
    (status <> 'converted_to_order' AND converted_order_id IS NULL)
  ),
  UNIQUE (customer_account_id, idempotency_key)
);

CREATE INDEX customer_checkout_pricing_requests_customer_idx
  ON customer_checkout_pricing_requests
    (customer_account_id, created_at DESC, pricing_request_id DESC);
CREATE INDEX customer_checkout_pricing_requests_queue_idx
  ON customer_checkout_pricing_requests (status, created_at, pricing_request_id);

CREATE TABLE customer_checkout_pricing_request_items (
  pricing_request_item_id BIGSERIAL PRIMARY KEY,
  pricing_request_id BIGINT NOT NULL
    REFERENCES customer_checkout_pricing_requests (pricing_request_id)
    ON DELETE RESTRICT,
  custom_line_id BIGINT NOT NULL CHECK (custom_line_id > 0),
  item_snapshot JSONB NOT NULL CHECK (jsonb_typeof(item_snapshot) = 'object'),
  status TEXT NOT NULL DEFAULT 'awaiting_price'
    CHECK (status IN ('awaiting_price', 'priced')),
  unit_price_minor BIGINT CHECK (unit_price_minor > 0),
  currency TEXT CHECK (currency IN ('USD', 'LBP')),
  price_revision BIGINT NOT NULL DEFAULT 0 CHECK (price_revision >= 0),
  priced_by_account_id BIGINT REFERENCES accounts (account_id) ON DELETE RESTRICT,
  priced_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (
    (status = 'awaiting_price' AND unit_price_minor IS NULL AND currency IS NULL
      AND priced_by_account_id IS NULL AND priced_at IS NULL)
    OR
    (status = 'priced' AND unit_price_minor > 0 AND currency IS NOT NULL
      AND priced_by_account_id IS NOT NULL AND priced_at IS NOT NULL)
  ),
  UNIQUE (pricing_request_id, custom_line_id)
);

CREATE INDEX customer_checkout_pricing_request_items_pending_idx
  ON customer_checkout_pricing_request_items
    (pricing_request_id, status, custom_line_id);

CREATE TABLE customer_checkout_pricing_request_item_price_history (
  price_history_id BIGSERIAL PRIMARY KEY,
  pricing_request_item_id BIGINT NOT NULL
    REFERENCES customer_checkout_pricing_request_items
      (pricing_request_item_id) ON DELETE RESTRICT,
  price_revision BIGINT NOT NULL CHECK (price_revision > 0),
  unit_price_minor BIGINT NOT NULL CHECK (unit_price_minor > 0),
  currency TEXT NOT NULL CHECK (currency IN ('USD', 'LBP')),
  priced_by_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  occurred_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (pricing_request_item_id, price_revision)
);

CREATE OR REPLACE FUNCTION checkout_custom_price_history_reject_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'custom pricing history is append-only'
    USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER checkout_custom_price_history_append_only_guard
  BEFORE UPDATE OR DELETE ON customer_checkout_pricing_request_item_price_history
  FOR EACH ROW
  EXECUTE FUNCTION checkout_custom_price_history_reject_mutation();

CREATE TRIGGER checkout_custom_price_history_no_truncate
  BEFORE TRUNCATE ON customer_checkout_pricing_request_item_price_history
  FOR EACH STATEMENT
  EXECUTE FUNCTION checkout_custom_price_history_reject_mutation();

REVOKE UPDATE, DELETE, TRUNCATE
  ON customer_checkout_pricing_request_item_price_history FROM PUBLIC;

ALTER TABLE customer_checkout_quote_context
  ADD COLUMN pricing_request_id BIGINT
    REFERENCES customer_checkout_pricing_requests (pricing_request_id)
    ON DELETE RESTRICT,
  ADD COLUMN pricing_request_revision BIGINT;

ALTER TABLE customer_checkout_quote_context
  ADD CONSTRAINT customer_checkout_quote_context_pricing_revision_check
    CHECK (
      (pricing_request_id IS NULL AND pricing_request_revision IS NULL)
      OR
      (pricing_request_id IS NOT NULL AND pricing_request_revision >= 0)
    );

CREATE TABLE customer_orders (
  order_id BIGSERIAL PRIMARY KEY,
  customer_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  quote_id BIGINT NOT NULL UNIQUE
    REFERENCES quote_snapshots (quote_id) ON DELETE RESTRICT,
  idempotency_key TEXT NOT NULL
    CHECK (length(btrim(idempotency_key)) BETWEEN 1 AND 200),
  request_hash TEXT NOT NULL CHECK (request_hash ~ '^[0-9a-f]{64}$'),
  settings_revision BIGINT NOT NULL CHECK (settings_revision >= 0),
  customer_cart_version BIGINT NOT NULL CHECK (customer_cart_version >= 0),
  customer_address_id BIGINT NOT NULL
    REFERENCES customer_addresses (address_id) ON DELETE RESTRICT,
  pricing_request_id BIGINT
    REFERENCES customer_checkout_pricing_requests (pricing_request_id)
    ON DELETE RESTRICT,
  pricing_request_revision BIGINT,
  snapshot JSONB NOT NULL CHECK (jsonb_typeof(snapshot) = 'object'),
  payment_method TEXT NOT NULL CHECK (payment_method = 'cash_on_delivery'),
  payment_currency TEXT NOT NULL CHECK (payment_currency IN ('USD', 'LBP')),
  payment_status TEXT NOT NULL DEFAULT 'unpaid'
    CHECK (payment_status IN ('unpaid', 'paid', 'refunded')),
  delivery_mode TEXT NOT NULL CHECK (delivery_mode IN ('immediate', 'scheduled')),
  delivery_at_utc TIMESTAMPTZ,
  delivery_at_local TIMESTAMP WITHOUT TIME ZONE,
  delivery_timezone TEXT NOT NULL CHECK (delivery_timezone = 'Asia/Beirut'),
  status TEXT NOT NULL DEFAULT 'confirmed',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (
    (delivery_mode = 'immediate' AND delivery_at_utc IS NULL
      AND delivery_at_local IS NULL)
    OR
    (delivery_mode = 'scheduled' AND delivery_at_utc IS NOT NULL
      AND delivery_at_local IS NOT NULL)
  ),
  CHECK (
    (pricing_request_id IS NULL AND pricing_request_revision IS NULL)
    OR
    (pricing_request_id IS NOT NULL AND pricing_request_revision >= 0)
  ),
  UNIQUE (customer_account_id, idempotency_key)
);

ALTER TABLE customer_checkout_pricing_requests
  ADD CONSTRAINT customer_checkout_pricing_requests_order_fk
  FOREIGN KEY (converted_order_id) REFERENCES customer_orders (order_id)
  ON DELETE RESTRICT;

CREATE INDEX customer_orders_customer_history_idx
  ON customer_orders (customer_account_id, created_at DESC, order_id DESC);

CREATE TABLE delivery_units (
  delivery_unit_id BIGSERIAL PRIMARY KEY,
  order_id BIGINT NOT NULL UNIQUE
    REFERENCES customer_orders (order_id) ON DELETE RESTRICT,
  unit_number INTEGER NOT NULL DEFAULT 1 CHECK (unit_number = 1),
  status TEXT NOT NULL DEFAULT 'available',
  snapshot JSONB NOT NULL CHECK (jsonb_typeof(snapshot) = 'object'),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX delivery_units_available_idx
  ON delivery_units (status, created_at, delivery_unit_id);

CREATE TABLE customer_order_events (
  order_event_id BIGSERIAL PRIMARY KEY,
  order_id BIGINT NOT NULL
    REFERENCES customer_orders (order_id) ON DELETE RESTRICT,
  event_key TEXT NOT NULL CHECK (btrim(event_key) <> ''),
  event_kind TEXT NOT NULL CHECK (event_kind = 'confirmed'),
  actor_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  event_snapshot JSONB NOT NULL
    CHECK (jsonb_typeof(event_snapshot) = 'object'),
  occurred_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (order_id, event_key)
);

CREATE INDEX customer_order_events_history_idx
  ON customer_order_events (order_id, occurred_at, order_event_id);

CREATE TABLE first_order_promotion_reservations (
  reservation_id BIGSERIAL PRIMARY KEY,
  customer_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  first_order_eligibility_key TEXT NOT NULL
    CHECK (btrim(first_order_eligibility_key) <> ''),
  order_id BIGINT NOT NULL
    REFERENCES customer_orders (order_id) ON DELETE RESTRICT,
  status TEXT NOT NULL DEFAULT 'reserved'
    CHECK (status IN ('reserved', 'consumed', 'released')),
  reserved_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  consumed_at TIMESTAMPTZ,
  released_at TIMESTAMPTZ,
  release_event_key TEXT,
  CHECK (
    (status = 'reserved' AND consumed_at IS NULL AND released_at IS NULL)
    OR
    (status = 'consumed' AND consumed_at IS NOT NULL AND released_at IS NULL)
    OR
    (status = 'released' AND consumed_at IS NULL AND released_at IS NOT NULL
      AND release_event_key IS NOT NULL)
  ),
  UNIQUE (order_id, first_order_eligibility_key)
);

CREATE UNIQUE INDEX first_order_promotion_reservations_active_unique
  ON first_order_promotion_reservations
    (customer_account_id, first_order_eligibility_key)
  WHERE status IN ('reserved', 'consumed');

CREATE TABLE first_order_promotion_reservation_events (
  reservation_event_id BIGSERIAL PRIMARY KEY,
  reservation_id BIGINT NOT NULL
    REFERENCES first_order_promotion_reservations (reservation_id)
    ON DELETE RESTRICT,
  event_key TEXT NOT NULL CHECK (btrim(event_key) <> ''),
  event_kind TEXT NOT NULL CHECK (event_kind IN ('reserved', 'consumed', 'released')),
  trusted_source TEXT NOT NULL CHECK (btrim(trusted_source) <> ''),
  occurred_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (reservation_id, event_key)
);

CREATE OR REPLACE FUNCTION customer_order_reject_snapshot_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.customer_account_id IS DISTINCT FROM OLD.customer_account_id
    OR NEW.quote_id IS DISTINCT FROM OLD.quote_id
    OR NEW.idempotency_key IS DISTINCT FROM OLD.idempotency_key
    OR NEW.request_hash IS DISTINCT FROM OLD.request_hash
    OR NEW.settings_revision IS DISTINCT FROM OLD.settings_revision
    OR NEW.customer_cart_version IS DISTINCT FROM OLD.customer_cart_version
    OR NEW.customer_address_id IS DISTINCT FROM OLD.customer_address_id
    OR NEW.pricing_request_id IS DISTINCT FROM OLD.pricing_request_id
    OR NEW.pricing_request_revision IS DISTINCT FROM OLD.pricing_request_revision
    OR NEW.snapshot IS DISTINCT FROM OLD.snapshot
    OR NEW.payment_method IS DISTINCT FROM OLD.payment_method
    OR NEW.payment_currency IS DISTINCT FROM OLD.payment_currency
    OR NEW.delivery_mode IS DISTINCT FROM OLD.delivery_mode
    OR NEW.delivery_at_utc IS DISTINCT FROM OLD.delivery_at_utc
    OR NEW.delivery_at_local IS DISTINCT FROM OLD.delivery_at_local
    OR NEW.delivery_timezone IS DISTINCT FROM OLD.delivery_timezone
    OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'customer order snapshot is immutable'
      USING ERRCODE = '55000';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER customer_orders_immutable_snapshot_guard
  BEFORE UPDATE ON customer_orders
  FOR EACH ROW
  EXECUTE FUNCTION customer_order_reject_snapshot_mutation();

CREATE OR REPLACE FUNCTION customer_order_event_reject_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'customer order events are append-only'
    USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER customer_order_events_append_only_guard
  BEFORE UPDATE OR DELETE ON customer_order_events
  FOR EACH ROW
  EXECUTE FUNCTION customer_order_event_reject_mutation();

CREATE TRIGGER customer_order_events_no_truncate
  BEFORE TRUNCATE ON customer_order_events
  FOR EACH STATEMENT
  EXECUTE FUNCTION customer_order_event_reject_mutation();

REVOKE UPDATE, DELETE, TRUNCATE ON customer_order_events FROM PUBLIC;

INSERT INTO permissions (screen_key, action_key)
VALUES
  ('admin.checkout.custom_item_prices', 'view'),
  ('admin.checkout.custom_item_prices', 'edit'),
  ('delivery.orders.available', 'view')
ON CONFLICT (screen_key, action_key) DO NOTHING;

-- Only the platform super-admin receives the new global pricing queue scope
-- and actions at bootstrap. Further access requires explicit role grants.
INSERT INTO role_permission_grants (role_id, permission_id)
SELECT role.role_id, permission.permission_id
FROM roles AS role
INNER JOIN permissions AS permission
  ON permission.screen_key = 'admin.checkout.custom_item_prices'
 AND permission.action_key IN ('view', 'edit')
WHERE role.role_key = 'super_admin'
  AND role.is_system_role
ON CONFLICT (role_id, permission_id) DO NOTHING;

INSERT INTO account_resource_scopes (account_id, resource_key, record_key)
SELECT DISTINCT account.account_id,
       'checkout.pending_pricing_request', 'queue'
FROM accounts AS account
INNER JOIN role_permission_grants AS grant_row
  ON grant_row.role_id = account.role_id
INNER JOIN permissions AS permission
  ON permission.permission_id = grant_row.permission_id
WHERE permission.screen_key = 'admin.checkout.custom_item_prices'
  AND permission.action_key IN ('view', 'edit')
ON CONFLICT (account_id, resource_key, record_key) DO NOTHING;

-- Delivery access is permission and resource scoped. No default role receives
-- this grant or an available-orders queue scope.
