CREATE TABLE fx_rate_versions (
  fx_rate_version_id BIGSERIAL PRIMARY KEY,
  source_currency TEXT NOT NULL CHECK (source_currency IN ('USD', 'LBP')),
  target_currency TEXT NOT NULL CHECK (target_currency IN ('USD', 'LBP')),
  rate_numerator TEXT NOT NULL
    CHECK (rate_numerator ~ '^[1-9][0-9]*$'),
  rate_denominator TEXT NOT NULL
    CHECK (rate_denominator ~ '^[1-9][0-9]*$'),
  margin_numerator TEXT NOT NULL
    CHECK (margin_numerator ~ '^(0|[1-9][0-9]*|-[1-9][0-9]*)$'),
  margin_denominator TEXT NOT NULL
    CHECK (margin_denominator ~ '^[1-9][0-9]*$'),
  rounding_mode TEXT NOT NULL CHECK (
    rounding_mode IN (
      'towardZero', 'awayFromZero', 'floor', 'ceiling', 'halfUp', 'halfEven'
    )
  ),
  effective_from TIMESTAMPTZ NOT NULL,
  state TEXT NOT NULL CHECK (state IN ('draft', 'pending', 'approved', 'rejected')),
  approval_id BIGINT UNIQUE
    REFERENCES sensitive_approval_requests (approval_id) ON DELETE RESTRICT,
  created_by_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CHECK (source_currency <> target_currency),
  CHECK (margin_denominator::numeric + margin_numerator::numeric > 0),
  CHECK (
    (state = 'draft' AND approval_id IS NULL) OR
    (state IN ('pending', 'approved', 'rejected') AND approval_id IS NOT NULL)
  ),
  UNIQUE (source_currency, target_currency, effective_from)
);

CREATE INDEX fx_rate_versions_state_effective_idx
  ON fx_rate_versions (source_currency, target_currency, effective_from DESC)
  WHERE state = 'approved';

INSERT INTO permissions (screen_key, action_key)
VALUES
  ('admin.pricing.fx', 'view'),
  ('admin.pricing.fx', 'add'),
  ('admin.pricing.fx', 'edit')
ON CONFLICT (screen_key, action_key) DO NOTHING;

CREATE OR REPLACE FUNCTION fx_rate_versions_guard_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
  required_approval_status TEXT;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'FX rate versions are immutable and cannot be deleted'
      USING ERRCODE = '55000';
  END IF;

  IF NEW.fx_rate_version_id IS DISTINCT FROM OLD.fx_rate_version_id OR
     NEW.source_currency IS DISTINCT FROM OLD.source_currency OR
     NEW.target_currency IS DISTINCT FROM OLD.target_currency OR
     NEW.rate_numerator IS DISTINCT FROM OLD.rate_numerator OR
     NEW.rate_denominator IS DISTINCT FROM OLD.rate_denominator OR
     NEW.margin_numerator IS DISTINCT FROM OLD.margin_numerator OR
     NEW.margin_denominator IS DISTINCT FROM OLD.margin_denominator OR
     NEW.rounding_mode IS DISTINCT FROM OLD.rounding_mode OR
     NEW.effective_from IS DISTINCT FROM OLD.effective_from OR
     NEW.created_by_account_id IS DISTINCT FROM OLD.created_by_account_id OR
     NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'FX rate version terms are immutable'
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
    RAISE EXCEPTION 'Invalid FX rate version state transition'
      USING ERRCODE = '55000';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM sensitive_approval_requests AS approval
    WHERE approval.approval_id = NEW.approval_id
      AND approval.operation_key = 'admin.pricing.fx.activate'
      AND approval.target_resource_key = 'pricing.fx.version'
      AND approval.target_record_key = NEW.fx_rate_version_id::TEXT
      AND approval.operation_parameters =
        jsonb_build_object('versionId', NEW.fx_rate_version_id)
      AND approval.status = required_approval_status
  ) THEN
    RAISE EXCEPTION 'FX rate version requires its matching sensitive approval'
      USING ERRCODE = '55000';
  END IF;

  RETURN NEW;
END;
$$;

CREATE TRIGGER fx_rate_versions_immutable_guard
  BEFORE UPDATE OR DELETE ON fx_rate_versions
  FOR EACH ROW
  EXECUTE FUNCTION fx_rate_versions_guard_mutation();

CREATE OR REPLACE FUNCTION fx_rate_versions_reject_truncate()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'FX rate versions are immutable and cannot be truncated'
    USING ERRCODE = '55000';
END;
$$;

CREATE TRIGGER fx_rate_versions_no_truncate
  BEFORE TRUNCATE ON fx_rate_versions
  FOR EACH STATEMENT
  EXECUTE FUNCTION fx_rate_versions_reject_truncate();
