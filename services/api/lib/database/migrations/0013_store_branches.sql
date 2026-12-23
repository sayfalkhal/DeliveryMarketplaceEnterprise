CREATE TABLE store_branches (
  branch_id BIGSERIAL PRIMARY KEY,
  store_id BIGINT NOT NULL REFERENCES stores (store_id) ON DELETE CASCADE,
  address TEXT NOT NULL CHECK (btrim(address) <> ''),
  latitude DOUBLE PRECISION NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude DOUBLE PRECISION NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  phone TEXT NOT NULL CHECK (btrim(phone) <> ''),
  opening_hours TEXT NOT NULL CHECK (btrim(opening_hours) <> ''),
  delivery_zone TEXT NOT NULL CHECK (btrim(delivery_zone) <> ''),
  is_visible BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX store_branches_store_visibility_idx
  ON store_branches (store_id, is_visible, branch_id);
