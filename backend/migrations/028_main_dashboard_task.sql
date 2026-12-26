-- Permission for the main dashboard shown at /Home.
--
-- It puts sales, costs, profit, stock and debts for the whole bakery on one
-- screen, so it is its own task rather than implied by any narrower one.
-- Users without it still land on /Home and get the app launcher instead.

INSERT INTO tasks (code, display, category)
VALUES ('can_see_main_dashboard', 'Can see the main dashboard on the home page', 'reports')
ON CONFLICT (code) DO NOTHING;

-- Admin only by default. Other roles are granted it from the Roles screen.
INSERT INTO role_tasks (role_id, task_id)
SELECT r.id, t.id
FROM roles r
CROSS JOIN tasks t
WHERE r.name = 'admin'
  AND t.code = 'can_see_main_dashboard'
ON CONFLICT DO NOTHING;
