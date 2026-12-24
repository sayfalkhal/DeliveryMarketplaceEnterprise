CREATE TABLE delivery_fee_versions (
  delivery_fee_version_id BIGSERIAL PRIMARY KEY,
  fx_rate_version_id BIGINT NOT NULL
    REFERENCES fx_rate_versions (fx_rate_version_id) ON DELETE RESTRICT,
  currency TEXT NOT NULL CHECK (currency IN ('USD', 'LBP')),
  region_key TEXT NOT NULL CHECK (length(btrim(region_key)) > 0),
  effective_from TIMESTAMPTZ NOT NULL,
  aggregation_policy TEXT NOT NULL
    CHECK (aggregation_policy IN ('additive', 'priorityOnly')),
  state TEXT NOT NULL
    CHECK (state IN ('draft', 'pending', 'approved', 'rejected')),
  approval_id BIGINT UNIQUE
    REFERENCES sensitive_approval_requests (approval_id) ON DELETE RESTRICT,
  created_by_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CHECK (
    (state = 'draft' AND approval_id IS NULL) OR
    (state IN ('pending', 'approved', 'rejected') AND approval_id IS NOT NULL)
  ),
  UNIQUE (region_key, effective_from)
);

CREATE TABLE delivery_fee_rules (
  delivery_fee_rule_id BIGSERIAL PRIMARY KEY,
  delivery_fee_version_id BIGINT NOT NULL
    REFERENCES delivery_fee_versions (delivery_fee_version_id)
    ON DELETE RESTRICT,
  rule_order INTEGER NOT NULL CHECK (rule_order > 0),
  component TEXT NOT NULL CHECK (
    component IN (
      'base', 'distance', 'multiStore', 'wait', 'heavyWeight', 'peak',
      'zone', 'optionalCustomer'
    )
  ),
  enabled BOOLEAN NOT NULL,
  kind TEXT NOT NULL CHECK (
    kind IN ('flat', 'perUnit', 'band', 'zone', 'utcWindow')
  ),
  amount_minor_numerator TEXT NOT NULL
    CHECK (amount_minor_numerator ~ '^(0|[1-9][0-9]*)$'),
  amount_minor_denominator TEXT NOT NULL
    CHECK (amount_minor_denominator ~ '^[1-9][0-9]*$'),
  currency TEXT NOT NULL CHECK (currency IN ('USD', 'LBP')),
  rounding_mode TEXT NOT NULL CHECK (
    rounding_mode IN (
      'towardZero', 'awayFromZero', 'floor', 'ceiling', 'halfUp', 'halfEven'
    )
  ),
  unit_key TEXT NOT NULL CHECK (length(btrim(unit_key)) > 0),
  priority_order INTEGER,
  lower_bound_numerator TEXT
    CHECK (lower_bound_numerator IS NULL OR
           lower_bound_numerator ~ '^(0|[1-9][0-9]*)$'),
  lower_bound_denominator TEXT
    CHECK (lower_bound_denominator IS NULL OR
           lower_bound_denominator ~ '^[1-9][0-9]*$'),
  upper_bound_numerator TEXT
    CHECK (upper_bound_numerator IS NULL OR
           upper_bound_numerator ~ '^(0|[1-9][0-9]*)$'),
  upper_bound_denominator TEXT
    CHECK (upper_bound_denominator IS NULL OR
           upper_bound_denominator ~ '^[1-9][0-9]*$'),
  include_lower_bound BOOLEAN,
  include_upper_bound BOOLEAN,
  region_key TEXT,
  window_start_utc TIMESTAMPTZ,
  window_end_utc TIMESTAMPTZ,
  include_window_start BOOLEAN,
  include_window_end BOOLEAN,
  CHECK (
    (kind = 'flat' AND
      lower_bound_numerator IS NULL AND lower_bound_denominator IS NULL AND
      upper_bound_numerator IS NULL AND upper_bound_denominator IS NULL AND
      include_lower_bound IS NULL AND include_upper_bound IS NULL AND
      region_key IS NULL AND window_start_utc IS NULL AND
      window_end_utc IS NULL AND include_window_start IS NULL AND
      include_window_end IS NULL) OR
    (kind = 'perUnit' AND
      lower_bound_numerator IS NULL AND lower_bound_denominator IS NULL AND
      upper_bound_numerator IS NULL AND upper_bound_denominator IS NULL AND
      include_lower_bound IS NULL AND include_upper_bound IS NULL AND
      region_key IS NULL AND window_start_utc IS NULL AND
      window_end_utc IS NULL AND include_window_start IS NULL AND
      include_window_end IS NULL) OR
    (kind = 'band' AND
      lower_bound_numerator IS NOT NULL AND lower_bound_denominator IS NOT NULL AND
      upper_bound_numerator IS NOT NULL AND upper_bound_denominator IS NOT NULL AND
      include_lower_bound IS NOT NULL AND include_upper_bound IS NOT NULL AND
      lower_bound_numerator::numeric * upper_bound_denominator::numeric <=
        upper_bound_numerator::numeric * lower_bound_denominator::numeric AND
      region_key IS NULL AND window_start_utc IS NULL AND
      window_end_utc IS NULL AND include_window_start IS NULL AND
      include_window_end IS NULL) OR
    (kind = 'zone' AND
      lower_bound_numerator IS NULL AND lower_bound_denominator IS NULL AND
      upper_bound_numerator IS NULL AND upper_bound_denominator IS NULL AND
      include_lower_bound IS NULL AND include_upper_bound IS NULL AND
      region_key IS NOT NULL AND length(btrim(region_key)) > 0 AND
      window_start_utc IS NULL AND window_end_utc IS NULL AND
      include_window_start IS NULL AND include_window_end IS NULL) OR
    (kind = 'utcWindow' AND
      lower_bound_numerator IS NULL AND lower_bound_denominator IS NULL AND
      upper_bound_numerator IS NULL AND upper_bound_denominator IS NULL AND
      include_lower_bound IS NULL AND include_upper_bound IS NULL AND
      region_key IS NULL AND window_start_utc IS NOT NULL AND
      window_end_utc IS NOT NULL AND window_start_utc < window_end_utc AND
      include_window_start IS NOT NULL AND include_window_end IS NOT NULL)
  ),
  CHECK (
    (component = 'base' AND kind = 'flat') OR
    (component = 'distance' AND kind = 'perUnit' AND unit_key = 'km') OR
    (component = 'multiStore' AND kind = 'perUnit' AND
      unit_key IN ('storeCount', 'additionalStoreCount')) OR
    (component = 'wait' AND kind = 'perUnit') OR
    (component = 'heavyWeight' AND kind = 'band') OR
    (component = 'peak' AND kind = 'utcWindow') OR
    (component = 'zone' AND kind = 'zone') OR
    (component = 'optionalCustomer' AND kind = 'flat')
  ),
  UNIQUE (delivery_fee_version_id, rule_order)
);

CREATE UNIQUE INDEX delivery_fee_rules_priority_unique_idx
  ON delivery_fee_rules (delivery_fee_version_id, priority_order)
  WHERE enabled AND priority_order IS NOT NULL;

CREATE INDEX delivery_fee_versions_effective_idx
  ON delivery_fee_versions (region_key, effective_from DESC)
  WHERE state = 'approved';

INSERT INTO permissions (screen_key, action_key)
VALUES
  ('admin.pricing.fees', 'view'),
  ('admin.pricing.fees', 'add'),
  ('admin.pricing.fees', 'edit')
ON CONFLICT (screen_key, action_key) DO NOTHING;

CREATE OR REPLACE FUNCTION delivery_fee_versions_guard_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
  required_approval_status TEXT;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Delivery fee versions are immutable and cannot be deleted'
      USING ERRCODE = '55000';
  END IF;

  IF TG_OP = 'UPDATE' AND (
     NEW.delivery_fee_version_id IS DISTINCT FROM OLD.delivery_fee_version_id OR
     NEW.fx_rate_version_id IS DISTINCT FROM OLD.fx_rate_version_id OR
     NEW.currency IS DISTINCT FROM OLD.currency OR
     NEW.region_key IS DISTINCT FROM OLD.region_key OR
     NEW.effective_from IS DISTINCT FROM OLD.effective_from OR
     NEW.aggregation_policy IS DISTINCT FROM OLD.aggregation_policy OR
     NEW.created_by_account_id IS DISTINCT FROM OLD.created_by_account_id OR
     NEW.created_at IS DISTINCT FROM OLD.created_at) THEN
    RAISE EXCEPTION 'Delivery fee version terms are immutable'
      USING ERRCODE = '55000';
  END IF;

  IF OLD.state = 'draft' AND NEW.state = 'pending' AND
     OLD.approval_id IS NULL AND NEW.approval_id IS NOT NULL THEN
    required_approval_status := 'pending';
  ELSIF OLD.state = 'pending' AND NEW.state = 'approved' AND
        NEW.approval_id = OLD.approval_id THEN
    required_approval_status := 'approved';
  ELSIF OLD.state = 'pending' AND NEW.state = 'rejected' AND
        NEW.approval_id = OLD.approval_id THEN
    required_approval_status := 'rejected';
  ELSE
    RAISE EXCEPTION 'Invalid delivery fee version state transition'
      USING ERRCODE = '55000';
  END IF;

  IF NEW.state = 'pending' THEN
    IF NOT EXISTS (
      SELECT 1 FROM delivery_fee_rules
      WHERE delivery_fee_version_id = NEW.delivery_fee_version_id
    ) THEN
      RAISE EXCEPTION 'Delivery fee version requires explicit rules'
        USING ERRCODE = '23514';
    END IF;
    IF NEW.aggregation_policy = 'priorityOnly' AND EXISTS (
      SELECT 1 FROM delivery_fee_rules
      WHERE delivery_fee_version_id = NEW.delivery_fee_version_id
        AND enabled AND priority_order IS NULL
    ) THEN
      RAISE EXCEPTION 'Enabled priority-only rules require priority order'
        USING ERRCODE = '23514';
    END IF;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM sensitive_approval_requests AS approval
    WHERE approval.approval_id = NEW.approval_id
      AND approval.operation_key = 'admin.pricing.fees.activate'
      AND approval.target_resource_key = 'pricing.delivery_fee.version'
      AND approval.target_record_key = NEW.delivery_fee_version_id::TEXT
      AND approval.operation_parameters =
        jsonb_build_object('versionId', NEW.delivery_fee_version_id)
      AND approval.status = required_approval_status
  ) THEN
    RAISE EXCEPTION 'Delivery fee version requires its matching sensitive approval'
      USING ERRCODE = '55000';
  END IF;

  RETURN NEW;
END;
$$;

CREATE TRIGGER delivery_fee_versions_immutable_guard
  BEFORE UPDATE OR DELETE ON delivery_fee_versions
  FOR EACH ROW
  EXECUTE FUNCTION delivery_fee_versions_guard_mutation();

CREATE OR REPLACE FUNCTION delivery_fee_versions_reject_truncate()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'Delivery fee versions are immutable and cannot be truncated'
    USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER delivery_fee_versions_no_truncate
  BEFORE TRUNCATE ON delivery_fee_versions
  FOR EACH STATEMENT
  EXECUTE FUNCTION delivery_fee_versions_reject_truncate();

CREATE OR REPLACE FUNCTION delivery_fee_versions_validate_fx()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM fx_rate_versions AS fx
    WHERE fx.fx_rate_version_id = NEW.fx_rate_version_id
      AND fx.state = 'approved'
      AND fx.target_currency = NEW.currency
      AND fx.effective_from <= NEW.effective_from
  ) THEN
    RAISE EXCEPTION 'Delivery fee version requires an approved effective FX version'
      USING ERRCODE = '23514';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM store_branches WHERE delivery_zone = NEW.region_key
  ) THEN
    RAISE EXCEPTION 'Delivery fee version region must match a stored delivery zone'
      USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER delivery_fee_versions_fx_guard
  BEFORE INSERT ON delivery_fee_versions
  FOR EACH ROW
  EXECUTE FUNCTION delivery_fee_versions_validate_fx();

CREATE OR REPLACE FUNCTION delivery_fee_rules_guard_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
  version_state TEXT;
  version_region TEXT;
  fx_source_currency TEXT;
  fx_target_currency TEXT;
BEGIN
  IF TG_OP <> 'INSERT' THEN
    RAISE EXCEPTION 'Delivery fee rules are immutable'
      USING ERRCODE = '55000';
  END IF;

  SELECT version.state, version.region_key, fx.source_currency, fx.target_currency
  INTO version_state, version_region, fx_source_currency, fx_target_currency
  FROM delivery_fee_versions AS version
  INNER JOIN fx_rate_versions AS fx
    ON fx.fx_rate_version_id = version.fx_rate_version_id
  WHERE version.delivery_fee_version_id = NEW.delivery_fee_version_id;

  IF version_state IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'Rules can only be added to a draft delivery fee version'
      USING ERRCODE = '55000';
  END IF;
  IF NEW.currency NOT IN (fx_source_currency, fx_target_currency) THEN
    RAISE EXCEPTION 'Delivery fee rule currency is outside its FX version'
      USING ERRCODE = '23514';
  END IF;
  IF NEW.kind = 'zone' AND NEW.region_key IS DISTINCT FROM version_region THEN
    RAISE EXCEPTION 'Delivery fee zone rule must match its version region'
      USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER delivery_fee_rules_immutable_guard
  BEFORE INSERT OR UPDATE OR DELETE ON delivery_fee_rules
  FOR EACH ROW
  EXECUTE FUNCTION delivery_fee_rules_guard_mutation();

CREATE OR REPLACE FUNCTION delivery_fee_rules_reject_truncate()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'Delivery fee rules are immutable and cannot be truncated'
    USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER delivery_fee_rules_no_truncate
  BEFORE TRUNCATE ON delivery_fee_rules
  FOR EACH STATEMENT
  EXECUTE FUNCTION delivery_fee_rules_reject_truncate();
