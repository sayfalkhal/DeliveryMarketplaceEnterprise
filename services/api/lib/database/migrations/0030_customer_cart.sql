CREATE TABLE customer_carts (
  cart_id BIGSERIAL PRIMARY KEY,
  customer_account_id BIGINT NOT NULL UNIQUE
    REFERENCES accounts (account_id) ON DELETE CASCADE,
  version BIGINT NOT NULL DEFAULT 0 CHECK (version >= 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE customer_cart_lines (
  cart_line_id BIGSERIAL PRIMARY KEY,
  cart_id BIGINT NOT NULL REFERENCES customer_carts (cart_id) ON DELETE CASCADE,
  store_id BIGINT NOT NULL REFERENCES stores (store_id) ON DELETE RESTRICT,
  branch_id BIGINT NOT NULL REFERENCES store_branches (branch_id) ON DELETE RESTRICT,
  product_id BIGINT NOT NULL REFERENCES catalog_products (product_id) ON DELETE RESTRICT,
  quantity INTEGER NOT NULL CHECK (quantity BETWEEN 1 AND 99),
  customer_note TEXT NOT NULL DEFAULT '' CHECK (length(customer_note) <= 500),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (cart_id, store_id, branch_id, product_id)
);

CREATE INDEX customer_cart_lines_cart_idx
  ON customer_cart_lines (cart_id, store_id, branch_id, cart_line_id);
