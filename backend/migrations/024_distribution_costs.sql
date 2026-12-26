-- Getting product to the outlet, and selling it once it is there.
--
-- Ingredients and production labour are already costed. This covers the two
-- steps after that:
--
--   DISTRIBUTION  what it costs to move stock to an outlet — fuel, ferry,
--                 loading, and the unpredictable ones like a traffic fine.
--   SELLING       what it costs to have someone there selling it — a
--                 driver's day on a vehicle, a shopkeeper's day in a shop.
--
-- ── Why everything is snapshotted onto the transfer ──────────────────
--
-- Route and outlet costs are standing figures that get edited: fuel goes up,
-- a ferry fare changes. If a transfer merely POINTED at them, correcting
-- today's fuel price would silently rewrite what every past delivery cost.
-- So the applicable costs are copied onto the transfer when it is saved, the
-- same rule already used for a production's crew and their pay rates.

-- ─────────────────────────────────────────────────────────────────────
-- 1. One shared, user-extensible list of cost types
-- ─────────────────────────────────────────────────────────────────────
--
-- Deliberately separate from cost_type, which describes EXPENDITURES (money
-- leaving the business, categorised for the P&L). These describe what a
-- delivery consists of, and the same name has to be selectable on a route, a
-- shop and an ad-hoc transfer line.

CREATE TABLE IF NOT EXISTS delivery_cost_type (
  id SERIAL PRIMARY KEY,
  name TEXT NOT NULL UNIQUE,
  -- Kept so a type can be retired without breaking the historical rows that
  -- reference it.
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

INSERT INTO delivery_cost_type (name) VALUES
  ('Fuel'), ('Ferry / Panton'), ('Transport'), ('Loading'), ('Off-loading'),
  ('Parking'), ('Toll'), ('Traffic Penalty'), ('Municipal Levy'), ('Allowance')
ON CONFLICT (name) DO NOTHING;

-- ─────────────────────────────────────────────────────────────────────
-- 2. Routes, for vehicle outlets
-- ─────────────────────────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS outlet_route (
  id SERIAL PRIMARY KEY,
  -- Belongs to one vehicle: the cost of a run depends on the vehicle doing
  -- it, so "Town run" on the truck and on the pikipiki are not the same route.
  outlet_id INTEGER NOT NULL REFERENCES outlet(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  notes TEXT,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
  created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
  UNIQUE (outlet_id, name)
);

CREATE TABLE IF NOT EXISTS outlet_route_cost (
  id SERIAL PRIMARY KEY,
  route_id INTEGER NOT NULL REFERENCES outlet_route(id) ON DELETE CASCADE,
  cost_type_id INTEGER NOT NULL REFERENCES delivery_cost_type(id),
  amount NUMERIC(14,2) NOT NULL CHECK (amount >= 0),
  UNIQUE (route_id, cost_type_id)
);

-- ─────────────────────────────────────────────────────────────────────
-- 3. Standing costs on a shop outlet
-- ─────────────────────────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS outlet_cost (
  id SERIAL PRIMARY KEY,
  outlet_id INTEGER NOT NULL REFERENCES outlet(id) ON DELETE CASCADE,
  cost_type_id INTEGER NOT NULL REFERENCES delivery_cost_type(id),
  amount NUMERIC(14,2) NOT NULL CHECK (amount >= 0),
  UNIQUE (outlet_id, cost_type_id)
);

-- ─────────────────────────────────────────────────────────────────────
-- 4. Which staff work at which outlet
-- ─────────────────────────────────────────────────────────────────────
--
-- outlet_staff already exists but maps USERS (logins) to outlets, for access
-- control. Most shopkeepers have no login, so selling labour needs its own
-- link to the staff record that carries the daily rate.

CREATE TABLE IF NOT EXISTS outlet_staff_assignment (
  id SERIAL PRIMARY KEY,
  outlet_id INTEGER NOT NULL REFERENCES outlet(id) ON DELETE CASCADE,
  staff_id INTEGER NOT NULL REFERENCES staff(id) ON DELETE CASCADE,
  role TEXT,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
  UNIQUE (outlet_id, staff_id)
);

CREATE INDEX IF NOT EXISTS idx_outlet_staff_assignment_active
  ON outlet_staff_assignment (outlet_id) WHERE is_active;

-- ─────────────────────────────────────────────────────────────────────
-- 5. The transfer: which route, which driver, and what it actually cost
-- ─────────────────────────────────────────────────────────────────────

ALTER TABLE stock_transfer
  ADD COLUMN IF NOT EXISTS route_id INTEGER REFERENCES outlet_route(id),
  -- The driver on this run. Their day is a SELLING cost for the vehicle,
  -- spread over whatever it sells that day — not over what it carried.
  ADD COLUMN IF NOT EXISTS driver_staff_id INTEGER REFERENCES staff(id),
  ADD COLUMN IF NOT EXISTS driver_daily_rate NUMERIC(14,2);

COMMENT ON COLUMN stock_transfer.driver_daily_rate IS
  'The driver''s rate as it was on the day. Snapshotted so a later pay rise does not rewrite past deliveries.';

-- Every cost line that applies to one transfer, whatever its origin.
CREATE TABLE IF NOT EXISTS stock_transfer_cost (
  id SERIAL PRIMARY KEY,
  transfer_id INTEGER NOT NULL REFERENCES stock_transfer(id) ON DELETE CASCADE,
  -- Null for a one-off the user typed a name for rather than picking a type.
  cost_type_id INTEGER REFERENCES delivery_cost_type(id),
  description TEXT,
  amount NUMERIC(14,2) NOT NULL CHECK (amount >= 0),
  -- Where the line came from, so the UI can show what was inherited from the
  -- route or the shop versus what was added by hand on the day.
  source TEXT NOT NULL CHECK (source IN ('ROUTE', 'OUTLET', 'ADHOC')),
  created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_stock_transfer_cost_transfer
  ON stock_transfer_cost (transfer_id);

-- A line must be identifiable: either it names a predefined type, or the
-- user described it. A row with neither could never be reported on.
ALTER TABLE stock_transfer_cost
  ADD CONSTRAINT stock_transfer_cost_identified
    CHECK (cost_type_id IS NOT NULL OR NULLIF(TRIM(description), '') IS NOT NULL);

-- ─────────────────────────────────────────────────────────────────────
-- 6. Permission
-- ─────────────────────────────────────────────────────────────────────
--
-- Granted to every role that can already manage stock transfers, so the
-- setup screens are reachable the moment this ships rather than being
-- invisible until someone finds them in the permissions editor.

INSERT INTO tasks (code, display, category)
SELECT 'can_manage_delivery_costs', 'Can manage delivery costs, routes and outlet staff', 'stock'
WHERE NOT EXISTS (SELECT 1 FROM tasks WHERE code = 'can_manage_delivery_costs');

INSERT INTO role_tasks (role_id, task_id)
SELECT DISTINCT rt.role_id, (SELECT id FROM tasks WHERE code = 'can_manage_delivery_costs')
FROM role_tasks rt
JOIN tasks t ON t.id = rt.task_id
WHERE t.code = 'can_transfer_stock'
  AND NOT EXISTS (
    SELECT 1 FROM role_tasks x
     WHERE x.role_id = rt.role_id
       AND x.task_id = (SELECT id FROM tasks WHERE code = 'can_manage_delivery_costs')
  );
