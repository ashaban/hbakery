-- Lets a planned production item (or a whole batch) be cancelled when it
-- turns out it won't be produced, releasing its reserved ingredients back
-- to stock — previously the only way out was deleting the record, which
-- destroyed the plan's history along with it.
--
-- Cancellation is modelled as nullable columns rather than a status enum
-- so existing rows need no backfill and no new NOT NULL/CHECK constraint
-- lands on a live table: cancelled_at IS NULL means active, exactly as
-- every current row already is.

ALTER TABLE product_production
  ADD COLUMN IF NOT EXISTS cancelled_at TIMESTAMP,
  ADD COLUMN IF NOT EXISTS cancelled_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS cancel_reason TEXT;

-- Every read path filters on "not cancelled"; keep that cheap.
CREATE INDEX IF NOT EXISTS idx_product_production_cancelled_at
  ON product_production(cancelled_at);

INSERT INTO tasks (code, display, category)
VALUES ('can_cancel_production', 'Can cancel production', 'Productions')
ON CONFLICT (code) DO NOTHING;

-- Grant to whoever can already delete a production: cancelling is strictly
-- less destructive than the delete they can already do, so this adds no
-- new privilege to anyone while keeping the two independently assignable
-- going forward.
INSERT INTO role_tasks (role_id, task_id)
SELECT rt.role_id, t.id
FROM role_tasks rt
JOIN tasks existing ON existing.id = rt.task_id AND existing.code = 'can_delete_production'
CROSS JOIN tasks t
WHERE t.code = 'can_cancel_production'
ON CONFLICT DO NOTHING;
