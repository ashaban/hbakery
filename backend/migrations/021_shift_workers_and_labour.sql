-- Production labour: shift workers, and per-quantity piece work.
--
-- Until now a production's labour was recorded only as "which staff were
-- involved" (product_production_staff), with no money attached — so the cost of
-- a loaf included its flour but not the hands that made it.
--
-- Two ways labour is actually paid here, and the product decides which:
--
--   SHIFT        A crew works a shift; their combined daily pay is shared out
--                across everything that shift produced, by flour weight.
--   PER_QUANTITY Piece work — Andazi is paid per pocket of flour, regardless of
--                who is on shift. Rate x pockets, and no share of any crew cost.
--
-- product_production_staff is deliberately kept, not dropped: it holds 1,744
-- rows of real history, and it is still exactly the right shape for "who worked
-- on this production". What changes is that it is now filled in from the shift
-- rather than picked by hand, and it carries the rate that was in force at the
-- time.

-- ─────────────────────────────────────────────────────────────────────
-- 1. Staff: what a day of this person's time costs
-- ─────────────────────────────────────────────────────────────────────
--
-- Kept alongside the monthly salary rather than derived from it: a month's
-- shift count is not known until the month ends, and deriving would make a
-- product's cost drift retroactively as more shifts are worked.

ALTER TABLE staff
  ADD COLUMN IF NOT EXISTS daily_salary NUMERIC(12,2);

COMMENT ON COLUMN staff.daily_salary IS
  'What one day of this person''s labour costs. Used to price shifts. Independent of salary (monthly), which stays the payroll figure.';

-- ─────────────────────────────────────────────────────────────────────
-- 2. Shifts
-- ─────────────────────────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS work_shift (
  id SERIAL PRIMARY KEY,
  name TEXT,
  leader_staff_id INTEGER REFERENCES staff(id) ON DELETE SET NULL,
  starts_at TIMESTAMP WITHOUT TIME ZONE NOT NULL,
  ends_at TIMESTAMP WITHOUT TIME ZONE NOT NULL,
  notes TEXT,
  created_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
  created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
  -- A shift that ends before it starts would silently never match a
  -- production, which is far harder to notice than a rejected save.
  CONSTRAINT work_shift_span CHECK (ends_at > starts_at)
);

-- Productions are matched to a shift by "which shift was running at this
-- time", so that lookup is the one that has to be fast.
CREATE INDEX IF NOT EXISTS idx_work_shift_span ON work_shift (starts_at, ends_at);

CREATE TABLE IF NOT EXISTS work_shift_member (
  shift_id INTEGER NOT NULL REFERENCES work_shift(id) ON DELETE CASCADE,
  staff_id INTEGER NOT NULL REFERENCES staff(id) ON DELETE CASCADE,
  -- Snapshot: a later pay rise must not silently rewrite what last month's
  -- bread cost to make.
  daily_rate NUMERIC(12,2),
  PRIMARY KEY (shift_id, staff_id)
);

-- ─────────────────────────────────────────────────────────────────────
-- 3. How each product's labour is charged
-- ─────────────────────────────────────────────────────────────────────

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'labour_basis') THEN
    CREATE TYPE labour_basis AS ENUM ('SHIFT', 'PER_QUANTITY');
  END IF;
END $$;

ALTER TABLE product
  ADD COLUMN IF NOT EXISTS labour_basis labour_basis NOT NULL DEFAULT 'SHIFT';

-- For PER_QUANTITY only: which ingredient's human-readable unit the rate is
-- quoted in, and how much one of those units costs. Andazi is 4,000 per Bag
-- of Wheatflour, and item.conversion_factor already turns kg into Bags.
ALTER TABLE product
  ADD COLUMN IF NOT EXISTS labour_item_id INTEGER REFERENCES item(id) ON DELETE SET NULL;
ALTER TABLE product
  ADD COLUMN IF NOT EXISTS labour_rate_per_unit NUMERIC(12,2);

-- Either it is piece work and both settings are present, or it is not and
-- they are irrelevant. Half-configured piece work would silently cost zero.
ALTER TABLE product DROP CONSTRAINT IF EXISTS product_labour_settings;
ALTER TABLE product ADD CONSTRAINT product_labour_settings CHECK (
  labour_basis <> 'PER_QUANTITY'
  OR (labour_item_id IS NOT NULL AND labour_rate_per_unit IS NOT NULL)
);

-- ─────────────────────────────────────────────────────────────────────
-- 4. Production: which shift it belongs to
-- ─────────────────────────────────────────────────────────────────────

ALTER TABLE product_production
  ADD COLUMN IF NOT EXISTS shift_id INTEGER REFERENCES work_shift(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_product_production_shift
  ON product_production (shift_id) WHERE shift_id IS NOT NULL;

-- The rate this person was on for this production. NULL on the 1,744
-- historical rows: nobody recorded a rate then, and inventing one would be
-- worse than reporting the labour cost as unknown.
ALTER TABLE product_production_staff
  ADD COLUMN IF NOT EXISTS daily_rate NUMERIC(12,2);

-- ─────────────────────────────────────────────────────────────────────
-- 5. Which ingredient is "flour"
-- ─────────────────────────────────────────────────────────────────────
--
-- A shift's pay is shared out by flour weight, so the costing has to know
-- which ingredient that is. A flag beats hardcoding an item id in code: the
-- bakery can change what counts as flour without a deploy, and the answer is
-- visible in the data rather than buried in a module.
--
-- Actual consumption is used rather than product.flour_kg_per_batch, because
-- consumption is recorded for every production (5,946 rows, no gaps) while the
-- batch factors are missing on 4 of 11 products.

ALTER TABLE item
  ADD COLUMN IF NOT EXISTS is_flour BOOLEAN NOT NULL DEFAULT false;

COMMENT ON COLUMN item.is_flour IS
  'Marks the ingredient whose consumed weight shares a shift''s labour cost across products.';

UPDATE item SET is_flour = true
 WHERE name ILIKE '%flour%' AND NOT EXISTS (SELECT 1 FROM item WHERE is_flour);

-- ─────────────────────────────────────────────────────────────────────
-- 6. Permission
-- ─────────────────────────────────────────────────────────────────────
--
-- Its own task rather than reusing can_schedule_production: rostering staff is
-- a different job from planning what gets baked, and a bakery may well want to
-- delegate one without the other.
--
-- Granted to every role that can already schedule production, so the feature
-- is usable the moment it ships instead of being invisible until someone finds
-- it in the permissions screen.

INSERT INTO tasks (code, display, category)
SELECT 'can_manage_shifts', 'Can manage work shifts', 'production'
WHERE NOT EXISTS (SELECT 1 FROM tasks WHERE code = 'can_manage_shifts');

INSERT INTO role_tasks (role_id, task_id)
SELECT DISTINCT rt.role_id, (SELECT id FROM tasks WHERE code = 'can_manage_shifts')
FROM role_tasks rt
JOIN tasks t ON t.id = rt.task_id
WHERE t.code = 'can_schedule_production'
  AND NOT EXISTS (
    SELECT 1 FROM role_tasks x
    WHERE x.role_id = rt.role_id
      AND x.task_id = (SELECT id FROM tasks WHERE code = 'can_manage_shifts')
  );
