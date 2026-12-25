CREATE TABLE customer_promotion_segments (
  segment_key TEXT PRIMARY KEY CHECK (
    segment_key = lower(btrim(segment_key)) AND
    segment_key ~ '^[a-z][a-z0-9._-]{0,63}$'
  ),
  created_by_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE customer_promotion_segment_memberships (
  segment_key TEXT NOT NULL
    REFERENCES customer_promotion_segments (segment_key) ON DELETE CASCADE,
  customer_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE CASCADE,
  assigned_by_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  assigned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (segment_key, customer_account_id)
);

CREATE INDEX customer_promotion_segment_memberships_customer_idx
  ON customer_promotion_segment_memberships (customer_account_id, segment_key);

INSERT INTO permissions (screen_key, action_key)
VALUES ('admin.customer-promotion-segments', 'view'),
       ('admin.customer-promotion-segments', 'add'),
       ('admin.customer-promotion-segments', 'edit'),
       ('admin.customer-promotion-segments', 'delete')
ON CONFLICT (screen_key, action_key) DO NOTHING;
