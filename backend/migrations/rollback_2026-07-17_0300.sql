-- One-off rollback: remove all business activity recorded on/after
-- 2026-07-17 03:00 (local), per client request, so the morning's entries
-- can be redone cleanly on a healthy database.
--
-- Verified scope on the production export (nothing else existed in the
-- window): 4 transfers (378-381), 1 production batch (138 / production
-- 585) incl. its ingredient consumption, and nothing else — no sales,
-- payments, debts, expenditures, give-outs, adjustments, purchases,
-- customers or loans.
--
-- Deliberately KEPT: batch 137's product_ledger IN rows and item_ledger
-- consumption rows that carry post-cutoff created_at. Those are morning
-- RE-RECORDINGS of a Jul-15 batch (the old buggy edit/actuals flow
-- deleted and re-inserted them); the batch itself predates the cutoff and
-- its pre-edit values were destroyed by the old code, so these rows are
-- the only remaining record of that batch's stock and consumption.
--
-- Run AFTER import, BEFORE migration 005 / repairLedger.

BEGIN;

-- ── Production batch(es) created in the window ────────────────────────
-- Restore ingredient purchase usage consumed by these productions
WITH doomed AS (
  SELECT pp.id FROM product_production pp WHERE pp.created >= '2026-07-17 03:00:00'
), consumption AS (
  SELECT il.purchase_id, SUM(il.quantity) AS qty
  FROM item_ledger il JOIN doomed d ON d.id = il.production_id
  WHERE il.type = 'OUT' AND il.purchase_id IS NOT NULL
  GROUP BY il.purchase_id
)
UPDATE itempurchase ip
SET used_qty = GREATEST(ip.used_qty - c.qty, 0)
FROM consumption c
WHERE ip.id = c.purchase_id;

-- Ingredient ledger rows (FK is SET NULL, must delete explicitly)
DELETE FROM item_ledger il
USING product_production pp
WHERE pp.id = il.production_id AND pp.created >= '2026-07-17 03:00:00';

-- Product ledger rows of these productions (FK is SET NULL)
DELETE FROM product_ledger pl
USING product_production pp
WHERE pp.id = pl.production_id AND pp.created >= '2026-07-17 03:00:00';

-- Productions (sub-tables cascade), then their batches
DELETE FROM product_production WHERE created >= '2026-07-17 03:00:00';
DELETE FROM production_batch WHERE created_at >= '2026-07-17 03:00:00';

-- ── Transfers created in the window ───────────────────────────────────
DELETE FROM product_ledger pl
USING stock_transfer st
WHERE st.id = pl.transfer_id AND st.created_at >= '2026-07-17 03:00:00';

DELETE FROM stock_transfer_item sti
USING stock_transfer st
WHERE st.id = sti.transfer_id AND st.created_at >= '2026-07-17 03:00:00';

DELETE FROM stock_transfer WHERE created_at >= '2026-07-17 03:00:00';

-- ── Verification inside the transaction ───────────────────────────────
DO $$
DECLARE
  leftover INTEGER;
BEGIN
  SELECT COUNT(*) INTO leftover FROM stock_transfer WHERE created_at >= '2026-07-17 03:00:00';
  IF leftover > 0 THEN RAISE EXCEPTION 'rollback incomplete: % transfers remain', leftover; END IF;

  SELECT COUNT(*) INTO leftover FROM product_production WHERE created >= '2026-07-17 03:00:00';
  IF leftover > 0 THEN RAISE EXCEPTION 'rollback incomplete: % productions remain', leftover; END IF;

  -- No ledger rows may reference now-deleted documents
  SELECT COUNT(*) INTO leftover FROM product_ledger pl
  WHERE (pl.transfer_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM stock_transfer st WHERE st.id = pl.transfer_id));
  IF leftover > 0 THEN RAISE EXCEPTION 'rollback incomplete: % orphaned transfer ledger rows', leftover; END IF;

  SELECT COUNT(*) INTO leftover FROM item_ledger il
  WHERE il.production_id IS NULL AND il.type = 'OUT' AND il.created_at >= '2026-07-17 03:00:00';
  IF leftover > 0 THEN RAISE EXCEPTION 'rollback incomplete: % orphaned item ledger rows', leftover; END IF;
END $$;

COMMIT;
