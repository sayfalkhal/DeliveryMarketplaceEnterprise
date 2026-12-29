CREATE TABLE customer_addresses (
  address_id BIGSERIAL PRIMARY KEY,
  customer_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE CASCADE,
  label TEXT NOT NULL
    CHECK (btrim(label) <> '' AND length(label) <= 40),
  address_text TEXT NOT NULL
    CHECK (btrim(address_text) <> '' AND length(address_text) <= 500),
  delivery_region_key TEXT NOT NULL
    CHECK (btrim(delivery_region_key) <> '' AND length(delivery_region_key) <= 120),
  latitude DOUBLE PRECISION,
  longitude DOUBLE PRECISION,
  location_source TEXT NOT NULL
    CHECK (location_source IN ('manual', 'device')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK ((latitude IS NULL) = (longitude IS NULL)),
  CHECK (latitude IS NULL OR latitude BETWEEN -90 AND 90),
  CHECK (longitude IS NULL OR longitude BETWEEN -180 AND 180),
  CHECK (location_source <> 'device' OR latitude IS NOT NULL)
);

CREATE INDEX customer_addresses_owner_updated_idx
  ON customer_addresses (customer_account_id, updated_at DESC, address_id DESC);
