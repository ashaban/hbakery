-- What it costs to bake: ovens, their burn rates, and how long each product
-- needs in each of them.
--
-- Two kinds of oven, and they are priced differently on purpose:
--
--   FUEL      burns a measured volume over a period — "30 litres per 10
--             minutes" — and the money comes from a fuel price per litre
--             that is maintained separately, because the price moves.
--
--   ELECTRIC  is already stated in money — "1,000 TZS of units per 12
--             minutes" — so no separate price list is needed. Electricity
--             here is bought as prepaid units, so the person topping up
--             knows the shilling figure, not a kWh rate.
--
-- ── How a quantity becomes a cost ────────────────────────────────────
--
-- An oven bakes a LOAD at a time, and how many units fit depends on both
-- the oven and the product — a big oven takes more Bingo than a small one,
-- and more Bajaj Mgongo than Bingo. So capacity lives on the pairing, not
-- on either one alone:
--
--   loads   = ceil(quantity / units_per_load)
--   minutes = loads * bake_minutes
--   cost    = minutes converted through the oven's burn rate
--
-- Loads round UP because a half-full oven still runs a full bake cycle.

-- ─────────────────────────────────────────────────────────────────────
-- 1. Fuel prices
-- ─────────────────────────────────────────────────────────────────────
--
-- Separate from cost_type, which records money already spent. This is the
-- current price used to value future baking.

CREATE TABLE IF NOT EXISTS fuel_type (
  id SERIAL PRIMARY KEY,
  name TEXT NOT NULL UNIQUE,
  price_per_litre NUMERIC(14,2) NOT NULL CHECK (price_per_litre >= 0),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

INSERT INTO fuel_type (name, price_per_litre) VALUES
  ('Diesel', 0), ('Gas', 0), ('Kerosene', 0)
ON CONFLICT (name) DO NOTHING;

-- ─────────────────────────────────────────────────────────────────────
-- 2. The ovens
-- ─────────────────────────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS oven (
  id SERIAL PRIMARY KEY,
  name TEXT NOT NULL UNIQUE,
  kind TEXT NOT NULL CHECK (kind IN ('FUEL', 'ELECTRIC')),

  -- The burn rate, expressed over a period the baker can actually observe.
  -- Both kinds measure against minutes; only the numerator differs.
  burn_minutes NUMERIC(10,2) NOT NULL CHECK (burn_minutes > 0),

  -- FUEL only: litres consumed over burn_minutes.
  litres_per_period NUMERIC(12,3),
  fuel_type_id INTEGER REFERENCES fuel_type(id),

  -- ELECTRIC only: shillings of units consumed over burn_minutes.
  cost_per_period NUMERIC(14,2),

  notes TEXT,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
  created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),

  -- Each kind must carry its own rate and not the other's, or the cost
  -- calculation would silently have nothing to work from.
  CONSTRAINT oven_rate_matches_kind CHECK (
    (kind = 'FUEL'
       AND litres_per_period IS NOT NULL AND litres_per_period > 0
       AND fuel_type_id IS NOT NULL
       AND cost_per_period IS NULL)
    OR
    (kind = 'ELECTRIC'
       AND cost_per_period IS NOT NULL AND cost_per_period > 0
       AND litres_per_period IS NULL AND fuel_type_id IS NULL)
  )
);

-- ─────────────────────────────────────────────────────────────────────
-- 3. How long each product needs, in each oven
-- ─────────────────────────────────────────────────────────────────────
--
-- A product may not be bakeable in every oven; only the pairings entered
-- here are offered. Exactly one per product can be the default.

CREATE TABLE IF NOT EXISTS product_oven (
  id SERIAL PRIMARY KEY,
  product_id INTEGER NOT NULL REFERENCES product(id) ON DELETE CASCADE,
  oven_id INTEGER NOT NULL REFERENCES oven(id) ON DELETE CASCADE,
  bake_minutes NUMERIC(10,2) NOT NULL CHECK (bake_minutes > 0),
  units_per_load NUMERIC(12,2) NOT NULL CHECK (units_per_load > 0),
  is_default BOOLEAN NOT NULL DEFAULT FALSE,
  UNIQUE (product_id, oven_id)
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_product_oven_one_default
  ON product_oven (product_id) WHERE is_default;

-- ─────────────────────────────────────────────────────────────────────
-- 4. What a production actually burned
-- ─────────────────────────────────────────────────────────────────────
--
-- Snapshotted, like the crew and their pay rates: fuel prices move and burn
-- rates get corrected, and neither should rewrite what a past bake cost.

ALTER TABLE product_production
  ADD COLUMN IF NOT EXISTS oven_id INTEGER REFERENCES oven(id),
  ADD COLUMN IF NOT EXISTS bake_loads NUMERIC(10,2),
  ADD COLUMN IF NOT EXISTS bake_minutes NUMERIC(12,2),
  ADD COLUMN IF NOT EXISTS bake_litres NUMERIC(12,3),
  ADD COLUMN IF NOT EXISTS bake_cost NUMERIC(14,2);

COMMENT ON COLUMN product_production.bake_cost IS
  'Energy cost of baking this production, priced at the rates in force when it was saved. Snapshotted so a later fuel price change does not rewrite history.';

CREATE INDEX IF NOT EXISTS idx_product_production_oven
  ON product_production (oven_id) WHERE oven_id IS NOT NULL;

-- ─────────────────────────────────────────────────────────────────────
-- 5. Permission
-- ─────────────────────────────────────────────────────────────────────

INSERT INTO tasks (code, display, category)
SELECT 'can_manage_ovens', 'Can manage ovens and baking costs', 'production'
WHERE NOT EXISTS (SELECT 1 FROM tasks WHERE code = 'can_manage_ovens');

INSERT INTO role_tasks (role_id, task_id)
SELECT DISTINCT rt.role_id, (SELECT id FROM tasks WHERE code = 'can_manage_ovens')
FROM role_tasks rt
JOIN tasks t ON t.id = rt.task_id
WHERE t.code = 'can_schedule_production'
  AND NOT EXISTS (
    SELECT 1 FROM role_tasks x
     WHERE x.role_id = rt.role_id
       AND x.task_id = (SELECT id FROM tasks WHERE code = 'can_manage_ovens')
  );
