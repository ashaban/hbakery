-- Sales-projection-driven production planning: given expected sales per
-- delivery route for an upcoming day, work out how much of each product
-- needs to be produced the day before, how many mixer batches that is,
-- and how much flour each assigned staff member needs to pull.
--
-- Standalone planning/reporting tool — deliberately not wired into the
-- Productions module. Staff still create the real production batch
-- themselves; this just tells them what to plan for.

-- Two fixed per-product conversion factors, previously only known by
-- whoever kept the spreadsheet:
--   units_per_batch    — how many pieces one mixer batch of this product
--                         yields (used to turn a sales total into a
--                         mixer-batch count).
--   flour_kg_per_batch — how many kg of flour one mixer batch of this
--                         product needs (used to turn a staff's assigned
--                         batch count into how much flour they should
--                         pull).
-- Both nullable: existing products don't need to backfill these before
-- they can keep being sold/produced as normal: the planning screen just
-- can't compute a mixer/flour figure for a product missing them yet.
ALTER TABLE product
  ADD COLUMN IF NOT EXISTS units_per_batch NUMERIC,
  ADD COLUMN IF NOT EXISTS flour_kg_per_batch NUMERIC;

-- Reusable list of delivery routes/destinations used when building a
-- projection (the spreadsheet's DAUDI/DULA/PONGWE/STR16/GUTA columns).
-- Deliberately separate from `outlet` — these are informal planning
-- labels, not real stock/sales-tracked locations.
CREATE TABLE IF NOT EXISTS production_plan_route (
  id SERIAL PRIMARY KEY,
  name VARCHAR(100) NOT NULL UNIQUE,
  is_active BOOLEAN NOT NULL DEFAULT true,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

-- One row per sale day being planned. production_date defaults to the day
-- before sale_date (how the spreadsheet always laid it out) but is stored
-- explicitly and editable, in case that one-day rule doesn't always hold.
CREATE TABLE IF NOT EXISTS production_plan (
  id SERIAL PRIMARY KEY,
  sale_date DATE NOT NULL UNIQUE,
  production_date DATE NOT NULL,
  notes TEXT,
  created_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  updated_at TIMESTAMP WITHOUT TIME ZONE
);

-- Expected quantity of one product for one route within a plan (the
-- spreadsheet's per-column sales cells).
CREATE TABLE IF NOT EXISTS production_plan_item (
  id SERIAL PRIMARY KEY,
  plan_id INTEGER NOT NULL REFERENCES production_plan(id) ON DELETE CASCADE,
  product_id INTEGER NOT NULL REFERENCES product(id) ON DELETE RESTRICT,
  route_id INTEGER NOT NULL REFERENCES production_plan_route(id) ON DELETE RESTRICT,
  quantity NUMERIC NOT NULL DEFAULT 0 CHECK (quantity >= 0),
  UNIQUE(plan_id, product_id, route_id)
);

CREATE INDEX IF NOT EXISTS idx_production_plan_item_plan ON production_plan_item(plan_id);

-- Manual mixer-batch split between staff for one product within a plan
-- (the spreadsheet's AMIRI/LAZARO batch-count columns). Flour needed per
-- staff = batches * product.flour_kg_per_batch, computed on read rather
-- than stored, so it always reflects the product's current factor.
CREATE TABLE IF NOT EXISTS production_plan_staff_split (
  id SERIAL PRIMARY KEY,
  plan_id INTEGER NOT NULL REFERENCES production_plan(id) ON DELETE CASCADE,
  product_id INTEGER NOT NULL REFERENCES product(id) ON DELETE RESTRICT,
  staff_id INTEGER NOT NULL REFERENCES staff(id) ON DELETE RESTRICT,
  batches NUMERIC NOT NULL DEFAULT 0 CHECK (batches >= 0),
  UNIQUE(plan_id, product_id, staff_id)
);

CREATE INDEX IF NOT EXISTS idx_production_plan_staff_split_plan ON production_plan_staff_split(plan_id);

INSERT INTO tasks (code, display, category) VALUES
  ('can_see_production_plans', 'Can see production plans', 'Production Planning'),
  ('can_manage_production_plans', 'Can create/edit production plans', 'Production Planning')
ON CONFLICT (code) DO NOTHING;

-- Grant to whoever can already manage productions: this is strictly a
-- planning aid for the same job, so it adds no new privilege to anyone
-- while keeping the two independently assignable going forward.
INSERT INTO role_tasks (role_id, task_id)
SELECT rt.role_id, t.id
FROM role_tasks rt
JOIN tasks existing ON existing.id = rt.task_id AND existing.code = 'can_see_production'
CROSS JOIN tasks t
WHERE t.code = 'can_see_production_plans'
ON CONFLICT DO NOTHING;

INSERT INTO role_tasks (role_id, task_id)
SELECT rt.role_id, t.id
FROM role_tasks rt
JOIN tasks existing ON existing.id = rt.task_id AND existing.code = 'can_schedule_production'
CROSS JOIN tasks t
WHERE t.code = 'can_manage_production_plans'
ON CONFLICT DO NOTHING;
