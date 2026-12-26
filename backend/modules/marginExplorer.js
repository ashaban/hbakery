/**
 * The Cost & Margin report: every costed line, with everything it can be
 * traced to.
 *
 * The costing itself is entirely costingEngine's. This adds the trail around
 * each line — which production, shift and oven made it, which delivery, route
 * and driver brought it, who bought it — so the screen can break the same
 * figures down by any of them and drill until it reaches a single sale.
 *
 * A line is a plain array, in COLUMNS order, because a busy year is tens of
 * thousands of them. Each dimension is one column holding a key, and `names`
 * says what the key means. Filtering and grouping are therefore the same two
 * lines of code for every dimension, here and in the browser.
 *
 * ── Which lines are in a period ──────────────────────────────────────
 *
 *   SOLD    lines sold or given out in the period, whenever they were baked
 *   BAKED   lines from productions baked in the period, whenever they sold.
 *           This is the one that says how a production did in the end.
 */

const { costOfSoldUnits, productionUnitCosts } = require("./costingEngine");
const { labourForProductions } = require("./productionLabour");

class MarginError extends Error {}

const COLUMNS = [
  "id", "day", "month", "batch", "product", "outlet", "shift", "oven", "route",
  "driver", "customer", "quality", "kind", "production", "transfer", "sale",
  "qty", "price", "revenue",
  "ingredients", "production_labour", "baking", "delivery", "selling", "reasons",
];
const AT = Object.fromEntries(COLUMNS.map((c, i) => [c, i]));
const LAYERS = ["ingredients", "production_labour", "baking", "delivery", "selling"];
/** What a report can be grouped or filtered by. `reasons` filters only. */
const DIMENSIONS = {
  batch: "Production", product: "Product", outlet: "Car or shop", day: "Day",
  month: "Month", shift: "Shift", oven: "Oven", route: "Route", driver: "Driver",
  customer: "Customer", quality: "Quality", kind: "Sold or given out",
};
const NOT_RECORDED = {
  batch: "No production recorded", shift: "No shift recorded", oven: "No oven recorded",
  route: "No route recorded", driver: "No driver recorded", customer: "No customer named",
};
const MAX_DAYS = 366;

const num = (v) => Number(v) || 0;
const round = (v) => Math.round(num(v) * 100) / 100;
const orNull = (v) => (v === null || v === undefined ? null : round(v));
const words = (s) => s.charAt(0) + s.slice(1).toLowerCase().replace(/_/g, " ");

function checkPeriod(from, to) {
  const ms = [from, to].map((d) => {
    const t = /^\d{4}-\d{2}-\d{2}$/.test(d || "") ? Date.parse(`${d}T00:00:00Z`) : NaN;
    if (Number.isNaN(t) || new Date(t).toISOString().slice(0, 10) !== d) {
      throw new MarginError("Choose a start and an end date");
    }
    return t;
  });
  if (ms[1] < ms[0]) throw new MarginError("The start date must be before the end date");
  if ((ms[1] - ms[0]) / 86400000 >= MAX_DAYS) throw new MarginError("Choose a period of one year or less");
}

// ── What each line is traced to ──────────────────────────────────────

/** Productions with who, where and how they were made, and what is left. */
async function productionDetails(db, ids) {
  const [{ rows }, costs, labour] = await Promise.all([
    db.query(
      `SELECT pp.id, pp.batch_id, b.batch_code, pp.product_id, p.name AS product_name,
              TO_CHAR(pp.produced_at, 'YYYY-MM-DD HH24:MI') AS produced_at,
              pp.qty_product AS planned,
              COALESCE(pp.good_qty, 0) AS good, COALESCE(pp.damaged_qty, 0) AS damaged,
              COALESCE(pp.reject_qty, 0) AS reject,
              pp.shift_id, w.name AS shift_name, TO_CHAR(pp.shift_date, 'YYYY-MM-DD') AS shift_date,
              pp.oven_id, o.name AS oven_name, o.kind AS oven_kind,
              pp.bake_loads, pp.bake_units_per_load, pp.bake_minutes, pp.bake_litres,
              COALESCE((
                SELECT SUM(CASE WHEN pl.movement_type IN ('IN', 'TRANSFER_IN', 'RETURN', 'QUALITY_CHANGE')
                                THEN pl.quantity ELSE -pl.quantity END)
                  FROM product_ledger pl WHERE pl.production_id = pp.id), 0) AS remaining
         FROM product_production pp
         JOIN product p ON p.id = pp.product_id
         LEFT JOIN production_batch b ON b.id = pp.batch_id
         LEFT JOIN work_shift w ON w.id = pp.shift_id
         LEFT JOIN oven o ON o.id = pp.oven_id
        WHERE pp.id = ANY($1::int[])
        ORDER BY pp.id`,
      [ids]
    ),
    productionUnitCosts(db, ids),
    labourForProductions(db, ids),
  ]);
  return rows.map((r) => {
    const c = costs.get(r.id) || {};
    return {
      ...r,
      planned: num(r.planned),
      good: num(r.good),
      damaged: num(r.damaged),
      reject: num(r.reject),
      made: num(c.output_units),
      remaining: num(r.remaining),
      bake_loads: orNull(r.bake_loads),
      bake_units_per_load: orNull(r.bake_units_per_load),
      bake_minutes: orNull(r.bake_minutes),
      bake_litres: orNull(r.bake_litres),
      ingredients: round(c.ingredient_total),
      production_labour: orNull(c.labour_total),
      baking: orNull(c.bake_total),
      labour: labour.get(r.id) || null,
    };
  });
}

async function transferDetails(db, ids) {
  const { rows } = await db.query(
    `SELECT t.id, TO_CHAR(t.transfer_date, 'YYYY-MM-DD') AS day,
            f.name AS from_outlet, o.name AS to_outlet, o.type AS to_type,
            t.route_id, r.name AS route_name, t.driver_staff_id, s.name AS driver_name,
            (SELECT SUM(quantity) FROM stock_transfer_item WHERE transfer_id = t.id) AS units,
            (SELECT SUM(amount) FROM stock_transfer_cost WHERE transfer_id = t.id) AS cost
       FROM stock_transfer t
       LEFT JOIN outlet f ON f.id = t.from_outlet_id
       LEFT JOIN outlet o ON o.id = t.to_outlet_id
       LEFT JOIN delivery_route r ON r.id = t.route_id
       LEFT JOIN staff s ON s.id = t.driver_staff_id
      WHERE t.id = ANY($1::int[])
      ORDER BY t.transfer_date, t.id`,
    [ids]
  );
  return rows.map((r) => ({ ...r, units: num(r.units), cost: orNull(r.cost) }));
}

const unique = (values) => [...new Set(values)].filter(Boolean);

/** Turns the engine's rows into lines, and collects the names they need. */
async function trace(db, rows, extraProductions = []) {
  const [productions, transfers, sales, outs] = await Promise.all([
    productionDetails(db, unique([...rows.map((r) => r.production_id), ...extraProductions])),
    transferDetails(db, unique(rows.map((r) => r.transfer_id))),
    db.query(
      `SELECT s.id, s.customer_id, c.name AS customer
         FROM sale s JOIN customer c ON c.id = s.customer_id WHERE s.id = ANY($1::int[])`,
      [unique(rows.map((r) => r.sale_id))]
    ),
    db.query(`SELECT id, reason FROM product_out WHERE id = ANY($1::int[])`,
      [unique(rows.map((r) => r.product_out_id))]),
  ]);
  const byId = (list) => new Map(list.map((x) => [x.id, x]));
  const production = byId(productions);
  const transfer = byId(transfers);
  const sale = byId(sales.rows);
  const out = byId(outs.rows);

  const names = Object.fromEntries(Object.keys(DIMENSIONS).map((d) => [d, {}]));
  // Records the name of a key as it is used; 0 stands for "not recorded".
  const key = (dim, id, name) => {
    if (id === null || id === undefined) {
      names[dim][0] = NOT_RECORDED[dim];
      return 0;
    }
    names[dim][id] ??= name;
    return id;
  };
  productions.forEach((p) => {
    key("batch", p.batch_id, p.batch_code);
    key("product", p.product_id, p.product_name);
  });

  const reasons = [];
  const lines = rows.map((r) => {
    const p = production.get(r.production_id) || {};
    const t = transfer.get(r.transfer_id) || {};
    const s = sale.get(r.sale_id) || {};
    const gave = r.kind === "GIVE_OUT" ? out.get(r.product_out_id)?.reason || "OTHER" : null;
    return [
      r.ledger_id, r.date, r.date.slice(0, 7),
      key("batch", p.batch_id, p.batch_code),
      key("product", r.product_id, r.product_name),
      key("outlet", r.outlet_id, r.outlet_name),
      key("shift", p.shift_id, p.shift_name),
      key("oven", p.oven_id, p.oven_name),
      key("route", t.route_id, t.route_name),
      key("driver", t.driver_staff_id, t.driver_name),
      key("customer", s.customer_id, s.customer),
      key("quality", r.quality, words(r.quality)),
      key("kind", gave ? `OUT_${gave}` : "SALE", gave ? `Given out: ${words(gave)}` : "Sold"),
      r.production_id, r.transfer_id, r.sale_id,
      r.quantity, r.unit_price, r.revenue,
      r.cost_ingredients, r.cost_production_labour, r.cost_baking, r.cost_delivery, r.cost_selling,
      r.unavailable_reasons.map((reason) => {
        const at = reasons.indexOf(reason);
        return at === -1 ? reasons.push(reason) - 1 : at;
      }),
    ];
  });
  return { columns: COLUMNS, lines, names, reasons, productions, transfers };
}

// ── The report ───────────────────────────────────────────────────────

/** Everything sold or given out from these productions, to this day. */
async function rowsFromProductions(db, ids) {
  const { rows } = await db.query(
    `SELECT MIN(movement_date)::text AS from, MAX(movement_date)::text AS to
       FROM product_ledger WHERE production_id = ANY($1::int[])`,
    [ids]
  );
  if (!rows[0].from) return [];
  return (await costOfSoldUnits(db, { ...rows[0], production_ids: ids })).rows;
}

async function marginLines(db, { from, to, basis } = {}) {
  checkPeriod(from, to);
  const baked = basis === "baked";
  let ids = [];
  let rows;
  if (baked) {
    const found = await db.query(
      `SELECT id FROM product_production
        WHERE cancelled_at IS NULL AND produced_at >= $1::date AND produced_at < $2::date + 1`,
      [from, to]
    );
    ids = found.rows.map((r) => r.id);
    rows = await rowsFromProductions(db, ids);
  } else {
    rows = (await costOfSoldUnits(db, { from, to })).rows;
  }
  const latest = await db.query(
    `SELECT TO_CHAR(MAX(movement_date), 'YYYY-MM-DD') AS day
       FROM product_ledger WHERE movement_type IN ('SALE', 'OUT')`
  );
  // Productions with nothing sold yet are included when looking at baking.
  return { from, to, basis: baked ? "baked" : "sold", latest: latest.rows[0].day, ...(await trace(db, rows, ids)) };
}

/** One production from its flour to its last loaf. */
async function productionStory(db, batchId) {
  const { rows: found } = await db.query(
    `SELECT pp.id FROM product_production pp WHERE pp.batch_id = $1 AND pp.cancelled_at IS NULL`,
    [batchId]
  );
  if (!found.length) return null;
  const ids = found.map((r) => r.id);

  const [traced, ingredients, staff, moves, stock] = await Promise.all([
    rowsFromProductions(db, ids).then((rows) => trace(db, rows, ids)),
    db.query(
      `SELECT il.production_id, i.name, u.shortname AS unit, i.human_readable_unit, i.conversion_factor,
              SUM(il.quantity) AS quantity, SUM(il.quantity * il.unit_price) AS cost
         FROM item_ledger il
         JOIN item i ON i.id = il.item_id
         LEFT JOIN itemunit u ON u.id = i.unit_id
        WHERE il.type = 'OUT' AND il.production_id = ANY($1::int[])
        GROUP BY il.production_id, i.id, u.shortname`, [ids]),
    db.query(
      `SELECT s.name, MAX(x.role) AS role, COUNT(DISTINCT x.production_id)::int AS products
         FROM product_production_staff x JOIN staff s ON s.id = x.staff_id
        WHERE x.production_id = ANY($1::int[]) GROUP BY s.id ORDER BY s.name`, [ids]),
    db.query(
      `SELECT transfer_id, SUM(quantity) AS units FROM product_ledger
        WHERE movement_type = 'TRANSFER_IN' AND production_id = ANY($1::int[]) AND transfer_id IS NOT NULL
        GROUP BY 1`, [ids]),
    db.query(
      `SELECT pl.outlet_id, o.name AS outlet, pl.product_id,
              SUM(CASE WHEN pl.movement_type IN ('IN', 'TRANSFER_IN', 'RETURN', 'QUALITY_CHANGE')
                       THEN pl.quantity ELSE -pl.quantity END) AS units
         FROM product_ledger pl JOIN outlet o ON o.id = pl.outlet_id
        WHERE pl.production_id = ANY($1::int[])
        GROUP BY 1, 2, 3`, [ids]),
  ]);

  const carried = new Map(moves.rows.map((r) => [r.transfer_id, num(r.units)]));
  const journeys = await transferDetails(db, [...carried.keys()]);
  return {
    batch_id: Number(batchId),
    batch_code: traced.productions[0].batch_code,
    ...traced,
    ingredients: ingredients.rows.map((r) => {
      const human = r.human_readable_unit && num(r.conversion_factor) > 0;
      return {
        production_id: r.production_id,
        name: r.name,
        quantity: num(r.quantity) * (human ? num(r.conversion_factor) : 1),
        unit: human ? r.human_readable_unit : r.unit || "",
        cost: round(r.cost),
      };
    }),
    staff: staff.rows,
    journeys: journeys.map((t) => ({ ...t, carried: carried.get(t.id) })),
    stock: stock.rows.map((r) => ({ ...r, units: num(r.units) })).filter((r) => r.units !== 0),
  };
}

// ── Adding lines up ──────────────────────────────────────────────────

/** Keeps the lines matching every filter, e.g. { outlet: 3, reasons: 0 }. */
function filterLines(lines, filters = {}) {
  const wanted = Object.entries(filters);
  return lines.filter((l) =>
    wanted.every(([dim, value]) =>
      dim === "reasons" ? l[AT.reasons].includes(Number(value)) : String(l[AT[dim]]) === String(value)));
}

/**
 * Adds lines up under marginReport's rule: costs count every line that has
 * them, a margin counts only lines with all five.
 */
function sumLines(lines) {
  const t = { units: 0, revenue: 0, lines: lines.length, full: 0, full_revenue: 0, full_cost: 0, cost: 0 };
  LAYERS.forEach((l) => (t[l] = null));
  for (const line of lines) {
    let cost = 0;
    for (const l of LAYERS) {
      const v = line[AT[l]];
      if (v === null) continue;
      t[l] = (t[l] || 0) + v;
      cost += v;
    }
    t.units += line[AT.qty];
    t.revenue += line[AT.revenue];
    t.cost += cost;
    if (!line[AT.reasons].length) {
      t.full += 1;
      t.full_revenue += line[AT.revenue];
      t.full_cost += cost;
    }
  }
  for (const k of [...LAYERS, "revenue", "cost", "full_revenue", "full_cost"]) t[k] = orNull(t[k]);
  t.margin = t.full ? round(t.full_revenue - t.full_cost) : null;
  t.margin_pct = t.full && t.full_revenue ? round((t.margin / t.full_revenue) * 100) : null;
  t.cost_per_unit = t.units ? round(t.cost / t.units) : null;
  return t;
}

function groupLines(lines, dim) {
  const groups = new Map();
  for (const l of lines) {
    const k = l[AT[dim]];
    if (!groups.has(k)) groups.set(k, []);
    groups.get(k).push(l);
  }
  return [...groups].map(([k, own]) => ({ key: k, ...sumLines(own) }));
}

module.exports = {
  marginLines, productionStory, filterLines, groupLines, sumLines,
  MarginError, AT, LAYERS, DIMENSIONS,
};
