-- Tracks money the business has lent out: to staff (recoverable via salary
-- deduction) or to people outside the company (recoverable via manual
-- repayment). Same shape as the customer-debt feature (a debt + full
-- repayment history), just flowing the opposite direction.

-- Reusable directory for external (non-staff) borrowers, so a repeat
-- borrower can be picked from a list instead of retyped each time.
CREATE TABLE IF NOT EXISTS borrower (
  id SERIAL PRIMARY KEY,
  name VARCHAR(150) NOT NULL,
  phone VARCHAR(50),
  notes TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

-- A loan belongs to exactly one borrower: either a staff member or an
-- external borrower, never both and never neither.
CREATE TABLE IF NOT EXISTS loan (
  id SERIAL PRIMARY KEY,
  staff_id INTEGER REFERENCES staff(id) ON DELETE RESTRICT,
  borrower_id INTEGER REFERENCES borrower(id) ON DELETE RESTRICT,
  amount NUMERIC(14,2) NOT NULL CHECK (amount > 0),
  loan_date DATE NOT NULL DEFAULT CURRENT_DATE,
  reason TEXT,
  created_by INTEGER,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  CONSTRAINT loan_exactly_one_borrower CHECK (
    (staff_id IS NOT NULL)::int + (borrower_id IS NOT NULL)::int = 1
  )
);

CREATE INDEX IF NOT EXISTS idx_loan_staff ON loan(staff_id);
CREATE INDEX IF NOT EXISTS idx_loan_borrower ON loan(borrower_id);

-- Full repayment history per loan, including salary-deduction repayments
-- (method = 'SALARY_DEDUCTION') so there's an audit trail of exactly when
-- and how a loan got paid down.
CREATE TABLE IF NOT EXISTS loan_repayment (
  id SERIAL PRIMARY KEY,
  loan_id INTEGER NOT NULL REFERENCES loan(id) ON DELETE CASCADE,
  amount NUMERIC(14,2) NOT NULL CHECK (amount > 0),
  repayment_date DATE NOT NULL DEFAULT CURRENT_DATE,
  method TEXT,
  reference TEXT,
  received_by INTEGER,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_loan_repayment_loan ON loan_repayment(loan_id);

-- Permissions
INSERT INTO tasks (code, display, category) VALUES
  ('can_see_loans', 'Can see loans', 'Loans'),
  ('can_add_loan', 'Can add loan', 'Loans'),
  ('can_add_loan_payment', 'Can add loan payment', 'Loans'),
  ('can_delete_loan', 'Can delete loan', 'Loans')
ON CONFLICT (code) DO NOTHING;

INSERT INTO role_tasks (role_id, task_id)
SELECT r.id, t.id
FROM roles r
CROSS JOIN tasks t
WHERE r.name = 'admin'
  AND t.code IN ('can_see_loans', 'can_add_loan', 'can_add_loan_payment', 'can_delete_loan')
ON CONFLICT DO NOTHING;
