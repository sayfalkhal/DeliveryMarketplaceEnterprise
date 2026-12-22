ALTER TABLE customer_otp_challenges
  ADD COLUMN IF NOT EXISTS requested_at TIMESTAMPTZ NOT NULL DEFAULT now();

CREATE INDEX IF NOT EXISTS customer_otp_account_requested_at_idx
  ON customer_otp_challenges (account_id, requested_at DESC);
