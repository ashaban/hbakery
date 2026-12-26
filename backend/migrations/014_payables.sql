-- Tracks money the business OWES: to staff (e.g. unpaid wages/reimbursement)
-- or to people outside the company (e.g. a supplier, landlord, anyone).
-- The mirror image of the loan feature (money the business lent OUT) —
-- same shape, opposite direction: a payable + full payment history, with
-- overpayment protection.

-- Reusable directory for external creditors, so a repeat creditor can be
-- picked from a list instead of retyped each time. Mirrors `borrower`.
CREATE TABLE IF NOT EXISTS creditor (
  id SERIAL PRIMARY KEY,
  name VARCHAR(150) NOT NULL,
  phone VARCHAR(50),
  notes TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

-- A payable belongs to exactly one party: either a staff member or an
-- external creditor, never both and never neither.
CREATE TABLE IF NOT EXISTS payable (
  id SERIAL PRIMARY KEY,
  staff_id INTEGER REFERENCES staff(id) ON DELETE RESTRICT,
  creditor_id INTEGER REFERENCES creditor(id) ON DELETE RESTRICT,
  amount NUMERIC(14,2) NOT NULL CHECK (amount > 0),
  payable_date DATE NOT NULL DEFAULT CURRENT_DATE,
  reason TEXT,
  created_by INTEGER,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  CONSTRAINT payable_exactly_one_party CHECK (
    (staff_id IS NOT NULL)::int + (creditor_id IS NOT NULL)::int = 1
  )
);

CREATE INDEX IF NOT EXISTS idx_payable_staff ON payable(staff_id);
CREATE INDEX IF NOT EXISTS idx_payable_creditor ON payable(creditor_id);

-- Full payment history per payable, so there's an audit trail of exactly
-- when and how each amount owed got paid down.
CREATE TABLE IF NOT EXISTS payable_payment (
  id SERIAL PRIMARY KEY,
  payable_id INTEGER NOT NULL REFERENCES payable(id) ON DELETE CASCADE,
  amount NUMERIC(14,2) NOT NULL CHECK (amount > 0),
  payment_date DATE NOT NULL DEFAULT CURRENT_DATE,
  method TEXT,
  reference TEXT,
  paid_by INTEGER,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_payable_payment_payable ON payable_payment(payable_id);

-- Permissions
INSERT INTO tasks (code, display, category) VALUES
  ('can_see_payables', 'Can see payables', 'Payables'),
  ('can_add_payable', 'Can add payable', 'Payables'),
  ('can_add_payable_payment', 'Can add payable payment', 'Payables'),
  ('can_delete_payable', 'Can delete payable', 'Payables')
ON CONFLICT (code) DO NOTHING;

INSERT INTO role_tasks (role_id, task_id)
SELECT r.id, t.id
FROM roles r
CROSS JOIN tasks t
WHERE r.name = 'admin'
  AND t.code IN ('can_see_payables', 'can_add_payable', 'can_add_payable_payment', 'can_delete_payable')
ON CONFLICT DO NOTHING;
