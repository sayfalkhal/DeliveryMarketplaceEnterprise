CREATE TABLE catalog_product_variants (
  variant_id BIGSERIAL PRIMARY KEY,
  product_id BIGINT NOT NULL
    REFERENCES catalog_products (product_id) ON DELETE RESTRICT,
  variant_type TEXT NOT NULL
    CHECK (variant_type IN ('size', 'color', 'flavor')),
  name_ar TEXT NOT NULL CHECK (btrim(name_ar) <> ''),
  name_en TEXT NOT NULL CHECK (btrim(name_en) <> ''),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (product_id, variant_type, name_ar, name_en)
);

CREATE INDEX catalog_product_variants_product_idx
  ON catalog_product_variants (product_id, variant_type, variant_id);
