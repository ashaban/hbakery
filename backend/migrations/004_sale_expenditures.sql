-- Lets a bulk sale (car/shop trip) record its on-the-road expenditures
-- (fuel, wages, tolls, etc.) right on the sale form, instead of finishing
-- the sale and then separately opening the Expenditures page. These are
-- literally normal `expenditure` rows — same table, same cost_type
-- categories, same report — just tagged with which sale they came from,
-- so they can be shown/edited alongside that sale and folded into its
-- cash-on-hand figure (Sales Cash - Expenditures).
--
-- Deliberately NOT part of the debts+payments=total reconciliation check:
-- expenditures are money already spent out of collected cash, not money
-- still owed, so they don't affect what "fully accounted for" means for
-- a sale's own total.

ALTER TABLE sale
  ADD COLUMN IF NOT EXISTS is_bulk BOOLEAN NOT NULL DEFAULT false;

ALTER TABLE expenditure
  ADD COLUMN IF NOT EXISTS sale_id INTEGER REFERENCES sale(id) ON DELETE CASCADE;

CREATE INDEX IF NOT EXISTS idx_expenditure_sale ON expenditure(sale_id);
