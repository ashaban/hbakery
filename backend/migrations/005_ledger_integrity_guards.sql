-- Permanent, database-level guarantee that stock documents and their
-- ledger movements can never drift apart again.
--
-- Background: modules/productledger.js's deleteProductLedgerByProduction
-- used to delete ALL product_ledger rows carrying a production_id — but
-- every movement (transfer, sale, give-out, quality change) records the
-- batch it drew from in production_id, so re-saving a batch's actual
-- production silently destroyed the movement history of every document
-- that had touched that batch's stock. The code is fixed (scoped delete),
-- but code can regress; these DEFERRABLE constraint triggers make the
-- invariant Postgres's problem: any transaction that would COMMIT a
-- transfer / POSTED sale / POSTED give-out whose ledger movements don't
-- match its line items is rolled back with a clear error.
--
-- Notes:
--  * Constraint triggers only examine rows touched by a transaction, so
--    installing this does NOT validate (or reject) pre-existing damaged
--    rows — run scripts/repairLedger.js to fix history.
--  * All legitimate flows (create / edit / delete / cancel) do their
--    delete+reinsert inside one transaction, so the deferred check sees
--    only the final state and passes.

-- ─────────────────────────────────────────────────────────────────────
-- 1. Indexes for per-document ledger lookups (previously all seq scans;
--    also keeps the triggers below cheap).
-- ─────────────────────────────────────────────────────────────────────
CREATE INDEX IF NOT EXISTS idx_product_ledger_transfer ON product_ledger(transfer_id) WHERE transfer_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_product_ledger_sale ON product_ledger(sale_id) WHERE sale_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_product_ledger_product_out ON product_ledger(product_out_id) WHERE product_out_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_product_ledger_production ON product_ledger(production_id) WHERE production_id IS NOT NULL;

-- ─────────────────────────────────────────────────────────────────────
-- 2. Link QUALITY_CHANGE ledger rows to their adjustment audit record
--    (previously unlinked, which made verifying adjustments guesswork).
-- ─────────────────────────────────────────────────────────────────────
ALTER TABLE product_ledger
  ADD COLUMN IF NOT EXISTS adjustment_id INTEGER REFERENCES stock_quality_adjustment(id) ON DELETE SET NULL;

-- ─────────────────────────────────────────────────────────────────────
-- 3. Consistency check functions
-- ─────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION assert_transfer_ledger_consistent(p_transfer_id INTEGER)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  bad RECORD;
BEGIN
  -- Transfer deleted in this transaction -> nothing to enforce
  IF NOT EXISTS (SELECT 1 FROM stock_transfer WHERE id = p_transfer_id) THEN
    RETURN;
  END IF;

  SELECT sti.product_id,
         SUM(sti.quantity) AS expected,
         COALESCE((SELECT SUM(pl.quantity) FROM product_ledger pl
                   WHERE pl.transfer_id = p_transfer_id
                     AND pl.product_id = sti.product_id
                     AND pl.movement_type = 'TRANSFER_OUT'), 0) AS out_qty,
         COALESCE((SELECT SUM(pl.quantity) FROM product_ledger pl
                   WHERE pl.transfer_id = p_transfer_id
                     AND pl.product_id = sti.product_id
                     AND pl.movement_type = 'TRANSFER_IN'), 0) AS in_qty
  INTO bad
  FROM stock_transfer_item sti
  WHERE sti.transfer_id = p_transfer_id
  GROUP BY sti.product_id
  HAVING SUM(sti.quantity) <> COALESCE((SELECT SUM(pl.quantity) FROM product_ledger pl
                   WHERE pl.transfer_id = p_transfer_id
                     AND pl.product_id = sti.product_id
                     AND pl.movement_type = 'TRANSFER_OUT'), 0)
      OR SUM(sti.quantity) <> COALESCE((SELECT SUM(pl.quantity) FROM product_ledger pl
                   WHERE pl.transfer_id = p_transfer_id
                     AND pl.product_id = sti.product_id
                     AND pl.movement_type = 'TRANSFER_IN'), 0)
  LIMIT 1;

  IF FOUND THEN
    RAISE EXCEPTION
      'LEDGER_CONSISTENCY: transfer % product % moves % but ledger has OUT=% IN=%. Transaction rolled back to protect stock history.',
      p_transfer_id, bad.product_id, bad.expected, bad.out_qty, bad.in_qty
      USING ERRCODE = '23514';
  END IF;

  -- Ledger rows pointing at the transfer for products it does not contain
  IF EXISTS (
    SELECT 1 FROM product_ledger pl
    WHERE pl.transfer_id = p_transfer_id
      AND NOT EXISTS (SELECT 1 FROM stock_transfer_item sti
                      WHERE sti.transfer_id = p_transfer_id
                        AND sti.product_id = pl.product_id)
  ) THEN
    RAISE EXCEPTION
      'LEDGER_CONSISTENCY: transfer % has ledger movements for products not on the transfer.',
      p_transfer_id USING ERRCODE = '23514';
  END IF;
END $$;

CREATE OR REPLACE FUNCTION assert_sale_ledger_consistent(p_sale_id INTEGER)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  bad RECORD;
BEGIN
  -- Only POSTED sales must be fully deducted (cancelled sales keep
  -- compensating rows that net to whatever history dictates).
  IF NOT EXISTS (SELECT 1 FROM sale WHERE id = p_sale_id AND status = 'POSTED') THEN
    RETURN;
  END IF;

  SELECT si.product_id,
         SUM(si.quantity) AS expected,
         COALESCE((SELECT SUM(pl.quantity) FROM product_ledger pl
                   WHERE pl.sale_id = p_sale_id
                     AND pl.product_id = si.product_id
                     AND pl.movement_type = 'SALE'), 0) AS ledger_qty
  INTO bad
  FROM sale_item si
  WHERE si.sale_id = p_sale_id
  GROUP BY si.product_id
  HAVING SUM(si.quantity) <> COALESCE((SELECT SUM(pl.quantity) FROM product_ledger pl
                   WHERE pl.sale_id = p_sale_id
                     AND pl.product_id = si.product_id
                     AND pl.movement_type = 'SALE'), 0)
  LIMIT 1;

  IF FOUND THEN
    RAISE EXCEPTION
      'LEDGER_CONSISTENCY: sale % product % sold % but ledger deducts %. Transaction rolled back to protect stock history.',
      p_sale_id, bad.product_id, bad.expected, bad.ledger_qty
      USING ERRCODE = '23514';
  END IF;
END $$;

CREATE OR REPLACE FUNCTION assert_giveout_ledger_consistent(p_out_id INTEGER)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  bad RECORD;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM product_out WHERE id = p_out_id AND status = 'POSTED') THEN
    RETURN;
  END IF;

  SELECT poi.product_id,
         SUM(poi.quantity) AS expected,
         COALESCE((SELECT SUM(pl.quantity) FROM product_ledger pl
                   WHERE pl.product_out_id = p_out_id
                     AND pl.product_id = poi.product_id
                     AND pl.movement_type = 'OUT'), 0) AS ledger_qty
  INTO bad
  FROM product_out_item poi
  WHERE poi.out_id = p_out_id
  GROUP BY poi.product_id
  HAVING SUM(poi.quantity) <> COALESCE((SELECT SUM(pl.quantity) FROM product_ledger pl
                   WHERE pl.product_out_id = p_out_id
                     AND pl.product_id = poi.product_id
                     AND pl.movement_type = 'OUT'), 0)
  LIMIT 1;

  IF FOUND THEN
    RAISE EXCEPTION
      'LEDGER_CONSISTENCY: give-out % product % released % but ledger deducts %. Transaction rolled back to protect stock history.',
      p_out_id, bad.product_id, bad.expected, bad.ledger_qty
      USING ERRCODE = '23514';
  END IF;
END $$;

-- ─────────────────────────────────────────────────────────────────────
-- 4. Trigger functions: queue a deferred check for any document whose
--    ledger rows or line items are touched.
-- ─────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION trg_ledger_row_consistency()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  r RECORD;
BEGIN
  r := COALESCE(NEW, OLD);
  IF r.transfer_id IS NOT NULL THEN
    PERFORM assert_transfer_ledger_consistent(r.transfer_id);
  END IF;
  IF r.sale_id IS NOT NULL THEN
    PERFORM assert_sale_ledger_consistent(r.sale_id);
  END IF;
  IF r.product_out_id IS NOT NULL THEN
    PERFORM assert_giveout_ledger_consistent(r.product_out_id);
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION trg_transfer_item_consistency()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  PERFORM assert_transfer_ledger_consistent(COALESCE(NEW.transfer_id, OLD.transfer_id));
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION trg_sale_item_consistency()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  PERFORM assert_sale_ledger_consistent(COALESCE(NEW.sale_id, OLD.sale_id));
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION trg_giveout_item_consistency()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  PERFORM assert_giveout_ledger_consistent(COALESCE(NEW.out_id, OLD.out_id));
  RETURN NULL;
END $$;

-- ─────────────────────────────────────────────────────────────────────
-- 5. Deferred constraint triggers (checked at COMMIT, so multi-step
--    delete+reinsert flows inside one transaction pass; anything that
--    ends the transaction inconsistent is rejected).
-- ─────────────────────────────────────────────────────────────────────
DROP TRIGGER IF EXISTS ct_product_ledger_consistency ON product_ledger;
CREATE CONSTRAINT TRIGGER ct_product_ledger_consistency
  AFTER INSERT OR UPDATE OR DELETE ON product_ledger
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION trg_ledger_row_consistency();

DROP TRIGGER IF EXISTS ct_transfer_item_consistency ON stock_transfer_item;
CREATE CONSTRAINT TRIGGER ct_transfer_item_consistency
  AFTER INSERT OR UPDATE OR DELETE ON stock_transfer_item
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION trg_transfer_item_consistency();

DROP TRIGGER IF EXISTS ct_sale_item_consistency ON sale_item;
CREATE CONSTRAINT TRIGGER ct_sale_item_consistency
  AFTER INSERT OR UPDATE OR DELETE ON sale_item
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION trg_sale_item_consistency();

DROP TRIGGER IF EXISTS ct_giveout_item_consistency ON product_out_item;
CREATE CONSTRAINT TRIGGER ct_giveout_item_consistency
  AFTER INSERT OR UPDATE OR DELETE ON product_out_item
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION trg_giveout_item_consistency();
