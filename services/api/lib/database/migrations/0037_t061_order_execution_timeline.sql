-- Preserve the checkout event history and add the immutable creation event for
-- each delivery unit. T061 exposes no subsequent status transition policy.
ALTER TABLE customer_order_events
  DROP CONSTRAINT customer_order_events_event_kind_check,
  ADD COLUMN delivery_unit_id BIGINT;

ALTER TABLE delivery_units
  ADD CONSTRAINT delivery_units_event_reference_unique
    UNIQUE (delivery_unit_id, order_id);

ALTER TABLE customer_order_events
  ADD CONSTRAINT customer_order_events_unit_order_fk
    FOREIGN KEY (delivery_unit_id, order_id)
    REFERENCES delivery_units (delivery_unit_id, order_id) ON DELETE RESTRICT;

ALTER TABLE customer_order_events
  ADD CONSTRAINT customer_order_events_event_kind_check
    CHECK (event_kind IN ('confirmed', 'unit_available')),
  ADD CONSTRAINT customer_order_events_unit_kind_check
    CHECK (
      (event_kind = 'confirmed' AND delivery_unit_id IS NULL)
      OR (event_kind = 'unit_available' AND delivery_unit_id IS NOT NULL)
    );

CREATE INDEX customer_order_events_unit_history_idx
  ON customer_order_events (delivery_unit_id, occurred_at, order_event_id)
  WHERE delivery_unit_id IS NOT NULL;

-- Backfill the stable initial unit state for orders created before T061.
INSERT INTO customer_order_events
  (order_id, event_key, event_kind, actor_account_id, event_snapshot,
   delivery_unit_id, occurred_at)
SELECT unit.order_id,
       'delivery-unit:' || unit.delivery_unit_id || ':available',
       'unit_available',
       orders.customer_account_id,
       jsonb_build_object(
         'deliveryUnitId', unit.delivery_unit_id,
         'unitNumber', unit.unit_number,
         'status', unit.status
       ),
       unit.delivery_unit_id,
       unit.created_at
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
BEGIN
  IF NEW.status <> 'available' THEN
    RETURN NEW;
  END IF;

  SELECT customer_account_id INTO STRICT customer_id
  FROM customer_orders WHERE order_id = NEW.order_id;

  INSERT INTO customer_order_events
    (order_id, event_key, event_kind, actor_account_id, event_snapshot,
     delivery_unit_id, occurred_at)
  VALUES
    (NEW.order_id,
     'delivery-unit:' || NEW.delivery_unit_id || ':available',
     'unit_available',
     customer_id,
     jsonb_build_object(
       'deliveryUnitId', NEW.delivery_unit_id,
       'unitNumber', NEW.unit_number,
       'status', NEW.status
     ),
     NEW.delivery_unit_id,
     NEW.created_at)
  ON CONFLICT (order_id, event_key) DO NOTHING;

  RETURN NEW;
END;
$$;

CREATE TRIGGER delivery_unit_initial_event
  AFTER INSERT ON delivery_units
  FOR EACH ROW
  EXECUTE FUNCTION customer_order_record_initial_delivery_unit();
