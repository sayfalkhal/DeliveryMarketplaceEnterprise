CREATE TABLE promotion_definitions (
  promotion_definition_id BIGSERIAL PRIMARY KEY,
  created_by_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE promotion_definition_versions (
  promotion_version_id BIGSERIAL PRIMARY KEY,
  promotion_definition_id BIGINT NOT NULL
    REFERENCES promotion_definitions (promotion_definition_id) ON DELETE RESTRICT,
  version_number INTEGER NOT NULL CHECK (version_number > 0),
  name TEXT NOT NULL CHECK (length(btrim(name)) > 0),
  kind TEXT NOT NULL
    CHECK (kind IN ('discount', 'buyXGetY', 'freeDelivery', 'discountedDelivery')),
  scope_kind TEXT NOT NULL CHECK (scope_kind IN ('product', 'store', 'branch')),
  scope_ref_id BIGINT NOT NULL CHECK (scope_ref_id > 0),
  value_kind TEXT CHECK (value_kind IS NULL OR value_kind IN ('percentage', 'fixed')),
  value_numerator TEXT,
  value_denominator TEXT,
  value_currency TEXT CHECK (value_currency IS NULL OR value_currency IN ('USD', 'LBP')),
  value_rounding_mode TEXT CHECK (value_rounding_mode IS NULL OR value_rounding_mode IN
    ('towardZero', 'awayFromZero', 'floor', 'ceiling', 'halfUp', 'halfEven')),
  buy_product_id BIGINT REFERENCES catalog_products (product_id) ON DELETE RESTRICT,
  buy_quantity INTEGER CHECK (buy_quantity IS NULL OR buy_quantity > 0),
  get_product_id BIGINT REFERENCES catalog_products (product_id) ON DELETE RESTRICT,
  get_quantity INTEGER CHECK (get_quantity IS NULL OR get_quantity > 0),
  benefit_kind TEXT CHECK (benefit_kind IS NULL OR benefit_kind IN ('free', 'percentage', 'fixed')),
  benefit_numerator TEXT,
  benefit_denominator TEXT,
  benefit_currency TEXT CHECK (benefit_currency IS NULL OR benefit_currency IN ('USD', 'LBP')),
  benefit_rounding_mode TEXT CHECK (benefit_rounding_mode IS NULL OR benefit_rounding_mode IN
    ('towardZero', 'awayFromZero', 'floor', 'ceiling', 'halfUp', 'halfEven')),
  enabled BOOLEAN NOT NULL,
  first_order_eligibility_key TEXT
    CHECK (first_order_eligibility_key IS NULL OR length(btrim(first_order_eligibility_key)) > 0),
  region_key TEXT CHECK (region_key IS NULL OR length(btrim(region_key)) > 0),
  customer_segment_keys JSONB NOT NULL
    CHECK (jsonb_typeof(customer_segment_keys) = 'array'),
  minimum_order_minor TEXT,
  minimum_order_currency TEXT
    CHECK (minimum_order_currency IS NULL OR minimum_order_currency IN ('USD', 'LBP')),
  starts_at TIMESTAMPTZ NOT NULL,
  include_start BOOLEAN NOT NULL,
  ends_at TIMESTAMPTZ,
  include_end BOOLEAN,
  funding_source TEXT NOT NULL CHECK (funding_source IN ('platform', 'store')),
  funding_store_id BIGINT REFERENCES stores (store_id) ON DELETE RESTRICT,
  combination_rule TEXT NOT NULL
    CHECK (combination_rule IN ('nonCombinable', 'combinable')),
  state TEXT NOT NULL CHECK (state IN ('draft', 'pending', 'approved', 'rejected')),
  approval_id BIGINT UNIQUE
    REFERENCES sensitive_approval_requests (approval_id) ON DELETE RESTRICT,
  created_by_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

  CHECK (
    (kind IN ('discount', 'discountedDelivery') AND
      value_kind IS NOT NULL AND value_numerator IS NOT NULL AND
      value_numerator ~ '^(0|[1-9][0-9]*)$' AND
      value_numerator::numeric <= 9223372036854775807 AND
      value_denominator IS NOT NULL AND value_denominator ~ '^[1-9][0-9]*$' AND
      value_denominator::numeric <= 9223372036854775807 AND
      value_rounding_mode IS NOT NULL AND
      ((value_kind = 'percentage' AND value_currency IS NULL) OR
       (value_kind = 'fixed' AND value_currency IS NOT NULL AND value_denominator = '1')) AND
      buy_product_id IS NULL AND buy_quantity IS NULL AND
      get_product_id IS NULL AND get_quantity IS NULL AND benefit_kind IS NULL AND
      benefit_numerator IS NULL AND benefit_denominator IS NULL AND
      benefit_currency IS NULL AND benefit_rounding_mode IS NULL) OR
    (kind = 'buyXGetY' AND value_kind IS NULL AND value_numerator IS NULL AND
      value_denominator IS NULL AND value_currency IS NULL AND value_rounding_mode IS NULL AND
      buy_product_id IS NOT NULL AND buy_quantity IS NOT NULL AND
      get_product_id IS NOT NULL AND get_quantity IS NOT NULL AND benefit_kind IS NOT NULL AND
      ((benefit_kind = 'free' AND benefit_numerator IS NULL AND
        benefit_denominator IS NULL AND benefit_currency IS NULL AND
        benefit_rounding_mode IS NULL) OR
       (benefit_kind = 'percentage' AND benefit_numerator IS NOT NULL AND
        benefit_numerator ~ '^(0|[1-9][0-9]*)$' AND
        benefit_numerator::numeric <= 9223372036854775807 AND
        benefit_denominator IS NOT NULL AND benefit_denominator ~ '^[1-9][0-9]*$' AND
        benefit_denominator::numeric <= 9223372036854775807 AND
        benefit_currency IS NULL AND benefit_rounding_mode IS NOT NULL) OR
       (benefit_kind = 'fixed' AND benefit_numerator IS NOT NULL AND
        benefit_numerator ~ '^(0|[1-9][0-9]*)$' AND
        benefit_numerator::numeric <= 9223372036854775807 AND
        benefit_denominator IS NOT NULL AND benefit_denominator = '1' AND
        benefit_currency IS NOT NULL AND
        benefit_rounding_mode IS NOT NULL))) OR
    (kind = 'freeDelivery' AND value_kind IS NULL AND value_numerator IS NULL AND
      value_denominator IS NULL AND value_currency IS NULL AND value_rounding_mode IS NULL AND
      buy_product_id IS NULL AND buy_quantity IS NULL AND get_product_id IS NULL AND
      get_quantity IS NULL AND benefit_kind IS NULL AND benefit_numerator IS NULL AND
      benefit_denominator IS NULL AND benefit_currency IS NULL AND
      benefit_rounding_mode IS NULL)
  ),
  CHECK (
    (minimum_order_minor IS NULL AND minimum_order_currency IS NULL) OR
    (minimum_order_minor IS NOT NULL AND
      minimum_order_minor ~ '^(0|[1-9][0-9]*)$' AND
      minimum_order_minor::numeric <= 9223372036854775807 AND
      minimum_order_currency IS NOT NULL)
  ),
  CHECK (
    (ends_at IS NULL AND include_end IS NULL) OR
    (ends_at IS NOT NULL AND include_end IS NOT NULL AND
      (ends_at > starts_at OR
       (ends_at = starts_at AND include_start AND include_end)))
  ),
  CHECK (
    (funding_source = 'platform' AND funding_store_id IS NULL) OR
    (funding_source = 'store' AND funding_store_id IS NOT NULL)
  ),
  CHECK (
    (state = 'draft' AND approval_id IS NULL) OR
    (state IN ('pending', 'approved', 'rejected') AND approval_id IS NOT NULL)
  ),
  UNIQUE (promotion_definition_id, version_number)
);

CREATE INDEX promotion_definition_versions_definition_idx
  ON promotion_definition_versions (promotion_definition_id, version_number DESC);
CREATE INDEX promotion_definition_versions_active_time_idx
  ON promotion_definition_versions (starts_at, ends_at, promotion_version_id)
  WHERE state = 'approved' AND enabled;

INSERT INTO permissions (screen_key, action_key)
VALUES
  ('admin.promotions.definitions', 'view'),
  ('admin.promotions.definitions', 'add'),
  ('admin.promotions.definitions', 'edit')
ON CONFLICT (screen_key, action_key) DO NOTHING;

CREATE OR REPLACE FUNCTION promotion_definitions_guard_mutation()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' OR
     (TG_OP = 'UPDATE' AND (
       NEW.promotion_definition_id IS DISTINCT FROM OLD.promotion_definition_id OR
       NEW.created_by_account_id IS DISTINCT FROM OLD.created_by_account_id OR
       NEW.created_at IS DISTINCT FROM OLD.created_at
     )) THEN
    RAISE EXCEPTION 'Promotion definitions are immutable' USING ERRCODE = '55000';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER promotion_definitions_immutable_guard
  BEFORE UPDATE OR DELETE ON promotion_definitions
  FOR EACH ROW EXECUTE FUNCTION promotion_definitions_guard_mutation();

CREATE OR REPLACE FUNCTION promotion_definitions_reject_truncate()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'Promotion definitions cannot be truncated' USING ERRCODE = '55000';
END;
$$;
CREATE TRIGGER promotion_definitions_no_truncate
  BEFORE TRUNCATE ON promotion_definitions
  FOR EACH STATEMENT EXECUTE FUNCTION promotion_definitions_reject_truncate();

CREATE OR REPLACE FUNCTION promotion_definition_versions_guard_mutation()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
  required_status TEXT;
  start_bound TEXT;
  end_bound TEXT;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Promotion definition versions cannot be deleted' USING ERRCODE = '55000';
  END IF;
  IF TG_OP = 'UPDATE' AND (
    NEW.promotion_version_id IS DISTINCT FROM OLD.promotion_version_id OR
    NEW.promotion_definition_id IS DISTINCT FROM OLD.promotion_definition_id OR
    NEW.version_number IS DISTINCT FROM OLD.version_number OR
    NEW.name IS DISTINCT FROM OLD.name OR NEW.kind IS DISTINCT FROM OLD.kind OR
    NEW.scope_kind IS DISTINCT FROM OLD.scope_kind OR
    NEW.scope_ref_id IS DISTINCT FROM OLD.scope_ref_id OR
    NEW.value_kind IS DISTINCT FROM OLD.value_kind OR
    NEW.value_numerator IS DISTINCT FROM OLD.value_numerator OR
    NEW.value_denominator IS DISTINCT FROM OLD.value_denominator OR
    NEW.value_currency IS DISTINCT FROM OLD.value_currency OR
    NEW.value_rounding_mode IS DISTINCT FROM OLD.value_rounding_mode OR
    NEW.buy_product_id IS DISTINCT FROM OLD.buy_product_id OR
    NEW.buy_quantity IS DISTINCT FROM OLD.buy_quantity OR
    NEW.get_product_id IS DISTINCT FROM OLD.get_product_id OR
    NEW.get_quantity IS DISTINCT FROM OLD.get_quantity OR
    NEW.benefit_kind IS DISTINCT FROM OLD.benefit_kind OR
    NEW.benefit_numerator IS DISTINCT FROM OLD.benefit_numerator OR
    NEW.benefit_denominator IS DISTINCT FROM OLD.benefit_denominator OR
    NEW.benefit_currency IS DISTINCT FROM OLD.benefit_currency OR
    NEW.benefit_rounding_mode IS DISTINCT FROM OLD.benefit_rounding_mode OR
    NEW.enabled IS DISTINCT FROM OLD.enabled OR
    NEW.first_order_eligibility_key IS DISTINCT FROM OLD.first_order_eligibility_key OR
    NEW.region_key IS DISTINCT FROM OLD.region_key OR
    NEW.customer_segment_keys IS DISTINCT FROM OLD.customer_segment_keys OR
    NEW.minimum_order_minor IS DISTINCT FROM OLD.minimum_order_minor OR
    NEW.minimum_order_currency IS DISTINCT FROM OLD.minimum_order_currency OR
    NEW.starts_at IS DISTINCT FROM OLD.starts_at OR
    NEW.include_start IS DISTINCT FROM OLD.include_start OR
    NEW.ends_at IS DISTINCT FROM OLD.ends_at OR
    NEW.include_end IS DISTINCT FROM OLD.include_end OR
    NEW.funding_source IS DISTINCT FROM OLD.funding_source OR
    NEW.funding_store_id IS DISTINCT FROM OLD.funding_store_id OR
    NEW.combination_rule IS DISTINCT FROM OLD.combination_rule OR
    NEW.created_by_account_id IS DISTINCT FROM OLD.created_by_account_id OR
    NEW.created_at IS DISTINCT FROM OLD.created_at
  ) THEN
    RAISE EXCEPTION 'Promotion definition terms are immutable' USING ERRCODE = '55000';
  END IF;
  IF OLD.state = 'draft' AND NEW.state = 'pending' AND
     OLD.approval_id IS NULL AND NEW.approval_id IS NOT NULL THEN
    required_status := 'pending';
  ELSIF OLD.state = 'pending' AND NEW.state IN ('approved', 'rejected') AND
        NEW.approval_id = OLD.approval_id THEN
    required_status := NEW.state;
  ELSE
    RAISE EXCEPTION 'Invalid promotion definition state transition' USING ERRCODE = '55000';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sensitive_approval_requests approval
    WHERE approval.approval_id = NEW.approval_id
      AND approval.operation_key = 'admin.promotions.definitions.activate'
      AND approval.target_resource_key = 'promotion.definition.version'
      AND approval.target_record_key = NEW.promotion_version_id::TEXT
      AND approval.operation_parameters = jsonb_build_object('versionId', NEW.promotion_version_id)
      AND approval.status = required_status
  ) THEN
    RAISE EXCEPTION 'Promotion version requires matching sensitive approval'
      USING ERRCODE = '55000';
  END IF;
  IF NEW.state IN ('pending', 'approved') AND (
    (NEW.scope_kind = 'product' AND NOT EXISTS (
      SELECT 1 FROM catalog_products WHERE product_id = NEW.scope_ref_id
    )) OR
    (NEW.scope_kind = 'store' AND NOT EXISTS (
      SELECT 1 FROM stores WHERE store_id = NEW.scope_ref_id
    )) OR
    (NEW.scope_kind = 'branch' AND NOT EXISTS (
      SELECT 1 FROM store_branches WHERE branch_id = NEW.scope_ref_id
    )) OR
    (NEW.region_key IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM store_branches WHERE delivery_zone = NEW.region_key
    )) OR
    (NEW.funding_source = 'store' AND NOT EXISTS (
      SELECT 1 FROM stores WHERE store_id = NEW.funding_store_id
    ))
  ) THEN
    RAISE EXCEPTION 'Promotion references must exist' USING ERRCODE = '23503';
  END IF;
  IF NEW.state IN ('pending', 'approved') AND EXISTS (
    SELECT 1
    FROM jsonb_array_elements(NEW.customer_segment_keys) AS item(value)
    WHERE jsonb_typeof(item.value) <> 'string' OR
          length(btrim(item.value #>> '{}')) = 0
  ) THEN
    RAISE EXCEPTION 'Customer segment keys must be nonempty strings'
      USING ERRCODE = '23514';
  END IF;
  IF NEW.state IN ('pending', 'approved') AND (
    SELECT count(*) <> count(DISTINCT item.value #>> '{}')
    FROM jsonb_array_elements(NEW.customer_segment_keys) AS item(value)
  ) THEN
    RAISE EXCEPTION 'Customer segment keys must be unique' USING ERRCODE = '23514';
  END IF;
  IF NEW.state = 'approved' THEN
    start_bound := CASE WHEN NEW.include_start THEN '[' ELSE '(' END;
    end_bound := CASE
      WHEN NEW.ends_at IS NULL THEN ')'
      WHEN NEW.include_end THEN ']'
      ELSE ')'
    END;
    PERFORM pg_advisory_xact_lock(
      hashtextextended('promotion:' || NEW.promotion_definition_id::TEXT, 0)
    );
    IF EXISTS (
      SELECT 1 FROM promotion_definition_versions other
      WHERE other.promotion_version_id <> NEW.promotion_version_id
        AND other.promotion_definition_id = NEW.promotion_definition_id
        AND other.state = 'approved'
        AND tstzrange(other.starts_at, other.ends_at,
          CASE WHEN other.include_start THEN '[' ELSE '(' END ||
          CASE
            WHEN other.ends_at IS NULL THEN ')'
            WHEN other.include_end THEN ']'
            ELSE ')'
          END)
          && tstzrange(NEW.starts_at, NEW.ends_at, start_bound || end_bound)
    ) THEN
      RAISE EXCEPTION 'Approved promotion versions cannot overlap'
        USING ERRCODE = '23P01';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER promotion_definition_versions_immutable_guard
  BEFORE UPDATE OR DELETE ON promotion_definition_versions
  FOR EACH ROW EXECUTE FUNCTION promotion_definition_versions_guard_mutation();

CREATE OR REPLACE FUNCTION promotion_definition_versions_require_draft()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.state <> 'draft' OR NEW.approval_id IS NOT NULL THEN
    RAISE EXCEPTION 'Promotion versions must start as unapproved drafts'
      USING ERRCODE = '55000';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER promotion_definition_versions_start_as_draft
  BEFORE INSERT ON promotion_definition_versions
  FOR EACH ROW EXECUTE FUNCTION promotion_definition_versions_require_draft();

CREATE OR REPLACE FUNCTION promotion_definition_versions_reject_truncate()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'Promotion definition versions cannot be truncated' USING ERRCODE = '55000';
END;
$$;
CREATE TRIGGER promotion_definition_versions_no_truncate
  BEFORE TRUNCATE ON promotion_definition_versions
  FOR EACH STATEMENT EXECUTE FUNCTION promotion_definition_versions_reject_truncate();
