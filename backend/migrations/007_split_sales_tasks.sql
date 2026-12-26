-- Splits the overloaded `can_see_sales` task, which currently gates three
-- unrelated things at once: the Sales page itself, the Debtors Report, and
-- the analytical Sales Report dashboard. That made it impossible to grant
-- "make sales" without also handing out visibility into debts and
-- cross-outlet sales analytics.
--
-- can_see_sales is kept, narrowed to just the Sales page (view/use the
-- till alongside can_add_sale). Two new tasks take over the report pages.
--
-- Existing grants are preserved as-is: any role that currently has
-- can_see_sales gets both new tasks too, so nobody loses access they
-- already had. Narrower assignment (e.g. giving a shopkeeper role only
-- can_add_sale + can_see_sales) is left to be done manually afterward.

INSERT INTO tasks (code, display, category) VALUES
  ('can_see_debtors_report', 'Can see debtors report', 'Sales'),
  ('can_see_sales_report', 'Can see sales report', 'Sales')
ON CONFLICT (code) DO NOTHING;

INSERT INTO role_tasks (role_id, task_id)
SELECT rt.role_id, t.id
FROM role_tasks rt
JOIN tasks existing ON existing.id = rt.task_id AND existing.code = 'can_see_sales'
CROSS JOIN tasks t
WHERE t.code IN ('can_see_debtors_report', 'can_see_sales_report')
ON CONFLICT DO NOTHING;
