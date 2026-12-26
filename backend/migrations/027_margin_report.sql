-- Permission for the Cost & Margin report.
--
-- Separate from can_see_profit_dashboard: that screen reports money in and
-- money out in the round, while this one attributes cost down to the sold
-- unit and so exposes staff pay rates, supplier prices and route costs
-- together. Not everyone who may see the dashboard should see that.

INSERT INTO tasks (code, display, category)
SELECT 'can_see_cost_and_margin',
       'Can see the cost and margin report',
       'reports'
WHERE NOT EXISTS (SELECT 1 FROM tasks WHERE code = 'can_see_cost_and_margin');

-- Granted to whoever already sees the profit dashboard, so the report is
-- reachable on day one rather than invisible until someone edits a role.
INSERT INTO role_tasks (role_id, task_id)
SELECT DISTINCT rt.role_id,
       (SELECT id FROM tasks WHERE code = 'can_see_cost_and_margin')
FROM role_tasks rt
JOIN tasks t ON t.id = rt.task_id
WHERE t.code = 'can_see_profit_dashboard'
  AND NOT EXISTS (
    SELECT 1 FROM role_tasks x
     WHERE x.role_id = rt.role_id
       AND x.task_id = (SELECT id FROM tasks WHERE code = 'can_see_cost_and_margin')
  );
