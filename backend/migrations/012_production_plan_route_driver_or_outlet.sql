-- A route is a sales channel for the day — either a driver going out to
-- sell (staff_id) or a fixed outlet's own sales staff (outlet_id), not
-- necessarily both together the way 011 required. Loosens both columns
-- to nullable with a "pick at least one" check instead.
ALTER TABLE production_plan_route
  ALTER COLUMN staff_id DROP NOT NULL,
  ALTER COLUMN outlet_id DROP NOT NULL;

ALTER TABLE production_plan_route
  DROP CONSTRAINT IF EXISTS production_plan_route_plan_id_staff_id_outlet_id_key;

ALTER TABLE production_plan_route
  ADD CONSTRAINT production_plan_route_has_staff_or_outlet
    CHECK (staff_id IS NOT NULL OR outlet_id IS NOT NULL);
