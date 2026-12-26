-- Point-in-time stock balances: record WHEN a movement happened, not just
-- the day it belongs to.
--
-- Until now the whole stock chain was date-grained: product_ledger.movement_date,
-- sale.sale_date, stock_transfer.transfer_date and product_out.out_date are all
-- DATE, so the finest question the stock report could answer was "what was my
-- balance at the end of day Y". There was no way to ask "what was it at 14:00".
--
-- The obvious shortcut — reuse created_at — does not work, and it is worth
-- writing down why so nobody tries it again. created_at records when a row was
-- TYPED IN, not when stock moved:
--   * 99.6% of ledger rows (11,165 of 11,214) were written in multi-row batches
--     sharing one created_at to the millisecond — batches run up to 36 rows, so
--     a whole day's sales collapse onto a single instant;
--   * 63% of rows (7,071) have movement_date <> created_at::date, with gaps of
--     1 to 14+ days, because the book is routinely entered days later.
-- Reporting on created_at would produce precise, confident, wrong numbers.
--
-- So we add a real event time. It is NULLABLE on purpose: NULL means "this
-- movement's time was never recorded", which is the truth for all history and
-- stays the truth for any backdated entry where the paper book has no time.
-- The report treats NULL as unknown rather than guessing (see reports.js).

-- ─────────────────────────────────────────────────────────────────────
-- 1. The ledger: the column the stock report actually reads
-- ─────────────────────────────────────────────────────────────────────

ALTER TABLE product_ledger
  ADD COLUMN IF NOT EXISTS movement_at TIMESTAMP WITHOUT TIME ZONE;

COMMENT ON COLUMN product_ledger.movement_at IS
  'When the movement actually happened. NULL = time not recorded (all pre-2026-08 history, and any backdated entry made without a time). Never fall back to created_at, which is data-entry time, not event time.';

-- The report filters on (product, outlet) then walks a date/time window.
CREATE INDEX IF NOT EXISTS idx_product_ledger_point_in_time
  ON product_ledger (product_id, outlet_id, movement_date, movement_at);

-- ─────────────────────────────────────────────────────────────────────
-- 2. Source documents: so an event time survives an edit and re-save
-- ─────────────────────────────────────────────────────────────────────
--
-- product_production is deliberately absent: it already has produced_at, a
-- user-entered timestamp the production form has been collecting all along.
-- That column is the model the ones below copy.

ALTER TABLE sale
  ADD COLUMN IF NOT EXISTS sale_at TIMESTAMP WITHOUT TIME ZONE;
ALTER TABLE stock_transfer
  ADD COLUMN IF NOT EXISTS transfer_at TIMESTAMP WITHOUT TIME ZONE;
ALTER TABLE product_out
  ADD COLUMN IF NOT EXISTS out_at TIMESTAMP WITHOUT TIME ZONE;
ALTER TABLE stock_quality_adjustment
  ADD COLUMN IF NOT EXISTS adjusted_at TIMESTAMP WITHOUT TIME ZONE;

-- ─────────────────────────────────────────────────────────────────────
-- 3. Backfill what can be recovered honestly
-- ─────────────────────────────────────────────────────────────────────
--
-- Production stock-in rows are the one class with a real recorded time
-- already: all 585 productions carry produced_at, all with genuine
-- non-midnight times entered by hand (e.g. produced_at 11:14 on a row
-- created at 14:48 — the user typed the real time hours later).
--
-- Only where produced_at agrees with the ledger row's business date. Where
-- they disagree the two records contradict each other, and inventing a time
-- from the losing side would be exactly the mistake this migration exists to
-- avoid — those stay NULL.

UPDATE product_ledger pl
   SET movement_at = pp.produced_at
  FROM product_production pp
 WHERE pp.id = pl.production_id
   AND pl.movement_type = 'IN'
   AND pl.movement_at IS NULL
   AND pp.produced_at IS NOT NULL
   AND pp.produced_at::date = pl.movement_date;
