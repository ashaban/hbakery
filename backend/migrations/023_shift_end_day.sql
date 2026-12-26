-- Say explicitly which day a shift ends on, instead of inferring it.
--
-- Until now "ends next day" was deduced from end_time being earlier than
-- start_time. That reads fine for 22:00 → 06:00, but it cannot express a
-- shift longer than a day, and it fails SILENTLY when you try: Monday 22:00
-- to Tuesday 23:00 was stored as end_time 23:00, which — being later than
-- 22:00 — was read back as a one-hour Monday shift. Everything after 23:00
-- fell outside the shift, so those productions lost their labour cost with
-- nothing looking wrong.
--
-- end_day_offset removes the guess: 0 = ends the same day, 1 = the next day,
-- 2 = the day after that. The length of a shift is then arithmetic rather
-- than inference, and shifts beyond 24 hours become expressible.
--
-- The offset is relative to the day the shift STARTS, not an absolute
-- weekday, because days_of_week may list several start days — one pattern
-- can run Monday through Saturday, and "ends Tuesday" would be meaningless
-- for the Friday occurrence.

ALTER TABLE work_shift
  ADD COLUMN IF NOT EXISTS end_day_offset SMALLINT;

-- Existing rows carry the old inference, so it is safe to read it out one
-- last time: an end at or before the start meant it ran into the next day.
UPDATE work_shift
   SET end_day_offset = CASE WHEN end_time <= start_time THEN 1 ELSE 0 END
 WHERE end_day_offset IS NULL;

ALTER TABLE work_shift
  ALTER COLUMN end_day_offset SET NOT NULL,
  ALTER COLUMN end_day_offset SET DEFAULT 0;

-- A week is the sensible ceiling; beyond that it is a roster, not a shift.
ALTER TABLE work_shift
  ADD CONSTRAINT work_shift_end_offset_range
    CHECK (end_day_offset BETWEEN 0 AND 6);

-- A shift ending on its own start day must end after it began. With an
-- offset of 1 or more any end_time is fine, including an earlier one.
ALTER TABLE work_shift
  ADD CONSTRAINT work_shift_same_day_order
    CHECK (end_day_offset > 0 OR end_time > start_time);

COMMENT ON COLUMN work_shift.end_day_offset IS
  'Days after the start day that the shift ends. 0 = same day, 1 = next day. Relative because days_of_week can hold several start days.';

-- Drop the old constraint: start_time = end_time is now perfectly valid
-- whenever the offset is 1 or more — that is simply a 24-hour shift.
ALTER TABLE work_shift
  DROP CONSTRAINT IF EXISTS work_shift_times_differ;
