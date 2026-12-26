-- Fixes an artifact of restore_batch137_collateral_2026-07-17.sql.
--
-- That restore reconstructed ledger rows deleted by the batch-137 actuals
-- re-save (2026-07-17 10:24:59) by computing, per transfer/sale, the
-- shortfall between the line item and what survived, and tagging the
-- whole shortfall with the batch-137 production_id it was destroyed from.
-- That's correct in aggregate (every transfer/sale total matches its line
-- items again -- checkTransferIntegrity.js and checkSales() are clean),
-- but it can over-attribute an individual sale/transfer to a batch-137
-- production_id beyond what that specific batch actually supplied to that
-- outlet, when a document's stock was originally split across batch 137
-- AND an older batch (FIFO) and the older leg happened to survive the
-- wipe while the newer leg didn't. The symptom: editing a batch-137
-- production's actuals throws "Actual quantities ... are lower than the
-- stock already transferred or sold" even though total stock is fine --
-- the per-(production_id, outlet, quality) balance for that one batch
-- alone reads negative.
--
-- This script finds every such negative (production_id, outlet, quality)
-- balance among batch 137's productions (575-584) and re-attributes just
-- enough quantity, from the BATCH137-RESTORE-tagged rows that caused it,
-- to the oldest other production batch (same product/outlet/quality) that
-- has real surplus to cover it -- i.e. it corrects the mistagging, it does
-- not change any transfer/sale's total or move real stock anywhere.
--
-- Safe to run on any database that has already had
-- restore_batch137_collateral_2026-07-17.sql applied (dev or production):
-- idempotent -- if no negative balances remain, it does nothing and commits
-- cleanly. Run AFTER restore_batch137_collateral_2026-07-17.sql.

BEGIN;

DO $$
DECLARE
  deficit_row RECORD;
  restore_row RECORD;
  donor_row RECORD;
  remaining NUMERIC;
  take_qty NUMERIC;
  donor_take NUMERIC;
  existing_donor_ledger_id INTEGER;
BEGIN
  FOR deficit_row IN
    SELECT production_id, product_id, outlet_id, quality,
           -SUM(CASE WHEN movement_type IN ('IN','TRANSFER_IN') THEN quantity
                     WHEN movement_type IN ('OUT','TRANSFER_OUT','SALE') THEN -quantity
                     WHEN movement_type='QUALITY_CHANGE' THEN quantity ELSE 0 END) AS deficit
    FROM product_ledger
    WHERE production_id BETWEEN 575 AND 584
    GROUP BY production_id, product_id, outlet_id, quality
    HAVING SUM(CASE WHEN movement_type IN ('IN','TRANSFER_IN') THEN quantity
                     WHEN movement_type IN ('OUT','TRANSFER_OUT','SALE') THEN -quantity
                     WHEN movement_type='QUALITY_CHANGE' THEN quantity ELSE 0 END) < 0
  LOOP
    remaining := deficit_row.deficit;
    RAISE NOTICE 'Deficit: production_id=%, product_id=%, outlet_id=%, quality=%, amount=%',
      deficit_row.production_id, deficit_row.product_id, deficit_row.outlet_id, deficit_row.quality, remaining;

    -- Peel quantity off the restore-tagged rows that caused this, newest first
    FOR restore_row IN
      SELECT id, movement_type, transfer_id, sale_id, quantity, movement_date, created_at, unit_price
      FROM product_ledger
      WHERE production_id = deficit_row.production_id
        AND outlet_id = deficit_row.outlet_id
        AND quality = deficit_row.quality
        AND remarks LIKE 'BATCH137-RESTORE%'
        AND movement_type IN ('TRANSFER_OUT','SALE','OUT')
      ORDER BY created_at DESC
    LOOP
      EXIT WHEN remaining <= 0;
      take_qty := LEAST(remaining, restore_row.quantity);

      -- Find oldest other production batch with surplus at this product/outlet/quality
      donor_take := take_qty;
      FOR donor_row IN
        SELECT production_id,
               SUM(CASE WHEN movement_type IN ('IN','TRANSFER_IN') THEN quantity
                        WHEN movement_type IN ('OUT','TRANSFER_OUT','SALE') THEN -quantity
                        WHEN movement_type='QUALITY_CHANGE' THEN quantity ELSE 0 END) AS balance
        FROM product_ledger
        WHERE product_id = deficit_row.product_id
          AND outlet_id = deficit_row.outlet_id
          AND quality = deficit_row.quality
          AND (production_id IS NULL OR production_id NOT BETWEEN 575 AND 584)
        GROUP BY production_id
        HAVING SUM(CASE WHEN movement_type IN ('IN','TRANSFER_IN') THEN quantity
                        WHEN movement_type IN ('OUT','TRANSFER_OUT','SALE') THEN -quantity
                        WHEN movement_type='QUALITY_CHANGE' THEN quantity ELSE 0 END) > 0
        ORDER BY production_id ASC NULLS LAST
      LOOP
        EXIT WHEN donor_take <= 0;
        DECLARE alloc NUMERIC := LEAST(donor_take, donor_row.balance);
        BEGIN
          -- Reuse an existing ledger row for this donor batch + same document, if one exists
          SELECT id INTO existing_donor_ledger_id
          FROM product_ledger
          WHERE production_id IS NOT DISTINCT FROM donor_row.production_id
            AND product_id = deficit_row.product_id
            AND outlet_id = deficit_row.outlet_id
            AND quality = deficit_row.quality
            AND movement_type = restore_row.movement_type
            AND transfer_id IS NOT DISTINCT FROM restore_row.transfer_id
            AND sale_id IS NOT DISTINCT FROM restore_row.sale_id
          LIMIT 1;

          IF existing_donor_ledger_id IS NOT NULL THEN
            UPDATE product_ledger SET quantity = quantity + alloc WHERE id = existing_donor_ledger_id;
          ELSE
            INSERT INTO product_ledger
              (product_id, outlet_id, movement_type, quantity, unit_cost, unit_price, production_id,
               transfer_id, sale_id, movement_date, created_at, quality, remarks)
            SELECT product_id, outlet_id, movement_type, alloc, unit_cost, restore_row.unit_price,
                   donor_row.production_id, transfer_id, sale_id, movement_date, created_at, quality,
                   'BATCH137-RETAG 2026-07-17: reattributed from production_id ' || deficit_row.production_id ||
                   ' to correct a FIFO over-attribution left by the batch-137 restore'
            FROM product_ledger WHERE id = restore_row.id;
          END IF;

          UPDATE product_ledger SET quantity = quantity - alloc WHERE id = restore_row.id;
          donor_take := donor_take - alloc;
        END;
      END LOOP;

      IF donor_take > 0 THEN
        RAISE EXCEPTION 'No sufficient donor batch found for production_id=%, product_id=%, outlet_id=%, quality=%, still short %',
          deficit_row.production_id, deficit_row.product_id, deficit_row.outlet_id, deficit_row.quality, donor_take;
      END IF;

      remaining := remaining - take_qty;
    END LOOP;

    IF remaining > 0 THEN
      RAISE EXCEPTION 'Could not fully resolve deficit for production_id=%, product_id=%, outlet_id=%, quality=%, % unresolved',
        deficit_row.production_id, deficit_row.product_id, deficit_row.outlet_id, deficit_row.quality, remaining;
    END IF;
  END LOOP;

  -- Clean up any zero-quantity rows left behind by peeling
  DELETE FROM product_ledger WHERE quantity = 0 AND remarks LIKE 'BATCH137-RESTORE%';
END $$;

-- ── Verification ────────────────────────────────────────────────────────
DO $$
DECLARE bad INTEGER;
BEGIN
  SELECT COUNT(*) INTO bad FROM (
    SELECT production_id, outlet_id, quality
    FROM product_ledger
    WHERE production_id BETWEEN 575 AND 584
    GROUP BY production_id, outlet_id, quality
    HAVING SUM(CASE WHEN movement_type IN ('IN','TRANSFER_IN') THEN quantity
                     WHEN movement_type IN ('OUT','TRANSFER_OUT','SALE') THEN -quantity
                     WHEN movement_type='QUALITY_CHANGE' THEN quantity ELSE 0 END) < 0
  ) x;
  IF bad > 0 THEN RAISE EXCEPTION 'retag incomplete: % batch-137 (production,outlet,quality) balances still negative', bad; END IF;
END $$;

COMMIT;
