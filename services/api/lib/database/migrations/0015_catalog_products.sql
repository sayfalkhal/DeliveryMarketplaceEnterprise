CREATE TABLE catalog_categories (
  category_id BIGSERIAL PRIMARY KEY,
  parent_category_id BIGINT
    REFERENCES catalog_categories (category_id) ON DELETE RESTRICT,
  name_ar TEXT NOT NULL CHECK (btrim(name_ar) <> ''),
  name_en TEXT NOT NULL CHECK (btrim(name_en) <> ''),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (category_id, parent_category_id)
);

CREATE INDEX catalog_categories_parent_idx
  ON catalog_categories (parent_category_id, category_id);

CREATE TABLE catalog_products (
  product_id BIGSERIAL PRIMARY KEY,
  name_ar TEXT NOT NULL CHECK (btrim(name_ar) <> ''),
  name_en TEXT NOT NULL CHECK (btrim(name_en) <> ''),
  barcode TEXT NOT NULL UNIQUE CHECK (btrim(barcode) <> ''),
  internal_code TEXT NOT NULL UNIQUE CHECK (btrim(internal_code) <> ''),
  description TEXT,
  category_id BIGINT NOT NULL
    REFERENCES catalog_categories (category_id) ON DELETE RESTRICT,
  subcategory_id BIGINT,
  weight_value NUMERIC(12, 3),
  weight_unit TEXT,
  size_value NUMERIC(12, 3),
  size_unit TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  FOREIGN KEY (subcategory_id, category_id)
    REFERENCES catalog_categories (category_id, parent_category_id)
    ON DELETE RESTRICT,
  CHECK (subcategory_id IS NULL OR subcategory_id <> category_id),
  CHECK ((weight_value IS NULL) = (weight_unit IS NULL)),
  CHECK (weight_value IS NULL OR weight_value > 0),
  CHECK (weight_unit IS NULL OR btrim(weight_unit) <> ''),
  CHECK ((size_value IS NULL) = (size_unit IS NULL)),
  CHECK (size_value IS NULL OR size_value > 0),
  CHECK (size_unit IS NULL OR btrim(size_unit) <> ''),
  CHECK (description IS NULL OR btrim(description) <> '')
);

CREATE INDEX catalog_products_category_idx
  ON catalog_products (category_id, subcategory_id, product_id);

INSERT INTO permissions (screen_key, action_key)
VALUES
  ('admin.catalog.categories', 'view'),
  ('admin.catalog.categories', 'add'),
  ('admin.catalog.categories', 'edit'),
  ('admin.catalog.categories', 'delete'),
  ('admin.catalog.products', 'view'),
  ('admin.catalog.products', 'add'),
  ('admin.catalog.products', 'edit'),
  ('admin.catalog.products', 'delete')
ON CONFLICT (screen_key, action_key) DO NOTHING;
