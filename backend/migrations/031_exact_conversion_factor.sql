-- Ingredient conversion factors were cut to 6 decimal places.
--
-- The factor is "how many boxes is one gram", so a 9,000 g box of yeast needs
-- 1/9000 = 0.000111111... The column was NUMERIC(10,6), which silently stored
-- 0.000111: a full box then showed as 0.999, and no edit could correct it.

ALTER TABLE item ALTER COLUMN conversion_factor TYPE NUMERIC;

-- Put back what was cut off, where only one whole pack size could have been
-- meant: 0.006410 can only be 1/156. Where several sizes round to the same
-- stored value there is nothing to go on and it is left alone.
UPDATE item
   SET conversion_factor = 1 / ROUND(1 / conversion_factor)
 WHERE conversion_factor > 0 AND conversion_factor < 1
   AND conversion_factor <> 1 / ROUND(1 / conversion_factor)
   AND ROUND(1 / ROUND(1 / conversion_factor), 6) = conversion_factor
   AND ROUND(1 / (ROUND(1 / conversion_factor) + 1), 6) <> conversion_factor
   AND ROUND(1 / GREATEST(ROUND(1 / conversion_factor) - 1, 1), 6) <> conversion_factor;

-- Yeast is one of those, but its box is known to be 9,000 g.
UPDATE item
   SET conversion_factor = 1 / 9000::numeric
 WHERE name = 'Yeast' AND human_readable_unit = 'Box' AND conversion_factor = 0.000111;
