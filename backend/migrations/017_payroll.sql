-- Payroll module.
--
-- Adapted from ITSF-IMS's payroll engine, simplified for how hbakery
-- actually runs:
--   * No preparer/approver split — one action generates a period, edits
--     are made directly while it's a DRAFT, and the same action pays it.
--     hbakery has no DFA/CEO workflow roles; can_manage_payroll covers
--     the whole thing.
--   * Basic pay comes straight from staff.salary rather than a separate
--     historical salary ledger — hbakery has no such ledger today, and
--     the figure is snapshotted onto the payslip at generation time, so
--     a later raise never rewrites an already-generated month.
--   * Salary advances/loans are NOT a parallel table. hbakery already
--     has loan/loan_repayment for money lent to staff — a loan can be
--     recovered through payroll, and paying the period inserts a real
--     loan_repayment (method 'SALARY_DEDUCTION', a value that table's
--     own comment already anticipated). While a period is still a
--     draft, the planned recovery lives only as a payroll_slip_deduction
--     row — nothing touches the loan until the period is actually paid.
--   * hbakery's `users` (logins) and `staff` (employees) are separate
--     tables with no link between them, so there is no "view your own
--     payslip" self-service here — payroll is a back-office screen,
--     payslips are printed and handed over.
--
-- Statutory calculation is unchanged from ITSF-IMS: PAYE is progressive
-- on total taxable income (so it's assessed on the payslip as a whole,
-- never per allowance), and every figure is snapshotted at generation
-- time.

-- ─────────────────────────────────────────────────────────────────────
-- 1. Pay structure catalogues
-- ─────────────────────────────────────────────────────────────────────

-- Presentation grouping only — does not classify staff. Someone drawing
-- both a transport and a responsibility allowance appears under both.
CREATE TABLE IF NOT EXISTS pay_group (
  id SERIAL PRIMARY KEY,
  code TEXT UNIQUE NOT NULL,
  display TEXT NOT NULL,
  description TEXT,
  sort_order INTEGER NOT NULL DEFAULT 100,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

-- Allowances only — basic salary is staff.salary, not a component, so it
-- can never drift out of step with what Staffs.vue shows.
CREATE TABLE IF NOT EXISTS pay_component (
  id SERIAL PRIMARY KEY,
  code TEXT UNIQUE NOT NULL,
  display TEXT NOT NULL,
  description TEXT,
  pay_group_id INTEGER NOT NULL REFERENCES pay_group(id) ON DELETE RESTRICT,
  default_amount NUMERIC(14,2) NOT NULL DEFAULT 0,
  -- Which statutory bases this component feeds — kept per component
  -- since e.g. a transport refund is typically neither.
  is_taxable BOOLEAN NOT NULL DEFAULT true,
  is_pensionable BOOLEAN NOT NULL DEFAULT true,
  sort_order INTEGER NOT NULL DEFAULT 100,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_pay_component_group ON pay_component(pay_group_id);

-- Standing allowances: what a staff member draws every month, until
-- changed. A period is generated from these rather than retyped, and
-- effective dates mean a raise never rewrites history.
CREATE TABLE IF NOT EXISTS staff_pay_component (
  id SERIAL PRIMARY KEY,
  staff_id INTEGER NOT NULL REFERENCES staff(id) ON DELETE CASCADE,
  component_id INTEGER NOT NULL REFERENCES pay_component(id) ON DELETE RESTRICT,
  amount NUMERIC(14,2) NOT NULL,
  effective_from DATE NOT NULL DEFAULT CURRENT_DATE,
  effective_to DATE,
  note TEXT,
  created_by INTEGER,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_staff_pay_component_staff ON staff_pay_component(staff_id);
-- One live rate per component per person — history is kept by closing
-- the old row (effective_to), never by overwriting it.
CREATE UNIQUE INDEX IF NOT EXISTS idx_staff_pay_component_current
  ON staff_pay_component(staff_id, component_id) WHERE effective_to IS NULL;

-- ─────────────────────────────────────────────────────────────────────
-- 2. Statutory deductions
-- ─────────────────────────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS statutory_deduction (
  id SERIAL PRIMARY KEY,
  code TEXT UNIQUE NOT NULL,
  display TEXT NOT NULL,
  description TEXT,
  side TEXT NOT NULL CHECK (side IN ('EMPLOYEE', 'EMPLOYER')),
  calc_type TEXT NOT NULL CHECK (calc_type IN ('FIXED', 'PERCENTAGE', 'BANDED')),
  base TEXT NOT NULL DEFAULT 'GROSS' CHECK (base IN ('GROSS', 'TAXABLE', 'PENSIONABLE')),
  -- Used by FIXED (an amount) and PERCENTAGE (e.g. 10.0 for 10%).
  rate NUMERIC(10,4) NOT NULL DEFAULT 0,
  effective_from DATE NOT NULL DEFAULT CURRENT_DATE,
  effective_to DATE,
  sort_order INTEGER NOT NULL DEFAULT 100,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

-- Progressive bands, for PAYE. upper_bound NULL means the top band.
CREATE TABLE IF NOT EXISTS statutory_bracket (
  id SERIAL PRIMARY KEY,
  statutory_id INTEGER NOT NULL REFERENCES statutory_deduction(id) ON DELETE CASCADE,
  lower_bound NUMERIC(14,2) NOT NULL,
  upper_bound NUMERIC(14,2),
  rate NUMERIC(10,4) NOT NULL DEFAULT 0,
  fixed_amount NUMERIC(14,2) NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS idx_statutory_bracket_statutory
  ON statutory_bracket(statutory_id, sort_order);

-- ─────────────────────────────────────────────────────────────────────
-- 3. Payroll periods and payslips
-- ─────────────────────────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS payroll_period (
  id SERIAL PRIMARY KEY,
  reference_no TEXT UNIQUE NOT NULL,
  year INTEGER NOT NULL,
  month INTEGER NOT NULL CHECK (month BETWEEN 1 AND 12),
  title TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'DRAFT'
    CHECK (status IN ('DRAFT', 'PAID', 'CANCELLED')),
  notes TEXT,

  -- Totals are stored, not recomputed on read, so a paid period reports
  -- the same figures forever regardless of what happens to standing pay
  -- or statutory rates afterwards.
  total_gross NUMERIC(14,2) NOT NULL DEFAULT 0,
  total_employee_statutory NUMERIC(14,2) NOT NULL DEFAULT 0,
  total_employer_statutory NUMERIC(14,2) NOT NULL DEFAULT 0,
  total_other_deductions NUMERIC(14,2) NOT NULL DEFAULT 0,
  total_net NUMERIC(14,2) NOT NULL DEFAULT 0,
  staff_count INTEGER NOT NULL DEFAULT 0,

  created_by INTEGER,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  paid_by INTEGER,
  paid_at TIMESTAMP WITHOUT TIME ZONE,
  payment_method TEXT,
  payment_reference TEXT,
  cancelled_by INTEGER,
  cancelled_at TIMESTAMP WITHOUT TIME ZONE,

  UNIQUE (year, month)
);

CREATE TABLE IF NOT EXISTS payroll_slip (
  id SERIAL PRIMARY KEY,
  period_id INTEGER NOT NULL REFERENCES payroll_period(id) ON DELETE CASCADE,
  staff_id INTEGER NOT NULL REFERENCES staff(id) ON DELETE RESTRICT,
  -- Snapshotted so a later rename or position change never alters a
  -- closed payslip.
  staff_name TEXT NOT NULL,
  staff_position TEXT,

  gross NUMERIC(14,2) NOT NULL DEFAULT 0,
  taxable_gross NUMERIC(14,2) NOT NULL DEFAULT 0,
  pensionable_gross NUMERIC(14,2) NOT NULL DEFAULT 0,
  employee_statutory NUMERIC(14,2) NOT NULL DEFAULT 0,
  employer_statutory NUMERIC(14,2) NOT NULL DEFAULT 0,
  other_deductions NUMERIC(14,2) NOT NULL DEFAULT 0,
  net_pay NUMERIC(14,2) NOT NULL DEFAULT 0,
  note TEXT,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  UNIQUE (period_id, staff_id)
);

CREATE INDEX IF NOT EXISTS idx_payroll_slip_staff ON payroll_slip(staff_id);

CREATE TABLE IF NOT EXISTS payroll_slip_earning (
  id SERIAL PRIMARY KEY,
  slip_id INTEGER NOT NULL REFERENCES payroll_slip(id) ON DELETE CASCADE,
  component_id INTEGER REFERENCES pay_component(id) ON DELETE SET NULL,
  kind TEXT NOT NULL DEFAULT 'ALLOWANCE' CHECK (kind IN ('BASIC', 'ALLOWANCE', 'ADHOC')),
  description TEXT NOT NULL,
  amount NUMERIC(14,2) NOT NULL DEFAULT 0,
  is_taxable BOOLEAN NOT NULL DEFAULT true,
  is_pensionable BOOLEAN NOT NULL DEFAULT true,
  sort_order INTEGER NOT NULL DEFAULT 100
);

CREATE INDEX IF NOT EXISTS idx_payroll_slip_earning_slip ON payroll_slip_earning(slip_id);

CREATE TABLE IF NOT EXISTS payroll_slip_deduction (
  id SERIAL PRIMARY KEY,
  slip_id INTEGER NOT NULL REFERENCES payroll_slip(id) ON DELETE CASCADE,
  kind TEXT NOT NULL DEFAULT 'ADHOC' CHECK (kind IN ('STATUTORY', 'LOAN', 'ADHOC')),
  statutory_id INTEGER REFERENCES statutory_deduction(id) ON DELETE SET NULL,
  -- The loan this recovers, while still a draft. Nothing on the loan
  -- itself is touched until the period is paid (see payLoanId handling
  -- in modules/payroll.js) — this row is just the plan.
  loan_id INTEGER REFERENCES loan(id) ON DELETE SET NULL,
  side TEXT NOT NULL DEFAULT 'EMPLOYEE' CHECK (side IN ('EMPLOYEE', 'EMPLOYER')),
  description TEXT NOT NULL,
  amount NUMERIC(14,2) NOT NULL DEFAULT 0,
  note TEXT,
  sort_order INTEGER NOT NULL DEFAULT 100
);

CREATE INDEX IF NOT EXISTS idx_payroll_slip_deduction_slip ON payroll_slip_deduction(slip_id);
-- One planned recovery per loan per slip — setting it again replaces
-- the previous amount rather than stacking a second row.
CREATE UNIQUE INDEX IF NOT EXISTS idx_payroll_slip_deduction_loan
  ON payroll_slip_deduction(slip_id, loan_id) WHERE loan_id IS NOT NULL;

-- ─────────────────────────────────────────────────────────────────────
-- 4. Permissions
-- ─────────────────────────────────────────────────────────────────────

INSERT INTO tasks (code, display, category) VALUES
  ('can_see_payroll', 'Can see payroll', 'Payroll'),
  ('can_manage_payroll', 'Can generate, edit and pay payroll', 'Payroll'),
  ('can_manage_pay_structure', 'Can manage pay structure and staff allowances', 'Payroll')
ON CONFLICT (code) DO NOTHING;

INSERT INTO role_tasks (role_id, task_id)
SELECT r.id, t.id
FROM roles r
CROSS JOIN tasks t
WHERE r.name = 'admin'
  AND t.code IN ('can_see_payroll', 'can_manage_payroll', 'can_manage_pay_structure')
ON CONFLICT DO NOTHING;

-- ─────────────────────────────────────────────────────────────────────
-- 5. Starter pay structure
--
-- A small generic set the admin is expected to edit — hbakery's actual
-- allowance structure (if any) hasn't been specified, so this seeds
-- enough to demonstrate the grouping/component mechanism rather than
-- guessing at real amounts.
-- ─────────────────────────────────────────────────────────────────────

INSERT INTO pay_group (code, display, description, sort_order) VALUES
  ('ALLOWANCES', 'Allowances', 'Standing monthly allowances on top of basic salary.', 10)
ON CONFLICT (code) DO NOTHING;

INSERT INTO pay_component (code, display, description, pay_group_id, default_amount, sort_order)
SELECT v.code, v.display, v.description, g.id, v.amount, v.sort_order
FROM (VALUES
  ('TRANSPORT', 'Transport allowance', 'Monthly transport allowance.', 0, 10),
  ('RESPONSIBILITY', 'Responsibility allowance', 'For holding a position of responsibility (e.g. supervisor, outlet lead).', 0, 20)
) AS v(code, display, description, amount, sort_order)
JOIN pay_group g ON g.code = 'ALLOWANCES'
ON CONFLICT (code) DO NOTHING;

-- ─────────────────────────────────────────────────────────────────────
-- 6. Statutory catalogue
--
-- Figures are the commonly applied Tanzanian rates and PAYE bands
-- (monthly, TZS) as a starting point ONLY — they are effective-dated
-- and editable from the pay structure screen, and MUST be confirmed
-- against the current Finance Act / NSSF circular before a live run.
-- PAYE and HESLB ship INACTIVE so nothing is deducted until someone
-- deliberately confirms and switches them on.
-- ─────────────────────────────────────────────────────────────────────

INSERT INTO statutory_deduction (code, display, description, side, calc_type, base, rate, sort_order, is_active) VALUES
  ('PAYE', 'PAYE (income tax)',
   'Progressive tax on employment income. Confirm bands against the current Finance Act before enabling.',
   'EMPLOYEE', 'BANDED', 'TAXABLE', 0, 10, false),

  ('PENSION_EMPLOYEE', 'Pension — employee share',
   'Employee contribution to the pension fund (e.g. NSSF). Confirm the rate before enabling.',
   'EMPLOYEE', 'PERCENTAGE', 'PENSIONABLE', 10.0, 20, false),

  ('PENSION_EMPLOYER', 'Pension — employer share',
   'Institution contribution to the pension fund. Not deducted from the staff member — an employer cost.',
   'EMPLOYER', 'PERCENTAGE', 'PENSIONABLE', 10.0, 30, false),

  ('WCF', 'Workers Compensation Fund',
   'Employer contribution to the WCF.',
   'EMPLOYER', 'PERCENTAGE', 'GROSS', 0.6, 40, false),

  ('SDL', 'Skills Development Levy',
   'Employer levy on total payroll. Applies above the statutory employee-count threshold.',
   'EMPLOYER', 'PERCENTAGE', 'GROSS', 3.5, 50, false),

  ('HESLB', 'HESLB loan repayment',
   'Higher Education Students Loans Board repayment, where applicable to the individual.',
   'EMPLOYEE', 'PERCENTAGE', 'GROSS', 15.0, 60, false)
ON CONFLICT (code) DO NOTHING;

-- PAYE bands (monthly, TZS): each band charges a fixed amount plus a
-- rate on the excess over its lower bound.
INSERT INTO statutory_bracket (statutory_id, lower_bound, upper_bound, rate, fixed_amount, sort_order)
SELECT s.id, v.lower, v.upper, v.rate, v.fixed, v.sort_order
FROM (VALUES
  (0,        270000,   0.0,      0, 1),
  (270000,   520000,   8.0,      0, 2),
  (520000,   760000,  20.0,  20000, 3),
  (760000,  1000000,  25.0,  68000, 4),
  (1000000,    NULL,  30.0, 128000, 5)
) AS v(lower, upper, rate, fixed, sort_order)
CROSS JOIN (SELECT id FROM statutory_deduction WHERE code = 'PAYE') s
ON CONFLICT DO NOTHING;
