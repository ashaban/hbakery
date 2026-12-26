-- Redefines a production-plan "route" from a free-text label to an actual
-- (driver, outlet) pairing, both picked from existing staff/outlet
-- records — so a plan says "Amiri is taking these to Bakery Shop" instead
-- of an arbitrary typed name with no link to real data.
--
-- Routes are no longer a globally-managed reusable list: which driver
-- goes to which outlet can change day to day, so they're now scoped to
-- one plan and built by picking from the existing staff/outlet pickers
-- when editing that plan.
--
-- The old free-text route_id can't be mapped onto a driver+outlet pair
-- (there's no way to know which driver "DAUDI" meant), so this drops and
-- recreates production_plan_item/production_plan_route. At the time of
-- writing this only holds a handful of just-created test rows, not real
-- planning data.
DROP TABLE IF EXISTS production_plan_item;
DROP TABLE IF EXISTS production_plan_route;

CREATE TABLE production_plan_route (
  id SERIAL PRIMARY KEY,
  plan_id INTEGER NOT NULL REFERENCES production_plan(id) ON DELETE CASCADE,
  staff_id INTEGER NOT NULL REFERENCES staff(id) ON DELETE RESTRICT,
  outlet_id INTEGER NOT NULL REFERENCES outlet(id) ON DELETE RESTRICT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  UNIQUE(plan_id, staff_id, outlet_id)
);

CREATE INDEX idx_production_plan_route_plan ON production_plan_route(plan_id);

CREATE TABLE production_plan_item (
  id SERIAL PRIMARY KEY,
  plan_id INTEGER NOT NULL REFERENCES production_plan(id) ON DELETE CASCADE,
  product_id INTEGER NOT NULL REFERENCES product(id) ON DELETE RESTRICT,
  route_id INTEGER NOT NULL REFERENCES production_plan_route(id) ON DELETE CASCADE,
  quantity NUMERIC NOT NULL DEFAULT 0 CHECK (quantity >= 0),
  UNIQUE(plan_id, product_id, route_id)
);

CREATE INDEX idx_production_plan_item_plan ON production_plan_item(plan_id);
