CREATE TABLE store_categories (
  store_category_id BIGSERIAL PRIMARY KEY,
  name_en TEXT NOT NULL CHECK (btrim(name_en) <> ''),
  name_ar TEXT NOT NULL CHECK (btrim(name_ar) <> ''),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE stores (
  store_id BIGSERIAL PRIMARY KEY,
  name_en TEXT NOT NULL CHECK (btrim(name_en) <> ''),
  name_ar TEXT NOT NULL CHECK (btrim(name_ar) <> ''),
  status TEXT NOT NULL CHECK (status IN ('open', 'closed', 'suspended')),
  is_visible BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE store_category_links (
  store_id BIGINT NOT NULL REFERENCES stores (store_id) ON DELETE CASCADE,
  store_category_id BIGINT NOT NULL
    REFERENCES store_categories (store_category_id) ON DELETE RESTRICT,
  PRIMARY KEY (store_id, store_category_id)
);

CREATE INDEX store_category_links_category_idx
  ON store_category_links (store_category_id, store_id);

INSERT INTO permissions (screen_key, action_key)
VALUES
  ('admin.stores', 'view'),
  ('admin.stores', 'add'),
  ('admin.stores', 'edit'),
  ('admin.stores', 'delete'),
  ('admin.store_categories', 'view'),
  ('admin.store_categories', 'add'),
  ('admin.store_categories', 'edit'),
  ('admin.store_categories', 'delete')
ON CONFLICT (screen_key, action_key) DO NOTHING;
