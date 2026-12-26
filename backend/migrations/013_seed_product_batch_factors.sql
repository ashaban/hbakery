-- Seeds the two per-product planning factors (010_production_plan.sql
-- only added the columns, not the values) from the client's original
-- "PRODUCTION PLAN OCT.xlsx" spreadsheet, so they're reproducible on a
-- fresh restore/environment instead of only existing as one-off values in
-- whichever database someone happened to type them into.
--
-- Only fills in a value where one isn't already set, so this is safe to
-- re-run and won't clobber anything entered by hand since.
UPDATE product SET units_per_batch = 42, flour_kg_per_batch = 20
  WHERE name = 'Bingo' AND units_per_batch IS NULL;
UPDATE product SET units_per_batch = 91, flour_kg_per_batch = 20
  WHERE name = 'Medium Bread' AND units_per_batch IS NULL;
UPDATE product SET units_per_batch = 92, flour_kg_per_batch = 13
  WHERE name = 'Mini Bread' AND units_per_batch IS NULL;
UPDATE product SET units_per_batch = 30, flour_kg_per_batch = 12
  WHERE name = 'Ring' AND units_per_batch IS NULL;
UPDATE product SET units_per_batch = 50, flour_kg_per_batch = 12
  WHERE name = 'Tennis' AND units_per_batch IS NULL;
UPDATE product SET units_per_batch = 52, flour_kg_per_batch = 20
  WHERE name = 'Safari' AND units_per_batch IS NULL;
UPDATE product SET units_per_batch = 103, flour_kg_per_batch = 10
  WHERE name = 'Bajaj Mgongo' AND units_per_batch IS NULL;

-- Andazi, Doughnut, Medium Milk, and Milk Bread weren't on the original
-- spreadsheet, so there's no known factor to seed for them — someone
-- needs to fill those in via Settings > Products before the Production
-- Plan page can compute mixer batches/flour for those products.
