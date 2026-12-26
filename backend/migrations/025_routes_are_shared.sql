-- Routes belong to the round, not to a vehicle.
--
-- 024 tied a route to one vehicle, reasoning that fuel for a truck differs
-- from fuel for a pikipiki. That was wrong about how the work is organised:
-- a vehicle is assigned a route on the day — whichever car is free runs the
-- town round — so owning a route by vehicle would mean duplicating the same
-- round for every car that might drive it.
--
-- The vehicle link is removed rather than made optional. An optional link
-- would leave two ways to model the same thing and force every query to
-- handle both; the vehicle that ran a route is already recorded where it
-- belongs, on the transfer.
--
-- Safe to do outright: no routes or route-costed transfers exist yet.

ALTER TABLE outlet_route DROP CONSTRAINT IF EXISTS outlet_route_outlet_id_name_key;
ALTER TABLE outlet_route DROP COLUMN IF EXISTS outlet_id;

-- The name is now the identity: one "Town run", used by whichever vehicle
-- is assigned it.
ALTER TABLE outlet_route
  ADD CONSTRAINT outlet_route_name_key UNIQUE (name);

-- outlet_route no longer describes an outlet's route; it is a route the
-- business runs. Renamed so the next person reading the schema is not
-- looking for an outlet link that is deliberately absent.
ALTER TABLE outlet_route RENAME TO delivery_route;
ALTER TABLE outlet_route_cost RENAME TO delivery_route_cost;

COMMENT ON TABLE delivery_route IS
  'A delivery round. Any vehicle can be assigned one; which vehicle actually ran it is recorded on the transfer.';
