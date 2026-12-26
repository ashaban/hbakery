-- Which expenses are overheads, and how long each kind usually covers.
--
-- The unit costing already charges truck fuel, oven diesel and drivers' pay to
-- the bread, so taking every expense off the margin would charge them twice.
-- in_unit_cost marks those types. Everything else that counts is an overhead
-- and comes off the margin to give the profit. Types with affects_margin 'No'
-- (owner drawings) are in neither.

ALTER TABLE cost_type
  ADD COLUMN IF NOT EXISTS in_unit_cost BOOLEAN NOT NULL DEFAULT FALSE;

-- Fills in the dates when an expense is entered, so a month of internet is
-- shared over the month instead of landing on the day it was paid. A type that
-- covers a MONTH is also treated as a regular bill: the dashboard says when a
-- month has none. QUARTER and YEAR are for big items paid once.
ALTER TABLE cost_type
  ADD COLUMN IF NOT EXISTS covers TEXT NOT NULL DEFAULT 'DAY';

ALTER TABLE cost_type DROP CONSTRAINT IF EXISTS cost_type_covers_known;
ALTER TABLE cost_type ADD CONSTRAINT cost_type_covers_known
  CHECK (covers IN ('DAY', 'WEEK', 'MONTH', 'QUARTER', 'YEAR'));

-- First guesses from the names in use. Settings, Cost Types can change them.
UPDATE cost_type SET in_unit_cost = TRUE
 WHERE affects_margin <> 'No'
   AND name ~* '^\s*(fuel|wages|gas\s*$)|diesel|labour charge|off.?loading|traffic|municipal levy|ferry';

UPDATE cost_type
   SET covers = CASE
     WHEN name ~* 'internet|^\s*rent|water bill|nssf' THEN 'MONTH'
     WHEN name ~* '^\s*electricity|diesel' THEN 'WEEK'
     WHEN name ~* 'trolley' THEN 'YEAR'
     ELSE covers
   END;
