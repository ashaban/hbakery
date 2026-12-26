-- Lets a single (often multi-customer, bulk-entered) sale record that
-- specific named customers still owe part of the unpaid balance, without
-- needing to itemize which line items belong to which customer.
--
-- sale_customer_debt: one row per named debtor on a sale. The sum of a
-- sale's debt rows must equal that sale's outstanding balance (total minus
-- sale_payment) — enforced in application code at write time, not here,
-- since it depends on values across two tables.
--
-- customer_debt_payment: full repayment history against a debt, so a
-- customer's balance can be reduced over multiple later payments while
-- keeping an audit trail of who paid what and when.

CREATE TABLE IF NOT EXISTS sale_customer_debt (
  id SERIAL PRIMARY KEY,
  sale_id INTEGER NOT NULL REFERENCES sale(id) ON DELETE CASCADE,
  customer_id INTEGER NOT NULL REFERENCES customer(id) ON DELETE RESTRICT,
  amount NUMERIC(14,2) NOT NULL CHECK (amount > 0),
  notes TEXT,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_sale_customer_debt_sale ON sale_customer_debt(sale_id);
CREATE INDEX IF NOT EXISTS idx_sale_customer_debt_customer ON sale_customer_debt(customer_id);

CREATE TABLE IF NOT EXISTS customer_debt_payment (
  id SERIAL PRIMARY KEY,
  debt_id INTEGER NOT NULL REFERENCES sale_customer_debt(id) ON DELETE CASCADE,
  amount NUMERIC(14,2) NOT NULL CHECK (amount > 0),
  payment_date DATE DEFAULT CURRENT_DATE NOT NULL,
  method TEXT,
  reference TEXT,
  received_by INTEGER,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_customer_debt_payment_debt ON customer_debt_payment(debt_id);
