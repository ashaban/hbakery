-- The same oven, loaded with racks of different sizes.
--
-- Bread goes into an oven on racks, and a few products are baked on racks of
-- more than one size. The oven and the baking time stay the same; only how
-- many units go in at once changes, and with it the number of loads and what
-- the bake costs.
--
-- So a product may now list an oven more than once, each time with a
-- different units_per_load, and the production records which one was used.
-- Products with one rack size are unaffected.

ALTER TABLE product_oven
  DROP CONSTRAINT IF EXISTS product_oven_product_id_oven_id_key;

-- Listing the same oven twice with the same load would be a plain duplicate.
CREATE UNIQUE INDEX IF NOT EXISTS idx_product_oven_load
  ON product_oven (product_id, oven_id, units_per_load);

ALTER TABLE product_production
  ADD COLUMN IF NOT EXISTS bake_units_per_load NUMERIC(12,2);

COMMENT ON COLUMN product_production.bake_units_per_load IS
  'Units per oven load used for this production. Null where it was baked before load sizes were recorded, or has no oven.';
