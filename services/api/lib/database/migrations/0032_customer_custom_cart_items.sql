ALTER TABLE customer_carts
  ADD CONSTRAINT customer_carts_cart_owner_key
  UNIQUE (cart_id, customer_account_id);

CREATE TABLE customer_cart_custom_item_images (
  image_id TEXT PRIMARY KEY CHECK (image_id ~ '^[0-9a-f]{32}$'),
  customer_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE CASCADE,
  object_key TEXT NOT NULL UNIQUE,
  content_type TEXT NOT NULL CHECK (
    content_type IN ('image/jpeg', 'image/png', 'image/webp')
  ),
  byte_size BIGINT NOT NULL CHECK (byte_size > 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (image_id, customer_account_id)
);

CREATE INDEX customer_cart_custom_item_images_owner_idx
  ON customer_cart_custom_item_images (customer_account_id, image_id);

CREATE TABLE customer_cart_custom_lines (
  custom_line_id BIGSERIAL PRIMARY KEY,
  cart_id BIGINT NOT NULL,
  customer_account_id BIGINT NOT NULL,
  source_store_name TEXT NOT NULL CHECK (
    length(btrim(source_store_name)) BETWEEN 1 AND 160
  ),
  item_description TEXT CHECK (
    item_description IS NULL OR
    length(btrim(item_description)) BETWEEN 1 AND 2000
  ),
  image_id TEXT,
  quantity INTEGER NOT NULL CHECK (quantity BETWEEN 1 AND 99),
  customer_note TEXT NOT NULL DEFAULT '' CHECK (length(customer_note) <= 500),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (item_description IS NOT NULL OR image_id IS NOT NULL),
  FOREIGN KEY (cart_id, customer_account_id)
    REFERENCES customer_carts (cart_id, customer_account_id) ON DELETE CASCADE,
  FOREIGN KEY (image_id, customer_account_id)
    REFERENCES customer_cart_custom_item_images (image_id, customer_account_id)
    ON DELETE CASCADE
);

CREATE INDEX customer_cart_custom_lines_cart_idx
  ON customer_cart_custom_lines (cart_id, custom_line_id);
