-- Audit log: a record of significant actions users take in the system
-- (stock transfers, sales, production, give-outs, expenditures, loans,
-- purchases, quality adjustments, user/role management, logins), so an
-- admin can answer "who did what, where, and when" from the UI.

CREATE TABLE IF NOT EXISTS audit_log (
  id SERIAL PRIMARY KEY,
  user_id INTEGER REFERENCES users(id) ON DELETE SET NULL,
  user_name TEXT,
  action TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id INTEGER,
  outlet_id INTEGER REFERENCES outlet(id) ON DELETE SET NULL,
  description TEXT NOT NULL,
  details JSONB,
  created_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_audit_log_created_at ON audit_log(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_audit_log_user ON audit_log(user_id);
CREATE INDEX IF NOT EXISTS idx_audit_log_entity ON audit_log(entity_type, entity_id);
CREATE INDEX IF NOT EXISTS idx_audit_log_outlet ON audit_log(outlet_id);

INSERT INTO tasks (code, display, category)
VALUES ('can_see_audit_log', 'Can see audit log', 'Settings')
ON CONFLICT (code) DO NOTHING;

INSERT INTO role_tasks (role_id, task_id)
SELECT r.id, t.id FROM roles r, tasks t
WHERE r.name = 'admin' AND t.code = 'can_see_audit_log'
ON CONFLICT DO NOTHING;
