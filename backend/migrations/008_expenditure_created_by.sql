-- Lets a user who can only ADD expenditures (not see the company-wide
-- list/summary, for privacy) still see their OWN submissions, so they get
-- confirmation their entry saved instead of re-submitting out of doubt.
-- Requires knowing who created each row, which wasn't tracked before.

ALTER TABLE expenditure
  ADD COLUMN IF NOT EXISTS created_by INTEGER REFERENCES users(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_expenditure_created_by ON expenditure(created_by);
