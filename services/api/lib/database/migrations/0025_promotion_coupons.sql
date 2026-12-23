CREATE TABLE promotion_coupons (
  coupon_id BIGSERIAL PRIMARY KEY,
  promotion_version_id BIGINT NOT NULL
    REFERENCES promotion_definition_versions (promotion_version_id)
    ON DELETE RESTRICT,
  code TEXT NOT NULL UNIQUE
    CHECK (code = lower(btrim(code)) AND btrim(code) <> ''),
  enabled BOOLEAN NOT NULL,
  starts_at TIMESTAMPTZ NOT NULL,
  ends_at TIMESTAMPTZ,
  maximum_uses BIGINT CHECK (maximum_uses IS NULL OR maximum_uses > 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (ends_at IS NULL OR ends_at > starts_at)
);

CREATE TABLE promotion_coupon_uses (
  coupon_use_id BIGSERIAL PRIMARY KEY,
  coupon_id BIGINT NOT NULL
    REFERENCES promotion_coupons (coupon_id) ON DELETE RESTRICT,
  promotion_version_id BIGINT NOT NULL
    REFERENCES promotion_definition_versions (promotion_version_id)
    ON DELETE RESTRICT,
  idempotency_key TEXT NOT NULL CHECK (btrim(idempotency_key) <> ''),
  operation_reference TEXT NOT NULL CHECK (btrim(operation_reference) <> ''),
  discount_by_currency JSONB NOT NULL
    CHECK (jsonb_typeof(discount_by_currency) = 'object'),
  status TEXT NOT NULL CHECK (status IN ('reserved', 'consumed', 'cancelled')),
  reserved_at TIMESTAMPTZ NOT NULL,
  consumed_at TIMESTAMPTZ,
  cancelled_at TIMESTAMPTZ,
  UNIQUE (coupon_id, idempotency_key),
  UNIQUE (coupon_id, operation_reference),
  CHECK ((status = 'consumed') = (consumed_at IS NOT NULL)),
  CHECK ((status = 'cancelled') = (cancelled_at IS NOT NULL)),
  CHECK (NOT (consumed_at IS NOT NULL AND cancelled_at IS NOT NULL))
);

CREATE INDEX promotion_coupon_uses_count_idx
  ON promotion_coupon_uses (coupon_id, status);

INSERT INTO permissions (screen_key, action_key)
VALUES
  ('admin.promotions.coupons', 'view'),
  ('admin.promotions.coupons', 'add'),
  ('admin.promotions.coupons', 'edit')
ON CONFLICT (screen_key, action_key) DO NOTHING;
