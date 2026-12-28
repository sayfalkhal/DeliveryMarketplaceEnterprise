ALTER TABLE customer_checkout_pricing_requests
  ADD COLUMN settings_revision BIGINT NOT NULL DEFAULT 0
    CHECK (settings_revision >= 0);

ALTER TABLE customer_checkout_quote_context
  ADD COLUMN checkout_settings_revision BIGINT NOT NULL DEFAULT 0
    CHECK (checkout_settings_revision >= 0),
  ADD COLUMN customer_address_updated_at TIMESTAMPTZ NOT NULL DEFAULT now();

-- One cart version represents one checkout intent. A new checkout requires
-- an explicit cart mutation that advances the version.
CREATE UNIQUE INDEX customer_orders_one_checkout_per_cart_version
  ON customer_orders (customer_account_id, customer_cart_version);
