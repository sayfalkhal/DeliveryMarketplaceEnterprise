ALTER TABLE branch_item_price_history
  ADD COLUMN actor_account_id BIGINT
    REFERENCES accounts (account_id) ON DELETE RESTRICT,
  ADD COLUMN change_reference TEXT
    CHECK (change_reference IS NULL OR
           (btrim(change_reference) <> '' AND length(change_reference) <= 128));
