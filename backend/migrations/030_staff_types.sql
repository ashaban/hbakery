-- What kind of work each person does: production, driver, shopkeeper, other.
--
-- "position" is free text (Assistan, Salesman(Driver), Salesman (Driver)), so
-- nothing can be filtered on it reliably. That is why drivers were offered
-- when building a production shift. The type is a fixed list instead, and a
-- person may have more than one, since some cover two jobs.
--
-- An empty list means nobody has said yet. It is not the same as 'other'.

ALTER TABLE staff
  ADD COLUMN IF NOT EXISTS staff_types TEXT[] NOT NULL DEFAULT '{}';

ALTER TABLE staff DROP CONSTRAINT IF EXISTS staff_types_known;
ALTER TABLE staff ADD CONSTRAINT staff_types_known
  CHECK (staff_types <@ ARRAY['production', 'driver', 'shopkeeper', 'other']::text[]);

-- First guess from the position already on record. Anything unrecognised is
-- left empty for someone to fill in on the Staff page.
UPDATE staff
   SET staff_types = CASE
     WHEN position ILIKE '%driver%' OR position ILIKE '%dereva%' THEN ARRAY['driver']
     WHEN position ILIKE '%shop%' OR position ILIKE '%cashier%' THEN ARRAY['shopkeeper']
     WHEN position ~* 'clean|watchman|guard|security|account|manager|office' THEN ARRAY['other']
     WHEN position ~* 'baker|mixer|slicer|oven|pack|production|assistan' THEN ARRAY['production']
     ELSE '{}'
   END
 WHERE staff_types = '{}';
