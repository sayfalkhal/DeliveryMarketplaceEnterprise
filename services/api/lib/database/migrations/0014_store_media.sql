CREATE TABLE store_media (
  store_id BIGINT NOT NULL REFERENCES stores (store_id) ON DELETE CASCADE,
  media_kind TEXT NOT NULL CHECK (media_kind IN ('logo', 'cover')),
  object_key TEXT NOT NULL UNIQUE CHECK (btrim(object_key) <> ''),
  content_type TEXT NOT NULL CHECK (content_type IN ('image/jpeg', 'image/png', 'image/webp')),
  byte_size BIGINT NOT NULL CHECK (byte_size > 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (store_id, media_kind)
);
