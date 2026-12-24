CREATE TABLE merchant_agreement_versions (
  agreement_version_id BIGSERIAL PRIMARY KEY,
  store_id BIGINT NOT NULL REFERENCES stores (store_id) ON DELETE RESTRICT,
  scope TEXT NOT NULL CHECK (scope IN ('store', 'branch')),
  branch_id BIGINT REFERENCES store_branches (branch_id) ON DELETE RESTRICT,
  kind TEXT NOT NULL CHECK (kind IN ('percentageOfInvoice', 'fixedPerOrder')),
  amount_numerator TEXT NOT NULL
    CHECK (amount_numerator ~ '^(0|[1-9][0-9]*)$' AND
           amount_numerator::numeric <= 9223372036854775807),
  amount_denominator TEXT NOT NULL
    CHECK (amount_denominator ~ '^[1-9][0-9]*$' AND
           amount_denominator::numeric <= 9223372036854775807),
  currency TEXT NOT NULL CHECK (currency IN ('USD', 'LBP')),
  rounding_mode TEXT NOT NULL CHECK (
    rounding_mode IN ('towardZero', 'awayFromZero', 'floor', 'ceiling', 'halfUp', 'halfEven')
  ),
  fx_rate_version_id BIGINT
    REFERENCES fx_rate_versions (fx_rate_version_id) ON DELETE RESTRICT,
  priority INTEGER,
  selection_policy TEXT NOT NULL
    CHECK (selection_policy IN ('lowestPriorityWins', 'highestPriorityWins')),
  invoice_basis_key TEXT,
  effective_from TIMESTAMPTZ NOT NULL,
  include_effective_from BOOLEAN NOT NULL,
  effective_until TIMESTAMPTZ,
  include_effective_until BOOLEAN,
  state TEXT NOT NULL CHECK (state IN ('draft', 'pending', 'approved', 'rejected')),
  approval_id BIGINT UNIQUE
    REFERENCES sensitive_approval_requests (approval_id) ON DELETE RESTRICT,
  created_by_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CHECK (
    (scope = 'store' AND branch_id IS NULL) OR
    (scope = 'branch' AND branch_id IS NOT NULL)
  ),
  CHECK (
    (kind = 'percentageOfInvoice' AND invoice_basis_key IS NOT NULL AND
      length(btrim(invoice_basis_key)) > 0) OR
    (kind = 'fixedPerOrder' AND invoice_basis_key IS NULL AND
      fx_rate_version_id IS NULL)
  ),
  CHECK (
    (effective_until IS NULL AND include_effective_until IS NULL) OR
    (effective_until IS NOT NULL AND include_effective_until IS NOT NULL AND
      (effective_until > effective_from OR
       (effective_until = effective_from AND include_effective_from AND
        include_effective_until)))
  ),
  CHECK (
    (state = 'draft' AND approval_id IS NULL) OR
    (state IN ('pending', 'approved', 'rejected') AND approval_id IS NOT NULL)
  ),
  UNIQUE (store_id, scope, branch_id, kind, effective_from)
);

CREATE TABLE merchant_subscription_versions (
  subscription_version_id BIGSERIAL PRIMARY KEY,
  store_id BIGINT NOT NULL REFERENCES stores (store_id) ON DELETE RESTRICT,
  fee_minor TEXT,
  fee_currency TEXT CHECK (fee_currency IS NULL OR fee_currency IN ('USD', 'LBP')),
  status TEXT NOT NULL CHECK (status IN ('active', 'inactive')),
  effective_from TIMESTAMPTZ NOT NULL,
  include_effective_from BOOLEAN NOT NULL,
  effective_until TIMESTAMPTZ,
  include_effective_until BOOLEAN,
  state TEXT NOT NULL CHECK (state IN ('draft', 'pending', 'approved', 'rejected')),
  approval_id BIGINT UNIQUE
    REFERENCES sensitive_approval_requests (approval_id) ON DELETE RESTRICT,
  created_by_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CHECK (
    (status = 'active' AND fee_minor IS NOT NULL AND
      fee_minor ~ '^(0|[1-9][0-9]*)$' AND
      fee_minor::numeric <= 9223372036854775807 AND fee_currency IS NOT NULL) OR
    (status = 'inactive' AND fee_minor IS NULL AND fee_currency IS NULL)
  ),
  CHECK (
    (effective_until IS NULL AND include_effective_until IS NULL) OR
    (effective_until IS NOT NULL AND include_effective_until IS NOT NULL AND
      (effective_until > effective_from OR
       (effective_until = effective_from AND include_effective_from AND
        include_effective_until)))
  ),
  CHECK (
    (state = 'draft' AND approval_id IS NULL) OR
    (state IN ('pending', 'approved', 'rejected') AND approval_id IS NOT NULL)
  ),
  UNIQUE (store_id, effective_from)
);

CREATE INDEX merchant_agreement_versions_scope_time_idx
  ON merchant_agreement_versions (store_id, branch_id, effective_from DESC)
  WHERE state = 'approved';
CREATE INDEX merchant_subscription_versions_store_time_idx
  ON merchant_subscription_versions (store_id, effective_from DESC)
  WHERE state = 'approved';

INSERT INTO permissions (screen_key, action_key)
VALUES
  ('admin.pricing.merchant_agreements', 'view'),
  ('admin.pricing.merchant_agreements', 'add'),
  ('admin.pricing.merchant_agreements', 'edit')
ON CONFLICT (screen_key, action_key) DO NOTHING;

CREATE OR REPLACE FUNCTION merchant_agreement_versions_guard_mutation()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
  required_status TEXT;
  start_bound TEXT;
  end_bound TEXT;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Merchant agreement versions cannot be deleted' USING ERRCODE = '55000';
  END IF;
  IF TG_OP = 'UPDATE' AND (
    NEW.agreement_version_id IS DISTINCT FROM OLD.agreement_version_id OR
    NEW.store_id IS DISTINCT FROM OLD.store_id OR NEW.scope IS DISTINCT FROM OLD.scope OR
    NEW.branch_id IS DISTINCT FROM OLD.branch_id OR NEW.kind IS DISTINCT FROM OLD.kind OR
    NEW.amount_numerator IS DISTINCT FROM OLD.amount_numerator OR
    NEW.amount_denominator IS DISTINCT FROM OLD.amount_denominator OR
    NEW.currency IS DISTINCT FROM OLD.currency OR
    NEW.rounding_mode IS DISTINCT FROM OLD.rounding_mode OR
    NEW.fx_rate_version_id IS DISTINCT FROM OLD.fx_rate_version_id OR
    NEW.priority IS DISTINCT FROM OLD.priority OR
    NEW.selection_policy IS DISTINCT FROM OLD.selection_policy OR
    NEW.invoice_basis_key IS DISTINCT FROM OLD.invoice_basis_key OR
    NEW.effective_from IS DISTINCT FROM OLD.effective_from OR
    NEW.include_effective_from IS DISTINCT FROM OLD.include_effective_from OR
    NEW.effective_until IS DISTINCT FROM OLD.effective_until OR
    NEW.include_effective_until IS DISTINCT FROM OLD.include_effective_until OR
    NEW.created_by_account_id IS DISTINCT FROM OLD.created_by_account_id OR
    NEW.created_at IS DISTINCT FROM OLD.created_at
  ) THEN
    RAISE EXCEPTION 'Merchant agreement terms are immutable' USING ERRCODE = '55000';
  END IF;
  IF OLD.state = 'draft' AND NEW.state = 'pending' AND
     OLD.approval_id IS NULL AND NEW.approval_id IS NOT NULL THEN
    required_status := 'pending';
  ELSIF OLD.state = 'pending' AND NEW.state IN ('approved', 'rejected') AND
        NEW.approval_id = OLD.approval_id THEN
    required_status := NEW.state;
  ELSE
    RAISE EXCEPTION 'Invalid merchant agreement state transition' USING ERRCODE = '55000';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sensitive_approval_requests a
    WHERE a.approval_id = NEW.approval_id
      AND a.operation_key = 'admin.pricing.merchant_agreements.activate'
      AND a.target_resource_key = 'pricing.merchant_agreement.version'
      AND a.target_record_key = NEW.agreement_version_id::TEXT
      AND a.operation_parameters = jsonb_build_object('versionId', NEW.agreement_version_id)
      AND a.status = required_status
  ) THEN
    RAISE EXCEPTION 'Merchant agreement requires matching approval' USING ERRCODE = '55000';
  END IF;
  IF NEW.state = 'pending' AND NEW.scope = 'branch' AND NOT EXISTS (
    SELECT 1 FROM store_branches b
    WHERE b.branch_id = NEW.branch_id AND b.store_id = NEW.store_id
  ) THEN
    RAISE EXCEPTION 'Branch does not belong to store' USING ERRCODE = '23503';
  END IF;
  IF NEW.state = 'pending' AND NEW.fx_rate_version_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM fx_rate_versions fx
    WHERE fx.fx_rate_version_id = NEW.fx_rate_version_id AND fx.state = 'approved'
      AND fx.target_currency = NEW.currency
      AND fx.source_currency <> fx.target_currency
  ) THEN
    RAISE EXCEPTION 'Linked FX version is not approved' USING ERRCODE = '23514';
  END IF;
  IF NEW.state = 'approved' THEN
    start_bound := CASE WHEN NEW.include_effective_from THEN '[' ELSE '(' END;
    end_bound := CASE
      WHEN NEW.effective_until IS NULL THEN ')'
      WHEN NEW.include_effective_until THEN ']'
      ELSE ')'
    END;
    PERFORM pg_advisory_xact_lock(
      hashtextextended(NEW.store_id::TEXT || ':' || NEW.scope || ':' ||
        coalesce(NEW.branch_id::TEXT, ''), 0)
    );
    IF EXISTS (
      SELECT 1 FROM merchant_agreement_versions other
      WHERE other.agreement_version_id <> NEW.agreement_version_id
        AND other.store_id = NEW.store_id AND other.scope = NEW.scope
        AND other.branch_id IS NOT DISTINCT FROM NEW.branch_id
        AND other.state = 'approved'
        AND tstzrange(other.effective_from, other.effective_until,
          CASE WHEN other.include_effective_from THEN '[' ELSE '(' END ||
          CASE
            WHEN other.effective_until IS NULL THEN ')'
            WHEN other.include_effective_until THEN ']'
            ELSE ')'
          END)
          && tstzrange(NEW.effective_from, NEW.effective_until,
            start_bound || end_bound)
    ) THEN
      RAISE EXCEPTION 'Overlapping approved merchant agreements' USING ERRCODE = '23P01';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER merchant_agreement_versions_immutable_guard
  BEFORE UPDATE OR DELETE ON merchant_agreement_versions
  FOR EACH ROW EXECUTE FUNCTION merchant_agreement_versions_guard_mutation();

CREATE OR REPLACE FUNCTION merchant_agreement_versions_reject_truncate()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'Merchant agreement versions cannot be truncated' USING ERRCODE = '55000';
END;
$$;
CREATE TRIGGER merchant_agreement_versions_no_truncate
  BEFORE TRUNCATE ON merchant_agreement_versions
  FOR EACH STATEMENT EXECUTE FUNCTION merchant_agreement_versions_reject_truncate();

CREATE OR REPLACE FUNCTION merchant_subscription_versions_guard_mutation()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
  required_status TEXT;
  start_bound TEXT;
  end_bound TEXT;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Merchant subscription versions cannot be deleted' USING ERRCODE = '55000';
  END IF;
  IF TG_OP = 'UPDATE' AND (
    NEW.subscription_version_id IS DISTINCT FROM OLD.subscription_version_id OR
    NEW.store_id IS DISTINCT FROM OLD.store_id OR NEW.fee_minor IS DISTINCT FROM OLD.fee_minor OR
    NEW.fee_currency IS DISTINCT FROM OLD.fee_currency OR NEW.status IS DISTINCT FROM OLD.status OR
    NEW.effective_from IS DISTINCT FROM OLD.effective_from OR
    NEW.include_effective_from IS DISTINCT FROM OLD.include_effective_from OR
    NEW.effective_until IS DISTINCT FROM OLD.effective_until OR
    NEW.include_effective_until IS DISTINCT FROM OLD.include_effective_until OR
    NEW.created_by_account_id IS DISTINCT FROM OLD.created_by_account_id OR
    NEW.created_at IS DISTINCT FROM OLD.created_at
  ) THEN
    RAISE EXCEPTION 'Merchant subscription terms are immutable' USING ERRCODE = '55000';
  END IF;
  IF OLD.state = 'draft' AND NEW.state = 'pending' AND
     OLD.approval_id IS NULL AND NEW.approval_id IS NOT NULL THEN
    required_status := 'pending';
  ELSIF OLD.state = 'pending' AND NEW.state IN ('approved', 'rejected') AND
        NEW.approval_id = OLD.approval_id THEN
    required_status := NEW.state;
  ELSE
    RAISE EXCEPTION 'Invalid subscription state transition' USING ERRCODE = '55000';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sensitive_approval_requests a
    WHERE a.approval_id = NEW.approval_id
      AND a.operation_key = 'admin.pricing.merchant_subscriptions.activate'
      AND a.target_resource_key = 'pricing.merchant_subscription.version'
      AND a.target_record_key = NEW.subscription_version_id::TEXT
      AND a.operation_parameters = jsonb_build_object('subscriptionVersionId', NEW.subscription_version_id)
      AND a.status = required_status
  ) THEN
    RAISE EXCEPTION 'Subscription requires matching approval' USING ERRCODE = '55000';
  END IF;
  IF NEW.state = 'approved' THEN
    start_bound := CASE WHEN NEW.include_effective_from THEN '[' ELSE '(' END;
    end_bound := CASE
      WHEN NEW.effective_until IS NULL THEN ')'
      WHEN NEW.include_effective_until THEN ']'
      ELSE ')'
    END;
    PERFORM pg_advisory_xact_lock(
      hashtextextended('subscription:' || NEW.store_id::TEXT, 0)
    );
    IF EXISTS (
      SELECT 1 FROM merchant_subscription_versions other
      WHERE other.subscription_version_id <> NEW.subscription_version_id
        AND other.store_id = NEW.store_id AND other.state = 'approved'
        AND tstzrange(other.effective_from, other.effective_until,
          CASE WHEN other.include_effective_from THEN '[' ELSE '(' END ||
          CASE
            WHEN other.effective_until IS NULL THEN ')'
            WHEN other.include_effective_until THEN ']'
            ELSE ')'
          END)
          && tstzrange(NEW.effective_from, NEW.effective_until,
            start_bound || end_bound)
    ) THEN
      RAISE EXCEPTION 'Overlapping approved subscription versions' USING ERRCODE = '23P01';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER merchant_subscription_versions_immutable_guard
  BEFORE UPDATE OR DELETE ON merchant_subscription_versions
  FOR EACH ROW EXECUTE FUNCTION merchant_subscription_versions_guard_mutation();

CREATE OR REPLACE FUNCTION merchant_subscription_versions_reject_truncate()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'Merchant subscription versions cannot be truncated' USING ERRCODE = '55000';
END;
$$;
CREATE TRIGGER merchant_subscription_versions_no_truncate
  BEFORE TRUNCATE ON merchant_subscription_versions
  FOR EACH STATEMENT EXECUTE FUNCTION merchant_subscription_versions_reject_truncate();
