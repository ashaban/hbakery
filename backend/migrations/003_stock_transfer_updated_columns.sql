-- modules/transferProcessor.js's updateTransfer() has always written to
-- stock_transfer.updated_by / updated_at, but these columns were never
-- actually created on this table (unlike product_production, which has
-- the same pair) — so every transfer edit has been failing with
-- "column does not exist". Adding them, matching the existing convention.

ALTER TABLE stock_transfer
  ADD COLUMN IF NOT EXISTS updated_by INTEGER REFERENCES users(id),
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMP WITHOUT TIME ZONE;
