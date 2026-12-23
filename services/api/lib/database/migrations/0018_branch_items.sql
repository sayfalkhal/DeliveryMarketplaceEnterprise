CREATE TABLE branch_items (
  branch_id BIGINT NOT NULL
    REFERENCES store_branches (branch_id) ON DELETE RESTRICT,
  product_id BIGINT NOT NULL
    REFERENCES catalog_products (product_id) ON DELETE RESTRICT,
  is_available BOOLEAN NOT NULL DEFAULT FALSE,
  substitute_product_id BIGINT
    REFERENCES catalog_products (product_id) ON DELETE RESTRICT,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (branch_id, product_id),
  CHECK (substitute_product_id IS NULL OR substitute_product_id <> product_id)
);

CREATE INDEX branch_items_product_idx ON branch_items (product_id, branch_id);

CREATE TABLE branch_item_prices (
  branch_id BIGINT NOT NULL,
  product_id BIGINT NOT NULL,
  currency TEXT NOT NULL CHECK (currency IN ('USD', 'LBP')),
  original_minor BIGINT NOT NULL CHECK (original_minor > 0),
  discounted_minor BIGINT,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (branch_id, product_id, currency),
  FOREIGN KEY (branch_id, product_id)
    REFERENCES branch_items (branch_id, product_id) ON DELETE CASCADE,
  CHECK (discounted_minor IS NULL OR
         (discounted_minor >= 0 AND discounted_minor <= original_minor))
);

CREATE TABLE branch_item_price_history (
  history_id BIGSERIAL PRIMARY KEY,
  branch_id BIGINT NOT NULL,
  product_id BIGINT NOT NULL,
  currency TEXT NOT NULL CHECK (currency IN ('USD', 'LBP')),
  old_original_minor BIGINT,
  old_discounted_minor BIGINT,
  new_original_minor BIGINT NOT NULL CHECK (new_original_minor > 0),
  new_discounted_minor BIGINT,
  changed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (old_original_minor IS NULL OR old_original_minor > 0),
  CHECK (old_discounted_minor IS NULL OR
         (old_discounted_minor >= 0 AND old_original_minor IS NOT NULL AND
          old_discounted_minor <= old_original_minor)),
  CHECK (new_discounted_minor IS NULL OR
         (new_discounted_minor >= 0 AND new_discounted_minor <= new_original_minor))
);

CREATE INDEX branch_item_price_history_lookup_idx
  ON branch_item_price_history (branch_id, product_id, changed_at DESC, history_id DESC);
