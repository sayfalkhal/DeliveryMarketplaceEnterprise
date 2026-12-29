CREATE TABLE customer_checkout_quote_context (
  quote_id BIGINT PRIMARY KEY
    REFERENCES quote_snapshots (quote_id) ON DELETE RESTRICT,
  customer_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  customer_cart_version BIGINT NOT NULL CHECK (customer_cart_version >= 0),
  customer_address_id BIGINT NOT NULL
    REFERENCES customer_addresses (address_id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX customer_checkout_quote_context_owner_idx
  ON customer_checkout_quote_context
    (customer_account_id, created_at DESC, quote_id DESC);

CREATE OR REPLACE FUNCTION customer_checkout_quote_context_reject_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'customer checkout quote context is append-only'
    USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER customer_checkout_quote_context_append_only_guard
  BEFORE UPDATE OR DELETE ON customer_checkout_quote_context
  FOR EACH ROW
  EXECUTE FUNCTION customer_checkout_quote_context_reject_mutation();

CREATE TRIGGER customer_checkout_quote_context_no_truncate
  BEFORE TRUNCATE ON customer_checkout_quote_context
  FOR EACH STATEMENT
  EXECUTE FUNCTION customer_checkout_quote_context_reject_mutation();

REVOKE UPDATE, DELETE, TRUNCATE ON customer_checkout_quote_context FROM PUBLIC;
