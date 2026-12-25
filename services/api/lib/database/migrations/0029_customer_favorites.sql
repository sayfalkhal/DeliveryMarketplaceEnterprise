CREATE TABLE customer_favorites (
  favorite_id BIGSERIAL PRIMARY KEY,
  customer_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE CASCADE,
  store_id BIGINT REFERENCES stores (store_id) ON DELETE CASCADE,
  product_id BIGINT REFERENCES catalog_products (product_id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK ((store_id IS NULL) <> (product_id IS NULL)),
  UNIQUE (customer_account_id, store_id),
  UNIQUE (customer_account_id, product_id)
);

CREATE INDEX customer_favorites_owner_created_idx
  ON customer_favorites (customer_account_id, created_at DESC, favorite_id DESC);
