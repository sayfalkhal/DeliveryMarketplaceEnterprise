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

CREATE TABLE customer_promotion_segment_membership_events (
  membership_event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  segment_key TEXT NOT NULL
    REFERENCES customer_promotion_segments (segment_key) ON DELETE RESTRICT,
  customer_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  actor_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  action_key TEXT NOT NULL CHECK (action_key IN ('add', 'remove')),
  audit_event_id BIGINT NOT NULL UNIQUE
    REFERENCES audit_events (event_id) ON DELETE RESTRICT,
  occurred_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX customer_promotion_segment_membership_events_subject_idx
  ON customer_promotion_segment_membership_events
    (segment_key, customer_account_id, membership_event_id);

REVOKE UPDATE, DELETE, TRUNCATE
  ON customer_promotion_segment_membership_events FROM PUBLIC;

CREATE FUNCTION customer_promotion_membership_events_reject_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'Customer promotion membership events are immutable'
    USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER customer_promotion_membership_events_immutable_guard
  BEFORE UPDATE OR DELETE ON customer_promotion_segment_membership_events
  FOR EACH ROW
  EXECUTE FUNCTION customer_promotion_membership_events_reject_mutation();

CREATE TRIGGER customer_promotion_membership_events_truncate_guard
  BEFORE TRUNCATE ON customer_promotion_segment_membership_events
  FOR EACH STATEMENT
  EXECUTE FUNCTION customer_promotion_membership_events_reject_mutation();

INSERT INTO permissions (screen_key, action_key)
VALUES ('admin.customer-promotion-segments', 'view'),
       ('admin.customer-promotion-segments', 'add'),
       ('admin.customer-promotion-segments', 'edit'),
       ('admin.customer-promotion-segments', 'delete')
ON CONFLICT (screen_key, action_key) DO NOTHING;
