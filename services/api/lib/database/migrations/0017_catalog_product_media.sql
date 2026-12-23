ALTER TABLE catalog_products
  ADD COLUMN is_visible BOOLEAN NOT NULL DEFAULT FALSE;

CREATE TABLE catalog_product_media (
  media_id BIGSERIAL PRIMARY KEY,
  product_id BIGINT NOT NULL
    REFERENCES catalog_products (product_id) ON DELETE RESTRICT,
  object_key TEXT NOT NULL UNIQUE CHECK (btrim(object_key) <> ''),
  content_type TEXT NOT NULL
    CHECK (content_type IN ('image/jpeg', 'image/png', 'image/webp')),
  byte_size BIGINT NOT NULL CHECK (byte_size > 0),
  position INTEGER NOT NULL CHECK (position >= 0),
  is_primary BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (product_id, position) DEFERRABLE INITIALLY DEFERRED
);

CREATE UNIQUE INDEX catalog_product_media_one_primary_idx
  ON catalog_product_media (product_id) WHERE is_primary;

CREATE INDEX catalog_product_media_product_idx
  ON catalog_product_media (product_id, position, media_id);

INSERT INTO permissions (screen_key, action_key)
VALUES
  ('admin.catalog.products', 'view'),
  ('admin.catalog.products', 'edit')
ON CONFLICT (screen_key, action_key) DO NOTHING;
