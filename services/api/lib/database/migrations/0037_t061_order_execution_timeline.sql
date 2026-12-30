-- T061: versioned unit transitions and an order state derived from active units.
-- Initial checkout still creates one available unit; T062 owns any splitting.
ALTER TABLE customer_orders
  ADD COLUMN execution_version BIGINT NOT NULL DEFAULT 0
    CHECK (execution_version >= 0);

ALTER TABLE delivery_units
  DROP CONSTRAINT delivery_units_order_id_key,
  DROP CONSTRAINT delivery_units_unit_number_check,
  ADD CONSTRAINT delivery_units_unit_number_positive_check
    CHECK (unit_number > 0),
  ADD CONSTRAINT delivery_units_order_unit_number_unique
    UNIQUE (order_id, unit_number);

ALTER TABLE delivery_units
  ADD COLUMN state_version BIGINT NOT NULL DEFAULT 0
    CHECK (state_version >= 0),
  ADD COLUMN is_active BOOLEAN NOT NULL DEFAULT TRUE,
  ADD COLUMN offered_to_account_id BIGINT
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  ADD COLUMN offer_reference TEXT,
  ADD COLUMN assigned_to_account_id BIGINT
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  ADD COLUMN assignment_reference TEXT,
  ADD CONSTRAINT delivery_units_status_check
    CHECK (status IN (
      'available', 'offered', 'accepted', 'purchasing', 'purchased',
      'delivered', 'closed', 'superseded', 'cancelled'
    )),
  ADD CONSTRAINT delivery_units_active_superseded_check
    CHECK ((status = 'superseded') = (NOT is_active)),
  ADD CONSTRAINT delivery_units_offer_target_check
    CHECK (status <> 'offered' OR
      (offered_to_account_id IS NOT NULL AND
       offer_reference IS NOT NULL AND btrim(offer_reference) <> '')),
  ADD CONSTRAINT delivery_units_assignment_target_check
    CHECK (status NOT IN ('accepted', 'purchasing', 'purchased', 'delivered', 'closed') OR
      (assigned_to_account_id IS NOT NULL AND
       assignment_reference IS NOT NULL AND btrim(assignment_reference) <> ''));

ALTER TABLE delivery_units
  ADD CONSTRAINT delivery_units_event_reference_unique
    UNIQUE (delivery_unit_id, order_id);

ALTER TABLE customer_order_events
  DROP CONSTRAINT customer_order_events_event_kind_check,
  ADD COLUMN delivery_unit_id BIGINT,
  ADD COLUMN actor_kind TEXT,
  ADD COLUMN authorization_reference TEXT,
  ADD COLUMN from_status TEXT,
  ADD COLUMN to_status TEXT,
  ADD COLUMN operation_key TEXT,
  ADD COLUMN request_hash TEXT,
  ADD COLUMN operation_reference TEXT,
  ADD COLUMN unit_version BIGINT,
  ADD COLUMN order_version BIGINT,
  ADD COLUMN aggregate_from_status TEXT,
  ADD COLUMN aggregate_to_status TEXT;

ALTER TABLE customer_order_events
  ADD CONSTRAINT customer_order_events_unit_order_fk
    FOREIGN KEY (delivery_unit_id, order_id)
    REFERENCES delivery_units (delivery_unit_id, order_id) ON DELETE RESTRICT,
  ADD CONSTRAINT customer_order_events_event_kind_check
    CHECK (event_kind IN ('confirmed', 'unit_available', 'unit_transition',
                          'unit_superseded', 'unit_cancelled')),
  ADD CONSTRAINT customer_order_events_unit_kind_check
    CHECK (
      (event_kind = 'confirmed' AND delivery_unit_id IS NULL)
      OR (event_kind <> 'confirmed' AND delivery_unit_id IS NOT NULL)
    ),
  ADD CONSTRAINT customer_order_events_transition_fields_check
    CHECK (
      (event_kind = 'unit_transition' AND
       actor_kind IS NOT NULL AND
       actor_kind IN ('assignment_service', 'courier', 'closure_service') AND
       authorization_reference IS NOT NULL AND
       btrim(authorization_reference) <> '' AND
       from_status IS NOT NULL AND to_status IS NOT NULL AND
       operation_key IS NOT NULL AND
       operation_key IN ('offer', 'acceptOffer', 'rejectOffer', 'expireOffer',
                         'reportUnavailable', 'startPurchase', 'markPurchased',
                         'markDelivered', 'close') AND
       request_hash IS NOT NULL AND btrim(request_hash) <> '' AND
       unit_version IS NOT NULL AND order_version IS NOT NULL AND
       aggregate_from_status IS NOT NULL AND aggregate_to_status IS NOT NULL)
      OR
      (event_kind IN ('unit_superseded', 'unit_cancelled') AND
       actor_kind IS NOT NULL AND btrim(actor_kind) <> '' AND
       authorization_reference IS NOT NULL AND
       btrim(authorization_reference) <> '' AND
       from_status IS NOT NULL AND to_status IS NOT NULL AND
       operation_key IS NOT NULL AND btrim(operation_key) <> '' AND
       request_hash IS NOT NULL AND btrim(request_hash) <> '' AND
       unit_version IS NOT NULL AND order_version IS NOT NULL AND
       aggregate_from_status IS NOT NULL AND aggregate_to_status IS NOT NULL)
      OR event_kind IN ('confirmed', 'unit_available')
    );

-- Preserve the checkout confirmation event with explicit initial state metadata.
UPDATE customer_order_events
SET actor_kind = 'customer',
    to_status = 'confirmed',
    operation_key = 'checkout-confirmed',
    order_version = 0
WHERE event_kind = 'confirmed';

CREATE INDEX customer_order_events_unit_history_idx
  ON customer_order_events (delivery_unit_id, occurred_at, order_event_id)
  WHERE delivery_unit_id IS NOT NULL;

-- Backfill the initial unit event for B06 orders. The event key is stable, so
-- repeated migration execution through the migration runner cannot duplicate it.
INSERT INTO customer_order_events
  (order_id, event_key, event_kind, actor_account_id, event_snapshot,
   delivery_unit_id, occurred_at, actor_kind, to_status, operation_key,
   unit_version, order_version, aggregate_to_status)
SELECT unit.order_id,
       'delivery-unit:' || unit.delivery_unit_id || ':available',
       'unit_available',
       orders.customer_account_id,
       jsonb_build_object(
         'deliveryUnitId', unit.delivery_unit_id,
         'unitNumber', unit.unit_number,
         'status', unit.status,
         'isActive', unit.is_active,
         'actorKind', 'customer'
       ),
       unit.delivery_unit_id,
       unit.created_at,
       'customer',
       unit.status,
       'checkout-create-unit',
       unit.state_version,
       orders.execution_version,
       'confirmed'
FROM delivery_units AS unit
JOIN customer_orders AS orders ON orders.order_id = unit.order_id
WHERE unit.status = 'available'
ON CONFLICT (order_id, event_key) DO NOTHING;

CREATE OR REPLACE FUNCTION customer_order_record_initial_delivery_unit()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
  customer_id BIGINT;
  actor_id BIGINT;
  actor_kind_value TEXT;
BEGIN
  IF NEW.status <> 'available' THEN
    RETURN NEW;
  END IF;

  SELECT customer_account_id INTO STRICT customer_id
  FROM customer_orders WHERE order_id = NEW.order_id;

  -- Checkout's first unit is attributed to its real customer. Any later unit
  -- (e.g. a T062 split) must set this transaction-local value to the real
  -- authorized actor; never silently attribute administrative work to the
  -- customer who originally checked out.
  IF nullif(current_setting('app.delivery_unit_actor_account_id', TRUE), '') IS NULL THEN
    IF EXISTS (
      SELECT 1 FROM delivery_units
      WHERE order_id = NEW.order_id AND delivery_unit_id <> NEW.delivery_unit_id
    ) THEN
      RAISE EXCEPTION 'delivery unit creation requires an explicit actor context';
    END IF;
    actor_id := customer_id;
    actor_kind_value := 'customer';
  ELSE
    actor_id := current_setting('app.delivery_unit_actor_account_id', TRUE)::BIGINT;
    actor_kind_value := coalesce(
      nullif(current_setting('app.delivery_unit_actor_kind', TRUE), ''),
      'authorized_service'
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
           'actorKind', actor_kind_value
         ),
         NEW.delivery_unit_id,
         NEW.created_at,
         actor_kind_value,
         NEW.status,
         'checkout-create-unit',
         NEW.state_version,
         orders.execution_version,
         'confirmed'
  FROM customer_orders AS orders
  WHERE orders.order_id = NEW.order_id
  ON CONFLICT (order_id, event_key) DO NOTHING;

  RETURN NEW;
END;
$$;

CREATE TRIGGER delivery_unit_initial_event
  AFTER INSERT ON delivery_units
  FOR EACH ROW
  EXECUTE FUNCTION customer_order_record_initial_delivery_unit();

-- Customer order status is a projection, never an independently writable state.
CREATE VIEW customer_order_execution_aggregate AS
SELECT orders.order_id,
       CASE
         WHEN count(unit.delivery_unit_id) FILTER (WHERE unit.is_active) = 0
           THEN 'mixed'
         WHEN count(unit.delivery_unit_id) FILTER (
                WHERE unit.is_active AND unit.status = 'closed'
              ) = count(unit.delivery_unit_id) FILTER (WHERE unit.is_active)
           THEN 'closed'
         WHEN count(unit.delivery_unit_id) FILTER (
                WHERE unit.is_active AND unit.status = 'cancelled'
              ) = count(unit.delivery_unit_id) FILTER (WHERE unit.is_active)
           THEN 'cancelled'
         WHEN count(unit.delivery_unit_id) FILTER (
                WHERE unit.is_active AND unit.status = 'cancelled'
              ) > 0
           THEN 'mixed'
         WHEN count(unit.delivery_unit_id) FILTER (
                WHERE unit.is_active AND unit.status = 'delivered'
              ) = count(unit.delivery_unit_id) FILTER (WHERE unit.is_active)
           THEN 'delivered'
         WHEN bool_or(unit.is_active AND unit.status IN (
                'accepted', 'purchasing', 'purchased', 'delivered', 'closed'
              ))
           THEN 'in_progress'
         ELSE 'confirmed'
       END AS order_status,
       count(unit.delivery_unit_id) FILTER (WHERE unit.is_active) AS active_unit_count,
       count(unit.delivery_unit_id) FILTER (
         WHERE unit.is_active AND unit.status = 'delivered'
       ) AS delivered_unit_count,
       max(unit.state_version) FILTER (WHERE unit.is_active) AS max_unit_version,
       orders.execution_version
FROM customer_orders AS orders
LEFT JOIN delivery_units AS unit ON unit.order_id = orders.order_id
GROUP BY orders.order_id, orders.execution_version;
