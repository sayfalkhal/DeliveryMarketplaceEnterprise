ALTER TABLE permissions
  DROP CONSTRAINT permissions_action_key_check;

ALTER TABLE permissions
  ADD CONSTRAINT permissions_action_key_check
  CHECK (action_key IN ('view', 'add', 'edit', 'delete', 'print', 'approve'));

INSERT INTO permissions (screen_key, action_key)
VALUES ('admin.approvals', 'approve')
ON CONFLICT (screen_key, action_key) DO NOTHING;
