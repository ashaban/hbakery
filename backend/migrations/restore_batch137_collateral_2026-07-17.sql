-- Restore collateral damage inflicted on PRE-cutoff transfers/sales by the
-- batch 137 actuals re-save that happened at 2026-07-17 10:24:59 (AFTER the
-- 3:00 AM rollback cutoff).
--
-- Context: batch 137 (production_ids 575-584) was originally recorded
-- 2026-07-15 21:24:42. Many transfers and sales, all created BEFORE the
-- 3:00 AM cutoff, drew stock from it. At 2026-07-17 10:24:59 -- almost
-- 7.5 hours AFTER the cutoff -- someone re-saved batch 137's actuals,
-- which (via the old, now-fixed unscoped-delete bug) wiped every
-- product_ledger row carrying production_id 575-584, including the
-- TRANSFER_OUT/TRANSFER_IN/SALE rows belonging to those earlier,
-- pre-cutoff documents.
--
-- This is why the "rollback to 3:00 AM" left visible transfer-integrity
-- damage on July 15/16-dated transfers even though the client says no such
-- damage existed at 3:00 AM: the damage wasn't there at 3:00 AM -- it was
-- caused by a post-cutoff action, and a correct rollback must undo it, same
-- as it undid the 4 new transfers and batch 138. This is verified as the
-- ONLY post-cutoff edit to any pre-existing row anywhere in the database
-- (checked updated_at across all tables with one).
--
-- This is NOT the general "fix all transfer integrity" repair the client
-- asked to defer -- it restores only the specific rows destroyed by this
-- one post-cutoff event, scoped tightly to batch-137's 10 products and the
-- exact time window in which they could have been drawn from it. Older,
-- genuinely pre-existing corruption (e.g. transfer #65 style damage from
-- before 3:00 AM, the Jul 1-2 Despatch/Safari issue) is untouched.

BEGIN;

CREATE TEMP TABLE batch137_map (product_id INTEGER PRIMARY KEY, production_id INTEGER) ON COMMIT DROP;
INSERT INTO batch137_map (product_id, production_id) VALUES
  (6, 575), (12, 576), (11, 577), (15, 578), (7, 579),
  (8, 580), (16, 581), (17, 582), (10, 583), (9, 584);

-- ── Transfers ───────────────────────────────────────────────────────────
INSERT INTO product_ledger
  (product_id, outlet_id, movement_type, quantity, unit_cost, production_id,
   transfer_id, movement_date, created_at, quality, remarks)
SELECT sti.product_id, st.from_outlet_id, 'TRANSFER_OUT',
       SUM(sti.quantity) - COALESCE(existing.out_qty, 0),
       0, bm.production_id, st.id, st.transfer_date, st.created_at, 'GOOD',
       'BATCH137-RESTORE 2026-07-17: collateral damage from post-cutoff (10:24:59) actuals re-save undone as part of 3AM rollback'
FROM stock_transfer st
JOIN stock_transfer_item sti ON sti.transfer_id = st.id
JOIN batch137_map bm ON bm.product_id = sti.product_id
LEFT JOIN LATERAL (
  SELECT SUM(quantity) AS out_qty FROM product_ledger
  WHERE transfer_id = st.id AND product_id = sti.product_id AND movement_type = 'TRANSFER_OUT'
) existing ON true
WHERE st.created_at >= '2026-07-15 21:24:42.197611'
  AND st.created_at < '2026-07-17 10:24:59.984871'
GROUP BY sti.product_id, st.from_outlet_id, bm.production_id, st.id, st.transfer_date, st.created_at, existing.out_qty
HAVING SUM(sti.quantity) - COALESCE(existing.out_qty, 0) > 0;

INSERT INTO product_ledger
  (product_id, outlet_id, movement_type, quantity, unit_cost, production_id,
   transfer_id, movement_date, created_at, quality, remarks)
SELECT sti.product_id, st.to_outlet_id, 'TRANSFER_IN',
       SUM(sti.quantity) - COALESCE(existing.in_qty, 0),
       0, bm.production_id, st.id, st.transfer_date, st.created_at, 'GOOD',
       'BATCH137-RESTORE 2026-07-17: collateral damage from post-cutoff (10:24:59) actuals re-save undone as part of 3AM rollback'
FROM stock_transfer st
JOIN stock_transfer_item sti ON sti.transfer_id = st.id
JOIN batch137_map bm ON bm.product_id = sti.product_id
LEFT JOIN LATERAL (
  SELECT SUM(quantity) AS in_qty FROM product_ledger
  WHERE transfer_id = st.id AND product_id = sti.product_id AND movement_type = 'TRANSFER_IN'
) existing ON true
WHERE st.created_at >= '2026-07-15 21:24:42.197611'
  AND st.created_at < '2026-07-17 10:24:59.984871'
GROUP BY sti.product_id, st.to_outlet_id, bm.production_id, st.id, st.transfer_date, st.created_at, existing.in_qty
HAVING SUM(sti.quantity) - COALESCE(existing.in_qty, 0) > 0;

-- ── Sales (POSTED only) ────────────────────────────────────────────────
INSERT INTO product_ledger
  (product_id, outlet_id, movement_type, quantity, unit_cost, unit_price,
   production_id, sale_id, movement_date, created_at, quality, remarks)
SELECT si.product_id, s.outlet_id, 'SALE',
       SUM(si.quantity) - COALESCE(existing.sale_qty, 0),
       0,
       SUM(si.quantity * si.unit_price) / SUM(si.quantity),
       bm.production_id, s.id, s.sale_date, s.created_at, 'GOOD',
       'BATCH137-RESTORE 2026-07-17: collateral damage from post-cutoff (10:24:59) actuals re-save undone as part of 3AM rollback'
FROM sale s
JOIN sale_item si ON si.sale_id = s.id
JOIN batch137_map bm ON bm.product_id = si.product_id
LEFT JOIN LATERAL (
  SELECT SUM(quantity) AS sale_qty FROM product_ledger
  WHERE sale_id = s.id AND product_id = si.product_id AND movement_type = 'SALE'
) existing ON true
WHERE s.status = 'POSTED'
  AND s.created_at >= '2026-07-15 21:24:42.197611'
  AND s.created_at < '2026-07-17 10:24:59.984871'
GROUP BY si.product_id, s.outlet_id, bm.production_id, s.id, s.sale_date, s.created_at, existing.sale_qty
HAVING SUM(si.quantity) - COALESCE(existing.sale_qty, 0) > 0;

-- ── Verification ────────────────────────────────────────────────────────
DO $$
DECLARE bad INTEGER;
BEGIN
  SELECT COUNT(*) INTO bad FROM (
    SELECT st.id, sti.product_id, SUM(sti.quantity) AS expected,
           COALESCE((SELECT SUM(quantity) FROM product_ledger WHERE transfer_id=st.id AND product_id=sti.product_id AND movement_type='TRANSFER_OUT'),0) AS out_qty,
           COALESCE((SELECT SUM(quantity) FROM product_ledger WHERE transfer_id=st.id AND product_id=sti.product_id AND movement_type='TRANSFER_IN'),0) AS in_qty
    FROM stock_transfer st
    JOIN stock_transfer_item sti ON sti.transfer_id = st.id
    JOIN batch137_map bm ON bm.product_id = sti.product_id
    WHERE st.created_at >= '2026-07-15 21:24:42.197611' AND st.created_at < '2026-07-17 10:24:59.984871'
    GROUP BY st.id, sti.product_id
    HAVING SUM(sti.quantity) <> COALESCE((SELECT SUM(quantity) FROM product_ledger WHERE transfer_id=st.id AND product_id=sti.product_id AND movement_type='TRANSFER_OUT'),0)
        OR SUM(sti.quantity) <> COALESCE((SELECT SUM(quantity) FROM product_ledger WHERE transfer_id=st.id AND product_id=sti.product_id AND movement_type='TRANSFER_IN'),0)
  ) x;
  IF bad > 0 THEN RAISE EXCEPTION 'restore incomplete: % transfer/product rows still mismatched', bad; END IF;

  SELECT COUNT(*) INTO bad FROM (
    SELECT s.id, si.product_id, SUM(si.quantity) AS expected,
           COALESCE((SELECT SUM(quantity) FROM product_ledger WHERE sale_id=s.id AND product_id=si.product_id AND movement_type='SALE'),0) AS ledger_qty
    FROM sale s
    JOIN sale_item si ON si.sale_id = s.id
    JOIN batch137_map bm ON bm.product_id = si.product_id
    WHERE s.status='POSTED' AND s.created_at >= '2026-07-15 21:24:42.197611' AND s.created_at < '2026-07-17 10:24:59.984871'
    GROUP BY s.id, si.product_id
    HAVING SUM(si.quantity) <> COALESCE((SELECT SUM(quantity) FROM product_ledger WHERE sale_id=s.id AND product_id=si.product_id AND movement_type='SALE'),0)
  ) x;
  IF bad > 0 THEN RAISE EXCEPTION 'restore incomplete: % sale/product rows still mismatched', bad; END IF;
END $$;

COMMIT;
