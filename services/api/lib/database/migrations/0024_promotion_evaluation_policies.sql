ALTER TABLE promotion_definition_versions
  ADD COLUMN customer_segment_match_mode TEXT NOT NULL DEFAULT 'any'
    CHECK (customer_segment_match_mode IN ('any', 'all')),
  ADD COLUMN fixed_discount_multiplicity TEXT NOT NULL DEFAULT 'perCart'
    CHECK (fixed_discount_multiplicity IN ('perCart', 'perEligibleUnit'));

ALTER TABLE promotion_definition_versions
  DROP CONSTRAINT promotion_definition_versions_funding_source_check;

ALTER TABLE promotion_definition_versions
  ADD CONSTRAINT promotion_definition_versions_funding_source_check
    CHECK (funding_source IN ('platform', 'store', 'merchantCommission')),
  ADD CONSTRAINT promotion_definition_versions_funding_scope_check
    CHECK (
      (funding_source = 'platform' AND funding_store_id IS NULL) OR
      (funding_source IN ('store', 'merchantCommission') AND funding_store_id IS NOT NULL)
    ),
  ADD CONSTRAINT promotion_merchant_commission_delivery_only_check
    CHECK (funding_source <> 'merchantCommission' OR
           kind IN ('freeDelivery', 'discountedDelivery'));

DO $$
DECLARE constraint_name TEXT;
BEGIN
  FOR constraint_name IN
    SELECT conname FROM pg_constraint
    WHERE conrelid = 'promotion_definition_versions'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%funding_source%'
      AND pg_get_constraintdef(oid) LIKE '%funding_store_id%'
      AND conname <> 'promotion_definition_versions_funding_scope_check'
  LOOP
    EXECUTE format('ALTER TABLE promotion_definition_versions DROP CONSTRAINT %I', constraint_name);
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION promotion_definition_versions_policy_immutable()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.customer_segment_match_mode IS DISTINCT FROM OLD.customer_segment_match_mode OR
     NEW.fixed_discount_multiplicity IS DISTINCT FROM OLD.fixed_discount_multiplicity THEN
    RAISE EXCEPTION 'Promotion evaluation policies are immutable' USING ERRCODE = '55000';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER promotion_definition_versions_policy_immutable_guard
  BEFORE UPDATE ON promotion_definition_versions
  FOR EACH ROW EXECUTE FUNCTION promotion_definition_versions_policy_immutable();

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
    (NEW.funding_source IN ('store', 'merchantCommission') AND NOT EXISTS (
      SELECT 1 FROM stores WHERE store_id = NEW.funding_store_id
    ))
  ) THEN
    RAISE EXCEPTION 'Promotion references must exist' USING ERRCODE = '23503';
  END IF;
  IF NEW.state IN ('pending', 'approved') AND EXISTS (
    SELECT 1 FROM jsonb_array_elements(NEW.customer_segment_keys) AS item(value)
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
          CASE WHEN other.ends_at IS NULL THEN ')'
               WHEN other.include_end THEN ']'
               ELSE ')' END)
          && tstzrange(NEW.starts_at, NEW.ends_at, start_bound || end_bound)
    ) THEN
      RAISE EXCEPTION 'Approved promotion versions cannot overlap'
        USING ERRCODE = '23P01';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
