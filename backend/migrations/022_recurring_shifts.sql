-- Shifts become weekly patterns rather than one-off dated blocks.
--
-- A shift was a single dated window (26 Aug 22:00 → 27 Aug 06:00), which
-- meant re-creating every shift each week. It is now a recurring pattern —
-- "Monday and Tuesday, 22:00 to 06:00" — that applies to every matching day.
--
-- ── Why productions also need an occurrence date ────────────────────
--
-- Once a shift recurs, shift_id alone no longer says WHICH night a
-- production belongs to: every Monday shares one id. The wage pool is per
-- night — a crew is paid for Monday, not for "all Mondays" — so a
-- production records the date the shift STARTED alongside the shift id.
-- For an overnight shift that is the evening date, so a 02:00 Tuesday
-- production is correctly pooled with Monday night's crew.
--
-- ── What protects history from later edits ──────────────────────────
--
-- Editing a shift (new crew, different hours) must never change what past
-- productions cost. Three snapshots make that true, and none of them read
-- the shift definition after the fact:
--   * product_production_staff holds the crew, per production
--   * product_production_staff.daily_rate holds each person's pay AS IT WAS
--   * product_production.shift_date holds which night it belonged to
-- The cost is then derived from those, so it stays stable no matter how the
-- shift pattern is edited afterwards.

-- ─────────────────────────────────────────────────────────────────────
-- 1. The recurring pattern
-- ─────────────────────────────────────────────────────────────────────

-- ISO weekday numbers: 1 = Monday … 7 = Sunday, matching EXTRACT(ISODOW).
ALTER TABLE work_shift
  ADD COLUMN IF NOT EXISTS days_of_week SMALLINT[],
  ADD COLUMN IF NOT EXISTS start_time TIME,
  ADD COLUMN IF NOT EXISTS end_time TIME;

-- Convert the existing dated shifts into the day/time they represent.
UPDATE work_shift
   SET days_of_week = ARRAY[EXTRACT(ISODOW FROM starts_at)::smallint],
       start_time   = starts_at::time,
       end_time     = ends_at::time
 WHERE days_of_week IS NULL
   AND starts_at IS NOT NULL;

ALTER TABLE work_shift
  ALTER COLUMN days_of_week SET NOT NULL,
  ALTER COLUMN start_time SET NOT NULL,
  ALTER COLUMN end_time SET NOT NULL;

-- A shift has to run on at least one day, and every entry must be a real
-- ISO weekday — an empty array would be a shift that never happens, and a
-- stray 0 or 8 would silently never match.
ALTER TABLE work_shift
  ADD CONSTRAINT work_shift_days_valid CHECK (
    array_length(days_of_week, 1) >= 1
    AND days_of_week <@ ARRAY[1,2,3,4,5,6,7]::smallint[]
  );

-- start_time = end_time would be a zero-length shift that also reads as a
-- 24-hour one; reject it rather than guess which was meant.
ALTER TABLE work_shift
  ADD CONSTRAINT work_shift_times_differ CHECK (start_time <> end_time);

COMMENT ON COLUMN work_shift.days_of_week IS
  'ISO weekdays the shift runs on (1=Mon..7=Sun). For an overnight shift this is the day it STARTS.';
COMMENT ON COLUMN work_shift.end_time IS
  'When end_time <= start_time the shift runs past midnight into the following day.';

-- The dated columns are gone: keeping them would leave two sources of truth
-- for when a shift runs, and the next person to read this table would have
-- no way to tell which one the code trusts.
ALTER TABLE work_shift
  DROP COLUMN IF EXISTS starts_at,
  DROP COLUMN IF EXISTS ends_at;

-- ─────────────────────────────────────────────────────────────────────
-- 2. Which occurrence a production belongs to
-- ─────────────────────────────────────────────────────────────────────

ALTER TABLE product_production
  ADD COLUMN IF NOT EXISTS shift_date DATE;

COMMENT ON COLUMN product_production.shift_date IS
  'Date the production''s shift STARTED. With shift_id this identifies one night''s crew, which is what the wage pool is shared across.';

-- Existing links: derive the occurrence from when the work happened. For an
-- overnight shift a production in the small hours belongs to the previous
-- evening, so it takes the day before.
UPDATE product_production pp
   SET shift_date = CASE
         WHEN w.end_time <= w.start_time AND pp.produced_at::time < w.end_time
           THEN (pp.produced_at - INTERVAL '1 day')::date
         ELSE pp.produced_at::date
       END
  FROM work_shift w
 WHERE w.id = pp.shift_id
   AND pp.shift_date IS NULL
   AND pp.produced_at IS NOT NULL;

-- The pool is grouped by these two together, on every labour calculation.
CREATE INDEX IF NOT EXISTS idx_product_production_shift_occurrence
  ON product_production (shift_id, shift_date)
  WHERE shift_id IS NOT NULL;
