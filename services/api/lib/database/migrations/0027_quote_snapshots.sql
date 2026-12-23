CREATE TABLE quote_snapshots (
  quote_id BIGSERIAL PRIMARY KEY,
  customer_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  reprice_of_quote_id BIGINT
    REFERENCES quote_snapshots (quote_id) ON DELETE RESTRICT,
  request_snapshot JSONB NOT NULL
    CHECK (jsonb_typeof(request_snapshot) = 'object'),
  public_snapshot JSONB NOT NULL
    CHECK (jsonb_typeof(public_snapshot) = 'object'),
  private_snapshot JSONB NOT NULL
    CHECK (jsonb_typeof(private_snapshot) = 'object'),
  source_versions JSONB NOT NULL
    CHECK (jsonb_typeof(source_versions) = 'object'),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX quote_snapshots_customer_created_idx
  ON quote_snapshots (customer_account_id, created_at DESC, quote_id DESC);

CREATE INDEX quote_snapshots_reprice_idx
  ON quote_snapshots (reprice_of_quote_id)
  WHERE reprice_of_quote_id IS NOT NULL;

CREATE OR REPLACE FUNCTION quote_snapshots_reject_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'quote_snapshots is append-only'
    USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER quote_snapshots_append_only_guard
  BEFORE UPDATE OR DELETE ON quote_snapshots
  FOR EACH ROW
  EXECUTE FUNCTION quote_snapshots_reject_mutation();

CREATE TRIGGER quote_snapshots_no_truncate
  BEFORE TRUNCATE ON quote_snapshots
  FOR EACH STATEMENT
  EXECUTE FUNCTION quote_snapshots_reject_mutation();

REVOKE UPDATE, DELETE, TRUNCATE ON quote_snapshots FROM PUBLIC;
