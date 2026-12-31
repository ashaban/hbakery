/**
 * The main dashboard at /Home.
 *
 * Sales come back as a small day × outlet × product table rather than as
 * finished totals. The screen lets a manager click a day, an outlet or a
 * product and have every sales figure follow, and doing that sum in the
 * browser makes it instant instead of a request per click.
 *
 * ── How the money is worked out ──────────────────────────────────────
 *
 *   SALES        posted sales at the price sold
 *   COLLECTED    payments taken with sales, plus old debts paid back
 *   INGREDIENTS  the lots each production drew down, at purchase price
 *   EXPENSES     recorded expenditure. One covering several days (a month of
 *                electricity) is spread evenly over them; charged to a single
 *                day it would make that day look like a disaster.
 *   PROFIT       sales − ingredients − expenses that affect margin. Owner
 *                drawings and the like are marked "No" on their cost type, so
 *                they are returned but left out of the profit.
 *
 * That profit is the "recorded expenses" view. The default view is the margin
 * from costingEngine, which charges each sold unit its own ingredients,
 * labour, baking, delivery and selling. The two describe the same money from
 * opposite directions (oven diesel is an expense AND a baking cost), so they
 * are returned side by side and must never be added together. Only expenses
 * whose type is an overhead (in_unit_cost is false) may come off the margin.
 *
 * Dates travel as 'YYYY-MM-DD' strings throughout, so no timezone can move a
 * sale into the next day.
 */

const { costOfSoldUnits } = require("./costingEngine");

class DashboardError extends Error {}

const DAY_MS = 86400000;
const MAX_DAYS = 366;
// Ingredient use is averaged over this many days to say how long stock lasts.
const USAGE_DAYS = 30;
const LOW_STOCK_DAYS = 7;
const CRITICAL_STOCK_DAYS = 3;
const OLD_DEBT_DAYS = 14;
// The forecast learns from this many days up to the newest sale.
const FORECAST_DAYS = 56;
// How far either side of a sale to look for the price a product usually had.
const USUAL_PRICE_DAYS = 7;
// How far back the calendar of missing records goes.
const RECORD_DAYS = 730;

const num = (v) => Number(v) || 0;
const plural = (n, word) => `${n} ${word}${Number(n) === 1 ? "" : "s"}`;
const round = (v) => Math.round(num(v) * 100) / 100;

function parseDay(value, label) {
  const ms = /^\d{4}-\d{2}-\d{2}$/.test(value || "")
    ? Date.parse(`${value}T00:00:00Z`)
    : NaN;
  if (Number.isNaN(ms) || isoDay(ms) !== value) {
    throw new DashboardError(`${label} must be a date such as 2026-08-31`);
  }
  return ms;
}

const isoDay = (ms) => new Date(ms).toISOString().slice(0, 10);

/** Posted sales with what was paid and what was put on a named customer. */
const SALE_BALANCE = `
  SELECT s.id, s.sale_date, s.outlet_id,
         COALESCE((SELECT SUM(quantity * unit_price) FROM sale_item WHERE sale_id = s.id), 0)
         - COALESCE((SELECT SUM(amount) FROM sale_payment WHERE sale_id = s.id), 0)
         - COALESCE((SELECT SUM(amount) FROM sale_customer_debt WHERE sale_id = s.id), 0)
           AS unexplained
    FROM sale s
   WHERE s.status = 'POSTED'`;

const COLLECTED = `
  SELECT sp.payment_date AS day, s.outlet_id, sp.amount
    FROM sale_payment sp
    JOIN sale s ON s.id = sp.sale_id
   WHERE s.status = 'POSTED' AND sp.payment_date BETWEEN $1::date AND $2::date
   UNION ALL
  SELECT p.payment_date, s.outlet_id, p.amount
    FROM customer_debt_payment p
    JOIN sale_customer_debt d ON d.id = p.debt_id
    JOIN sale s ON s.id = d.sale_id
   WHERE p.payment_date BETWEEN $1::date AND $2::date`;

/** Each expenditure split evenly over the days it covers. */
const EXPENSE_DAYS = `
  SELECT g.day::date AS day, e.type_id,
         e.amount / (e.end_date - e.start_date + 1) AS amount,
         e.end_date > e.start_date AS shared
    FROM expenditure e
   CROSS JOIN LATERAL generate_series(
           GREATEST(e.start_date, $1::date),
           LEAST(e.end_date, $2::date),
           INTERVAL '1 day') AS g(day)
   WHERE e.start_date <= $2::date AND e.end_date >= $1::date`;

/**
 * Monthly overheads with nothing entered for a month the period touches. Only
 * types used in the three months before it, so a bill that stopped goes quiet.
 */
const MISSING_BILLS = `
  SELECT t.id AS type_id, TO_CHAR(m, 'YYYY-MM') AS month
    FROM cost_type t
   CROSS JOIN generate_series(date_trunc('month', $1::date),
                              LEAST($2::date, CURRENT_DATE), INTERVAL '1 month') AS m
   WHERE t.covers = 'MONTH' AND t.affects_margin <> 'No' AND NOT t.in_unit_cost
     AND EXISTS (SELECT 1 FROM expenditure e
                  WHERE e.type_id = t.id AND e.start_date < m
                    AND e.end_date >= m - INTERVAL '3 months')
     AND NOT EXISTS (SELECT 1 FROM expenditure e
                      WHERE e.type_id = t.id AND e.end_date >= m
                        AND e.start_date < m + INTERVAL '1 month')
   ORDER BY m, t.name`;

/**
 * Good bread sold for less than its usual price at the time.
 *
 * Past list prices are not kept, and today's list price would make every sale
 * before a price rise look like a discount. So the usual price is the one most
 * sale lines had in the days up to the sale, or in the days after it, whichever
 * is lower: around a price change neither the old nor the new price is flagged.
 */
const BELOW_USUAL = `
  WITH line AS (
    SELECT s.sale_date AS day, s.outlet_id, si.product_id,
           si.quantity AS qty, si.unit_price AS price
      FROM sale s JOIN sale_item si ON si.sale_id = s.id
     WHERE s.status = 'POSTED' AND si.quality = 'GOOD'
       AND s.sale_date BETWEEN $1::date - ${USUAL_PRICE_DAYS} AND $2::date + ${USUAL_PRICE_DAYS}
  ), usual AS (
    SELECT k.product_id, k.day, LEAST(
             (SELECT MODE() WITHIN GROUP (ORDER BY price DESC) FROM line l
               WHERE l.product_id = k.product_id AND l.day BETWEEN k.day - ${USUAL_PRICE_DAYS} AND k.day),
             (SELECT MODE() WITHIN GROUP (ORDER BY price DESC) FROM line l
               WHERE l.product_id = k.product_id AND l.day BETWEEN k.day AND k.day + ${USUAL_PRICE_DAYS})
           ) AS price
      FROM (SELECT DISTINCT product_id, day FROM line WHERE day BETWEEN $1::date AND $2::date) k
  )
  SELECT (l.day - $1::date) AS d, l.outlet_id, l.product_id, l.qty, l.price, u.price AS usual
    FROM line l JOIN usual u USING (product_id, day)
   WHERE l.price < u.price
   ORDER BY (u.price - l.price) * l.qty DESC`;

/**
 * Every day with something recorded: how many sales and how many products
 * baked, and which cars and shops were sent bread but have no sale that day or
 * the next.
 */
const RECORDS = `
  WITH sold AS (
    SELECT sale_date AS day, COUNT(*)::int AS n FROM sale WHERE status = 'POSTED' GROUP BY 1
  ), baked AS (
    SELECT produced_at::date AS day, COUNT(*)::int AS n FROM product_production
     WHERE cancelled_at IS NULL AND produced_at IS NOT NULL GROUP BY 1
  ), unsold AS (
    SELECT t.transfer_date::date AS day, ARRAY_AGG(DISTINCT o.name::text ORDER BY o.name::text) AS names
      FROM stock_transfer t JOIN outlet o ON o.id = t.to_outlet_id
     WHERE o.type IN ('CAR', 'SHOP')
       AND NOT EXISTS (SELECT 1 FROM sale s
                        WHERE s.status = 'POSTED' AND s.outlet_id = o.id
                          AND s.sale_date BETWEEN t.transfer_date::date AND t.transfer_date::date + 1)
     GROUP BY 1
  )
  SELECT TO_CHAR(day, 'YYYY-MM-DD') AS day, COALESCE(sold.n, 0) AS sales,
         COALESCE(baked.n, 0) AS baked, COALESCE(unsold.names, '{}') AS unsold
    FROM sold FULL JOIN baked USING (day) FULL JOIN unsold USING (day)
   WHERE day <= CURRENT_DATE AND day > CURRENT_DATE - ${RECORD_DAYS}
   ORDER BY day`;

/** The weeks up to the newest sale, whatever period is on screen. */
const RECENT_SALES = `
  WITH newest AS (
    SELECT MAX(sale_date) AS day FROM sale WHERE status = 'POSTED' AND sale_date <= CURRENT_DATE
  )
  SELECT (newest.day - s.sale_date) AS ago, TO_CHAR(newest.day, 'YYYY-MM-DD') AS newest,
         s.outlet_id, si.product_id, SUM(si.quantity) AS qty, SUM(si.quantity * si.unit_price) AS amount
    FROM newest
    JOIN sale s ON s.sale_date > newest.day - ${FORECAST_DAYS + 1} AND s.sale_date <= newest.day
    JOIN sale_item si ON si.sale_id = s.id
   WHERE s.status = 'POSTED'
   GROUP BY 1, 2, 3, 4`;

const PRODUCED = `
  SELECT pp.produced_at::date AS day, pp.product_id,
         SUM(pp.qty_product) AS planned,
         SUM(COALESCE(pp.good_qty, 0)) AS good,
         SUM(COALESCE(pp.damaged_qty, 0)) AS damaged,
         SUM(COALESCE(pp.reject_qty, 0)) AS reject,
         COALESCE(SUM((SELECT SUM(il.quantity * il.unit_price)
                         FROM item_ledger il
                        WHERE il.production_id = pp.id AND il.type = 'OUT')), 0) AS ingredients
    FROM product_production pp
   WHERE pp.cancelled_at IS NULL
     AND pp.produced_at >= $1::date AND pp.produced_at < $2::date + 1
   GROUP BY 1, 2`;

const COST_LAYERS = [
  "cost_ingredients", "cost_production_labour", "cost_baking", "cost_delivery", "cost_selling",
];

/**
 * The costing engine's lines, added up per day, outlet, product and kind.
 *
 * Follows marginReport's rule: only a line with all five costs has a margin.
 * Known costs are kept per layer with the lines and units they came from, so
 * the screen can say "not known" instead of showing a zero.
 */
async function costing(db, from, to) {
  const { rows } = await costOfSoldUnits(db, { from, to });
  const start = Date.parse(`${from}T00:00:00Z`);
  const groups = new Map();
  const reasons = [];
  const missing = new Map();
  const zeros = () => COST_LAYERS.map(() => 0);

  for (const r of rows) {
    const day = Math.round((Date.parse(`${r.date}T00:00:00Z`) - start) / DAY_MS);
    const place = `${day}|${r.outlet_id}|${r.product_id}`;
    const key = `${place}|${r.kind}`;
    if (!groups.has(key)) {
      groups.set(key, {
        day, outlet: r.outlet_id, product: r.product_id, give_out: r.kind === "GIVE_OUT",
        lines: 0, units: 0, revenue: 0,
        full_lines: 0, full_revenue: 0, full_layers: zeros(),
        layers: zeros(), layer_lines: zeros(), layer_units: zeros(),
      });
    }
    const g = groups.get(key);
    g.lines += 1;
    g.units += r.quantity;
    g.revenue += r.revenue;
    if (r.complete) {
      g.full_lines += 1;
      g.full_revenue += r.revenue;
    }
    COST_LAYERS.forEach((layer, i) => {
      if (r[layer] === null) return;
      g.layers[i] += r[layer];
      g.layer_lines[i] += 1;
      g.layer_units[i] += r.quantity;
      if (r.complete) g.full_layers[i] += r[layer];
    });
    for (const reason of r.unavailable_reasons) {
      let at = reasons.indexOf(reason);
      if (at === -1) at = reasons.push(reason) - 1;
      const k = `${place}|${at}`;
      missing.set(k, (missing.get(k) || 0) + 1);
    }
  }
  for (const g of groups.values()) {
    g.revenue = round(g.revenue);
    g.full_revenue = round(g.full_revenue);
    g.layers = g.layers.map(round);
    g.full_layers = g.full_layers.map(round);
  }
  return {
    rows: [...groups.values()],
    reasons,
    // [day, outlet, product, reason, lines]
    missing: [...missing].map(([k, n]) => [...k.split("|").map(Number), n]),
  };
}

/** The money and output for the stretch just before the one on screen. */
async function previousPeriod(db, from, to) {
  const range = [from, to];
  const [sales, collected, expenses, produced, saleDays, costed] = await Promise.all([
    db.query(
      `SELECT s.outlet_id, si.product_id,
              SUM(si.quantity) AS qty, SUM(si.quantity * si.unit_price) AS amount
         FROM sale s JOIN sale_item si ON si.sale_id = s.id
        WHERE s.status = 'POSTED' AND s.sale_date BETWEEN $1::date AND $2::date
        GROUP BY 1, 2`, range),
    db.query(`SELECT outlet_id, SUM(amount) AS amount FROM (${COLLECTED}) c GROUP BY 1`, range),
    db.query(
      `SELECT COALESCE(SUM(x.amount), 0) AS amount
         FROM (${EXPENSE_DAYS}) x JOIN cost_type t ON t.id = x.type_id
        WHERE t.affects_margin <> 'No'`, range),
    db.query(
      `SELECT product_id, SUM(good + damaged + reject) AS made, SUM(ingredients) AS ingredients
         FROM (${PRODUCED}) p GROUP BY 1`, range),
    db.query(
      `SELECT COUNT(DISTINCT sale_date)::int AS n FROM sale
        WHERE status = 'POSTED' AND sale_date BETWEEN $1::date AND $2::date`, range),
    costing(db, from, to),
  ]);
  return {
    from,
    to,
    // Lets the screen refuse a comparison with a stretch nobody typed in.
    sale_days: saleDays.rows[0].n,
    sales: sales.rows.map((r) => [r.outlet_id, r.product_id, num(r.qty), round(r.amount)]),
    collected: collected.rows.map((r) => [r.outlet_id, round(r.amount)]),
    expenses: round(expenses.rows[0].amount),
    produced: produced.rows.map((r) => [r.product_id, num(r.made), round(r.ingredients)]),
    costing: costed.rows,
  };
}

/** Ingredient balances, with how many days they last at the recent pace. */
async function ingredientStock(db, from, to) {
  const { rows } = await db.query(
    // The balance comes from the ledger: itempurchase.remaining_qty is not
    // drawn down by production, so it always reads as if nothing was used.
    `WITH last_use AS (
       SELECT LEAST(MAX(movement_date)::date, CURRENT_DATE) AS day
         FROM item_ledger WHERE type = 'OUT'
     )
     SELECT i.id, i.name, u.shortname AS unit, i.human_readable_unit, i.conversion_factor,
            COALESCE(SUM(CASE WHEN l.type = 'IN' THEN l.quantity ELSE -l.quantity END), 0) AS balance,
            COALESCE(SUM(l.quantity) FILTER (
              WHERE l.type = 'OUT' AND l.movement_date::date > last_use.day - ${USAGE_DAYS}
                AND l.movement_date::date <= last_use.day), 0) / ${USAGE_DAYS}.0 AS per_day,
            COALESCE(SUM(l.quantity) FILTER (
              WHERE l.type = 'OUT' AND l.movement_date::date BETWEEN $1::date AND $2::date), 0) AS used,
            COALESCE(SUM(l.quantity * l.unit_price) FILTER (
              WHERE l.type = 'OUT' AND l.movement_date::date BETWEEN $1::date AND $2::date), 0) AS used_cost,
            COALESCE(SUM(l.quantity * l.unit_price) FILTER (
              WHERE l.type = 'IN' AND l.movement_date::date BETWEEN $1::date AND $2::date), 0) AS bought_cost
       FROM item i
      CROSS JOIN last_use
       LEFT JOIN itemunit u ON u.id = i.unit_id
       LEFT JOIN item_ledger l ON l.item_id = i.id
      GROUP BY i.id, u.shortname
      ORDER BY i.name`,
    [from, to]
  );
  return rows.map((r) => {
    const balance = num(r.balance);
    const perDay = num(r.per_day);
    // Buying units (bags, boxes) read better than 4,016,000 grams.
    const human = !!r.human_readable_unit && num(r.conversion_factor) > 0;
    const factor = human ? num(r.conversion_factor) : 1;
    return {
      id: r.id,
      name: r.name,
      unit: human ? r.human_readable_unit : r.unit || "",
      balance: round(balance * factor),
      per_day: round(perDay * factor),
      used: round(num(r.used) * factor),
      used_cost: round(r.used_cost),
      bought_cost: round(r.bought_cost),
      // Null, not infinity: nothing used lately says nothing about how long
      // the stock lasts.
      days_left: perDay > 0 ? Math.max(0, Math.round((balance / perDay) * 10) / 10) : null,
    };
  });
}

/** What the manager should act on, worst first. */
function buildAttention({ ingredients, overdue, quietOutlets, oldDebt, unexplained, negative }) {
  const list = [];
  const add = (level, kind, title, detail, route) =>
    list.push({ level, kind, title, detail, route });

  for (const i of ingredients) {
    if (i.days_left === null || i.days_left > LOW_STOCK_DAYS) continue;
    const critical = i.days_left <= CRITICAL_STOCK_DAYS;
    add(
      critical ? "critical" : "warning",
      "ingredient",
      i.balance <= 0 ? `${i.name} is finished` : `${i.name} is running low`,
      i.balance <= 0
        ? "The records show none left in stock"
        : `About ${plural(Math.max(1, Math.round(i.days_left)), "day")} left: ${i.balance.toLocaleString("en-US")} ${i.unit}`,
      "/Purchases"
    );
  }
  for (const b of overdue) {
    add("critical", "production", `${b.batch_code} has no actual output`,
      `Planned for ${b.planned}, ${plural(b.products, "product")} still not recorded`, "/Productions");
  }
  if (num(negative.n)) {
    add("critical", "stock", `${plural(negative.n, "product balance")} below zero`,
      "More went out than came in, so a transfer or production is missing", "/TransferIntegrityCheck");
  }
  for (const o of quietOutlets) {
    add("warning", "outlet", `${o.name} has no recent sales`,
      `Last sale recorded was ${o.last_sale}`, "/Sales");
  }
  if (num(unexplained.amount) > 0) {
    add("warning", "money", "Unpaid sales with no customer named",
      `${plural(unexplained.n, "sale")} in this period short by TSh ${num(unexplained.amount).toLocaleString("en-US")}`,
      "/Sales");
  }
  if (num(oldDebt.amount) > 0) {
    add("warning", "debt", `Debts older than ${OLD_DEBT_DAYS} days`,
      `${plural(oldDebt.customers, "customer")}, TSh ${num(oldDebt.amount).toLocaleString("en-US")} in total`,
      "/DebtorsReport");
  }
  return list.sort((a, b) => (a.level === b.level ? 0 : a.level === "critical" ? -1 : 1));
}

async function mainDashboard(db, { from, to } = {}) {
  const start = parseDay(from, "from");
  const end = parseDay(to, "to");
  const length = Math.round((end - start) / DAY_MS) + 1;
  if (length < 1) throw new DashboardError("The start date must be before the end date");
  if (length > MAX_DAYS) throw new DashboardError("Choose a period of one year or less");

  const range = [from, to];
  const dayIndex = `(day - $1::date)`;
  const all = (sql, params = []) => db.query(sql, params).then((r) => r.rows);
  const one = (sql, params) => all(sql, params).then((rows) => rows[0]);

  const [
    products, outlets, costTypes, sales, collected, credit, expenses, produced,
    reasons, giveOuts, ingredients, stock, debtors, oldDebt, owed, unexplained,
    negative, overdue, quietOutlets, planned, shifts, latest, previous, costed,
    missingBills, belowUsual, records, recentSales,
  ] = await Promise.all([
    all(`SELECT id, name, unit, price FROM product ORDER BY name`),
    all(`SELECT id, name, type, is_active FROM outlet ORDER BY name`),
    all(`SELECT id, name, category, affects_margin <> 'No' AS in_profit, in_unit_cost
           FROM cost_type`),
    all(
      `SELECT (s.sale_date - $1::date) AS d, s.outlet_id, si.product_id,
              SUM(si.quantity) AS qty, SUM(si.quantity * si.unit_price) AS amount
         FROM sale s JOIN sale_item si ON si.sale_id = s.id
        WHERE s.status = 'POSTED' AND s.sale_date BETWEEN $1::date AND $2::date
        GROUP BY 1, 2, 3 ORDER BY 1`, range),
    all(`SELECT ${dayIndex} AS d, outlet_id, SUM(amount) AS amount
           FROM (${COLLECTED}) c GROUP BY 1, 2`, range),
    all(
      `SELECT (s.sale_date - $1::date) AS d, s.outlet_id, SUM(c.amount) AS amount
         FROM sale_customer_debt c JOIN sale s ON s.id = c.sale_id
        WHERE s.status = 'POSTED' AND s.sale_date BETWEEN $1::date AND $2::date
        GROUP BY 1, 2`, range),
    all(`SELECT ${dayIndex} AS d, type_id, SUM(amount) AS amount,
                COALESCE(SUM(amount) FILTER (WHERE shared), 0) AS shared
           FROM (${EXPENSE_DAYS}) x GROUP BY 1, 2`, range),
    all(`SELECT ${dayIndex} AS d, p.* FROM (${PRODUCED}) p`, range),
    all(
      `SELECT r.name, COUNT(*)::int AS n
         FROM product_production_discrepancy x
         JOIN discrepancy_reason r ON r.id = x.reason_id
         JOIN product_production pp ON pp.id = x.production_id
        WHERE pp.produced_at >= $1::date AND pp.produced_at < $2::date + 1
        GROUP BY 1 ORDER BY 2 DESC`, range),
    all(
      `SELECT o.reason, SUM(i.quantity) AS qty, SUM(i.quantity * p.price) AS value
         FROM product_out o
         JOIN product_out_item i ON i.out_id = o.id
         JOIN product p ON p.id = i.product_id
        WHERE o.status = 'POSTED' AND o.out_date BETWEEN $1::date AND $2::date
        GROUP BY 1 ORDER BY 3 DESC`, range),
    ingredientStock(db, from, to),
    all(
      `SELECT outlet_id, product_id, SUM(CASE
                WHEN movement_type IN ('IN', 'TRANSFER_IN', 'RETURN', 'QUALITY_CHANGE') THEN quantity
                ELSE -quantity END) AS qty
         FROM product_ledger WHERE quality = 'GOOD'
        GROUP BY 1, 2`),
    all(
      `SELECT customer_id AS id, name, SUM(balance) AS balance, COUNT(*)::int AS debts,
              CURRENT_DATE - MIN(sale_date) AS oldest_days
         FROM (
           SELECT d.customer_id, c.name, s.sale_date,
                  d.amount - COALESCE((SELECT SUM(amount) FROM customer_debt_payment
                                        WHERE debt_id = d.id), 0) AS balance
             FROM sale_customer_debt d
             JOIN customer c ON c.id = d.customer_id
             JOIN sale s ON s.id = d.sale_id
         ) x WHERE balance > 0
        GROUP BY 1, 2 ORDER BY 3 DESC`),
    one(
      `SELECT COALESCE(SUM(balance), 0) AS amount, COUNT(DISTINCT customer_id)::int AS customers
         FROM (
           SELECT d.customer_id,
                  d.amount - COALESCE((SELECT SUM(amount) FROM customer_debt_payment
                                        WHERE debt_id = d.id), 0) AS balance
             FROM sale_customer_debt d JOIN sale s ON s.id = d.sale_id
            WHERE s.sale_date < CURRENT_DATE - ${OLD_DEBT_DAYS}
         ) x WHERE balance > 0`),
    one(
      `SELECT (SELECT COALESCE(SUM(amount), 0) FROM loan)
              - (SELECT COALESCE(SUM(amount), 0) FROM loan_repayment) AS loans,
              (SELECT COALESCE(SUM(amount), 0) FROM payable)
              - (SELECT COALESCE(SUM(amount), 0) FROM payable_payment) AS payables`),
    one(
      `SELECT COUNT(*)::int AS n, COALESCE(SUM(unexplained), 0) AS amount
         FROM (${SALE_BALANCE}) b
        WHERE unexplained >= 1 AND sale_date BETWEEN $1::date AND $2::date`, range),
    one(
      `SELECT COUNT(*)::int AS n FROM (
         SELECT 1 FROM product_ledger
          GROUP BY outlet_id, product_id, quality
         HAVING SUM(CASE
                  WHEN movement_type IN ('IN', 'TRANSFER_IN', 'RETURN', 'QUALITY_CHANGE') THEN quantity
                  ELSE -quantity END) < 0) x`),
    all(
      `SELECT b.batch_code, COUNT(*)::int AS products,
              TO_CHAR(MIN(pp.planned_at), 'DD Mon YYYY') AS planned
         FROM product_production pp JOIN production_batch b ON b.id = pp.batch_id
        WHERE pp.produced_at IS NULL AND pp.cancelled_at IS NULL
          AND pp.planned_at < NOW() - INTERVAL '1 day'
        GROUP BY b.id ORDER BY MIN(pp.planned_at) LIMIT 5`),
    // Judged against the newest sale on record, not today, so a day nobody
    // has typed in yet does not flag every outlet at once.
    all(
      `WITH per AS (
         SELECT outlet_id, MAX(sale_date) AS last FROM sale WHERE status = 'POSTED' GROUP BY 1
       ), newest AS (SELECT MAX(last) AS day FROM per)
       SELECT o.name, TO_CHAR(per.last, 'DD Mon YYYY') AS last_sale
         FROM per JOIN outlet o ON o.id = per.outlet_id CROSS JOIN newest
        WHERE o.is_active AND per.last < newest.day - 3 AND per.last >= newest.day - 45
        ORDER BY per.last`),
    all(
      `SELECT b.batch_code, TO_CHAR(MIN(pp.planned_at), 'YYYY-MM-DD HH24:MI') AS at,
              COUNT(*)::int AS products, SUM(pp.qty_product) AS units
         FROM product_production pp JOIN production_batch b ON b.id = pp.batch_id
        WHERE pp.produced_at IS NULL AND pp.cancelled_at IS NULL
          AND pp.planned_at >= NOW() - INTERVAL '1 day'
        GROUP BY b.id ORDER BY MIN(pp.planned_at) LIMIT 5`),
    all(
      `SELECT w.name, TO_CHAR(w.start_time, 'HH24:MI') AS starts, TO_CHAR(w.end_time, 'HH24:MI') AS ends,
              (SELECT COUNT(*)::int FROM work_shift_member WHERE shift_id = w.id) AS people
         FROM work_shift w
        WHERE EXTRACT(ISODOW FROM CURRENT_DATE)::int = ANY(w.days_of_week)
        ORDER BY w.start_time`),
    one(
      `SELECT TO_CHAR(CURRENT_DATE, 'YYYY-MM-DD') AS today,
              (SELECT TO_CHAR(MAX(sale_date), 'YYYY-MM-DD') FROM sale WHERE status = 'POSTED') AS sale`),
    previousPeriod(db, isoDay(start - length * DAY_MS), isoDay(start - DAY_MS)),
    costing(db, from, to),
    all(MISSING_BILLS, range),
    all(BELOW_USUAL, range),
    all(RECORDS),
    all(RECENT_SALES),
  ]);

  return {
    from,
    to,
    today: latest.today,
    latest_sale: latest.sale,
    days: Array.from({ length }, (_, i) => isoDay(start + i * DAY_MS)),
    products: products.map((p) => ({ ...p, price: num(p.price) })),
    outlets,
    cost_types: costTypes,
    sales: sales.map((r) => [r.d, r.outlet_id, r.product_id, num(r.qty), round(r.amount)]),
    collected: collected.map((r) => [r.d, r.outlet_id, round(r.amount)]),
    credit: credit.map((r) => [r.d, r.outlet_id, round(r.amount)]),
    // [day, type, amount, how much of it is a share of a longer cost]
    expenses: expenses.map((r) => [r.d, r.type_id, round(r.amount), round(r.shared)]),
    missing_bills: missingBills,
    // [day, outlet, product, qty, price sold at, usual price], biggest first
    below_usual: belowUsual.map((r) => [
      r.d, r.outlet_id, r.product_id, num(r.qty), num(r.price), num(r.usual),
    ]),
    records: records.map((r) => [r.day, r.sales, r.baked, r.unsold]),
    recent: {
      newest: recentSales[0]?.newest || null,
      // [days before the newest, outlet, product, qty, amount]
      sales: recentSales.map((r) => [r.ago, r.outlet_id, r.product_id, num(r.qty), round(r.amount)]),
    },
    production: produced.map((r) => [
      r.d, r.product_id, num(r.planned), num(r.good), num(r.damaged), num(r.reject), round(r.ingredients),
    ]),
    costing: costed,
    previous,
    reasons,
    give_outs: giveOuts.map((r) => ({ reason: r.reason, qty: num(r.qty), value: round(r.value) })),
    ingredients,
    stock: stock.map((r) => [r.outlet_id, r.product_id, num(r.qty)]).filter((r) => r[2] !== 0),
    debtors: debtors.map((r) => ({ ...r, balance: round(r.balance) })),
    loans_out: round(owed.loans),
    payables: round(owed.payables),
    planned: planned.map((r) => ({ ...r, units: num(r.units) })),
    // Customer orders are off the dashboard. A browser still showing its saved
    // copy of the older screen reads this list, so it stays, empty.
    deliveries: [],
    shifts,
    attention: buildAttention({ ingredients, overdue, quietOutlets, oldDebt, unexplained, negative }),
  };
}

module.exports = { mainDashboard, DashboardError };
