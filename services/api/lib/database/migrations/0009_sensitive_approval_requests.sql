CREATE TABLE sensitive_approval_requests (
  approval_id BIGSERIAL PRIMARY KEY,
  operation_key TEXT NOT NULL
    CHECK (length(btrim(operation_key)) > 0),
  target_resource_key TEXT NOT NULL
    CHECK (length(btrim(target_resource_key)) > 0),
  target_record_key TEXT NOT NULL
    CHECK (length(btrim(target_record_key)) > 0),
  requester_account_id BIGINT NOT NULL
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  requested_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  request_audit_event_id BIGINT NOT NULL UNIQUE
    REFERENCES audit_events (event_id) ON DELETE RESTRICT,
  status TEXT NOT NULL
    CHECK (status IN ('pending', 'approved', 'rejected')),
  reviewer_account_id BIGINT
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  reviewed_at TIMESTAMPTZ,
  review_audit_event_id BIGINT UNIQUE
    REFERENCES audit_events (event_id) ON DELETE RESTRICT,
  CHECK (
    (status = 'pending' AND reviewer_account_id IS NULL AND reviewed_at IS NULL
      AND review_audit_event_id IS NULL)
    OR
    (status IN ('approved', 'rejected') AND reviewer_account_id IS NOT NULL
      AND reviewed_at IS NOT NULL AND review_audit_event_id IS NOT NULL)
  )
);

CREATE INDEX sensitive_approval_requests_pending_time_idx
  ON sensitive_approval_requests (requested_at, approval_id)
  WHERE status = 'pending';

CREATE INDEX sensitive_approval_requests_requester_idx
  ON sensitive_approval_requests (requester_account_id, requested_at);
