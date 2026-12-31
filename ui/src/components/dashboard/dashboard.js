/**
 * The sums behind the main dashboard.
 *
 * The server sends sales as [day, outlet, product, qty, amount] rows and this
 * adds them up for whatever is selected, so a click re-totals every panel at
 * once without another request.
 */
import { computed, reactive } from "vue";

export const reducedMotion = () =>
  window.matchMedia("(prefers-reduced-motion: reduce)").matches;

export const full = (n) => Math.round(n).toLocaleString("en-US");

/** 91,746,000 -> 91.7M. Small amounts stay exact. */
export function compact(n) {
  const abs = Math.abs(n);
  if (abs >= 1e9) return `${(n / 1e9).toFixed(2)}B`;
  if (abs >= 1e6) return `${(n / 1e6).toFixed(1)}M`;
  if (abs >= 1e5) return `${Math.round(n / 1e3)}K`;
  return full(n);
}

const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
export const WEEKDAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

const utc = (iso) => new Date(`${iso}T00:00:00Z`);
export const weekday = (iso) => (utc(iso).getUTCDay() + 6) % 7;
export const shiftDay = (iso, by) =>
  new Date(utc(iso).getTime() + by * 86400000).toISOString().slice(0, 10);
export function dayLabel(iso, { withWeekday = false, withYear = false } = {}) {
  const [y, m, d] = iso.split("-").map(Number);
  return `${withWeekday ? `${WEEKDAYS[weekday(iso)]} ` : ""}${d} ${MONTHS[m - 1]}${withYear ? ` ${y}` : ""}`;
}

/** The five costs of a sold unit, in the order the server sends them. */
export const COST_LAYERS = [
  "Ingredients", "Production labour", "Baking", "Delivery", "Selling",
];

/** Adds up what is known; null when nothing is, because unknown is not zero. */
export const sumKnown = (values) => {
  const known = values.filter((v) => v !== null);
  return known.length || !values.length ? known.reduce((t, v) => t + v, 0) : null;
};

/** Adds up costing rows. The margin uses only lines with all five costs. */
export function sumCosting(rows) {
  const t = {
    lines: 0, units: 0, revenue: 0, fullLines: 0, fullRevenue: 0, giveOuts: 0,
    layers: COST_LAYERS.map((name) => ({ name, amount: 0, lines: 0, units: 0, full: 0 })),
  };
  for (const r of rows) {
    t.lines += r.lines;
    t.units += r.units;
    t.revenue += r.revenue;
    t.fullLines += r.full_lines;
    t.fullRevenue += r.full_revenue;
    t.layers.forEach((l, i) => {
      l.amount += r.layers[i];
      l.lines += r.layer_lines[i];
      l.units += r.layer_units[i];
      l.full += r.full_layers[i];
      if (r.give_out) t.giveOuts += r.layers[i];
    });
  }
  t.cost = t.layers.reduce((sum, l) => sum + l.amount, 0);
  t.margin = t.fullLines ? t.fullRevenue - t.layers.reduce((sum, l) => sum + l.full, 0) : null;
  t.marginShare = t.fullLines && t.fullRevenue ? (t.margin / t.fullRevenue) * 100 : null;
  t.fullShare = t.lines ? (t.fullLines / t.lines) * 100 : 0;
  return t;
}

/**
 * What the big chart can show. `follows` says which selections a figure can
 * honestly respond to: a month of electricity belongs to no single outlet, so
 * costs and profit stay whole-bakery whatever is picked.
 */
export const METRICS = [
  { key: "sales", label: "Sales", icon: "mdi-cash-register", money: true, follows: ["outlet", "product"] },
  { key: "collected", label: "Money collected", icon: "mdi-cash-check", money: true, follows: ["outlet"] },
  { key: "ingredients", label: "Ingredients used", icon: "mdi-sack", money: true, follows: ["product"], lowerIsBetter: true },
  { key: "expenses", label: "Running costs", icon: "mdi-receipt-text-outline", money: true, follows: [], lowerIsBetter: true },
  { key: "profit", label: "Profit after expenses", icon: "mdi-trending-up", money: true, follows: [] },
  { key: "baked", label: "Units baked", icon: "mdi-bread-slice-outline", money: false, follows: ["product"] },
];

const metric = (key) => METRICS.find((m) => m.key === key);
/** The figures each view shows. The first view is the default. */
export const VIEWS = {
  costing: [
    { key: "margin", label: "Margin", icon: "mdi-scale-balance", money: true, follows: ["outlet", "product"], costed: true },
    metric("sales"),
    { key: "cost", label: "Cost of bread", icon: "mdi-layers-triple-outline", money: true, follows: ["outlet", "product"], lowerIsBetter: true, costed: true },
    { key: "giveOuts", label: "Given out, at cost", icon: "mdi-gift-outline", money: true, follows: ["outlet", "product"], lowerIsBetter: true, costed: true },
    metric("collected"),
    metric("baked"),
  ],
  expenses: METRICS,
};
const ALL_METRICS = [...METRICS, ...VIEWS.costing.filter((m) => m.costed)];
// Costs from a half-costed period look low, not cheap, so they are compared
// only when nearly every line on both sides has all five.
const COMPARABLE = 95;

export function useDashboard(data) {
  // range is [first, last] day index, or null for the whole period.
  const picked = reactive({ outlet: null, product: null, range: null });

  const inRange = (d) => !picked.range || (d >= picked.range[0] && d <= picked.range[1]);
  const okOutlet = (id) => picked.outlet === null || picked.outlet === id;
  const okProduct = (id) => picked.product === null || picked.product === id;

  const byId = (list) => new Map((list || []).map((x) => [x.id, x]));
  const products = computed(() => byId(data.value?.products));
  const outlets = computed(() => byId(data.value?.outlets));
  const costTypes = computed(() => byId(data.value?.cost_types));

  /** One value per day for every metric, honouring outlet and product. */
  const series = computed(() => {
    const d = data.value;
    if (!d) return null;
    const blank = () => new Array(d.days.length).fill(0);
    const s = Object.fromEntries(ALL_METRICS.map((m) => [m.key, blank()]));
    const allSales = blank();
    const allIngredients = blank();
    for (const [day, outlet, product, , amount] of d.sales) {
      allSales[day] += amount;
      if (okOutlet(outlet) && okProduct(product)) s.sales[day] += amount;
    }
    for (const [day, outlet, amount] of d.collected) if (okOutlet(outlet)) s.collected[day] += amount;
    for (const [day, type, amount] of d.expenses) {
      if (costTypes.value.get(type)?.in_profit) s.expenses[day] += amount;
    }
    for (const [day, product, , good, damaged, reject, cost] of d.production) {
      allIngredients[day] += cost;
      if (!okProduct(product)) continue;
      s.ingredients[day] += cost;
      s.baked[day] += good + damaged + reject;
    }
    s.profit = allSales.map((v, i) => v - allIngredients[i] - s.expenses[i]);
    const byDay = d.days.map(() => []);
    for (const r of d.costing.rows) if (okOutlet(r.outlet) && okProduct(r.product)) byDay[r.day].push(r);
    byDay.forEach((rows, i) => {
      const c = sumCosting(rows);
      s.margin[i] = c.margin;
      s.cost[i] = c.cost;
      s.giveOuts[i] = c.giveOuts;
    });
    return s;
  });

  const totals = computed(() => {
    const out = {};
    for (const m of ALL_METRICS) {
      out[m.key] = sumKnown((series.value?.[m.key] || []).filter((_, i) => inRange(i)));
    }
    return out;
  });

  /**
   * True when the period before has far fewer days of sales entered than this
   * one. "Up 345%" against a mostly blank month is not growth.
   */
  const patchyBefore = computed(() => {
    if (!data.value || picked.range) return false;
    const days = new Set(data.value.sales.map((r) => r[0])).size;
    return data.value.previous.sale_days < days * 0.7;
  });

  const costRows = computed(() =>
    (data.value?.costing.rows || []).filter((r) => inRange(r.day) && okOutlet(r.outlet) && okProduct(r.product)),
  );
  const costs = computed(() => sumCosting(costRows.value));

  /** Costing per outlet or product. The list itself ignores its own filter. */
  const costsBy = (kind) => {
    const groups = new Map();
    for (const r of data.value?.costing.rows || []) {
      if (!inRange(r.day) || !(kind === "outlet" ? okProduct(r.product) : okOutlet(r.outlet))) continue;
      if (!groups.has(r[kind])) groups.set(r[kind], []);
      groups.get(r[kind]).push(r);
    }
    return new Map([...groups].map(([id, rows]) => [id, sumCosting(rows)]));
  };
  const productCosts = computed(() => costsBy("product"));
  const outletCosts = computed(() => costsBy("outlet"));

  /** What each product costs per unit, against the price it really sold at. */
  const unitCosts = computed(() => {
    const groups = new Map();
    for (const r of costRows.value) {
      if (!groups.has(r.product)) groups.set(r.product, []);
      groups.get(r.product).push(r);
    }
    return [...groups].map(([id, rows]) => {
      const sold = sumCosting(rows.filter((r) => !r.give_out));
      return {
        id,
        name: products.value.get(id)?.name,
        price: sold.units ? sold.revenue / sold.units : null,
        layers: sumCosting(rows).layers.map((l) => (l.units ? l.amount / l.units : null)),
        revenue: sold.revenue,
      };
    }).sort((a, b) => b.revenue - a.revenue);
  });

  /** Each known cost per day, one list per layer. */
  const layerDays = computed(() => {
    const out = COST_LAYERS.map(() => new Array(data.value?.days.length || 0).fill(0));
    for (const r of data.value?.costing.rows || []) {
      if (okOutlet(r.outlet) && okProduct(r.product)) r.layers.forEach((v, i) => (out[i][r.day] += v));
    }
    return out;
  });

  /** Why lines are not fully costed, commonest first. */
  const gaps = computed(() => {
    const lines = new Map();
    for (const [d, o, p, reason, n] of data.value?.costing.missing || []) {
      if (inRange(d) && okOutlet(o) && okProduct(p)) lines.set(reason, (lines.get(reason) || 0) + n);
    }
    return [...lines].map(([i, n]) => ({ reason: data.value.costing.reasons[i], lines: n })).sort((a, b) => b.lines - a.lines);
  });

  const comparableCosts = (then) =>
    costs.value.fullShare >= COMPARABLE && then.fullShare >= COMPARABLE
      ? { margin: then.margin, cost: then.cost, giveOuts: then.giveOuts }
      : {};

  /** The same figures for the period before, or a week before a picked day. */
  const before = computed(() => {
    const d = data.value;
    if (!d) return null;
    if (picked.range) {
      const [a, b] = picked.range.map((i) => i - 7);
      if (a < 0) return null;
      const then = sumCosting(d.costing.rows.filter(
        (r) => r.day >= a && r.day <= b && okOutlet(r.outlet) && okProduct(r.product),
      ));
      return {
        ...Object.fromEntries(METRICS.map((m) => [m.key, sumKnown(series.value[m.key].slice(a, b + 1))])),
        ...comparableCosts(then),
      };
    }
    if (patchyBefore.value) return null;
    const p = d.previous;
    const sum = (rows, i, keep = () => true) => rows.reduce((t, r) => (keep(r) ? t + r[i] : t), 0);
    return {
      sales: sum(p.sales, 3, (r) => okOutlet(r[0]) && okProduct(r[1])),
      collected: sum(p.collected, 1, (r) => okOutlet(r[0])),
      ingredients: sum(p.produced, 2, (r) => okProduct(r[0])),
      expenses: p.expenses,
      profit: sum(p.sales, 3) - sum(p.produced, 2) - p.expenses,
      baked: sum(p.produced, 1, (r) => okProduct(r[0])),
      ...comparableCosts(sumCosting(p.costing.filter((r) => okOutlet(r.outlet) && okProduct(r.product)))),
    };
  });

  const unitsSold = computed(() =>
    (data.value?.sales || []).reduce(
      (t, [d, o, p, qty]) => (inRange(d) && okOutlet(o) && okProduct(p) ? t + qty : t), 0),
  );

  /** Products ranked by sales, with what was baked beside what was sold. */
  const productRows = computed(() => {
    const rows = new Map();
    const row = (id) => {
      if (!rows.has(id)) rows.set(id, { id, name: products.value.get(id)?.name, amount: 0, sold: 0, baked: 0, lost: 0 });
      return rows.get(id);
    };
    // Every product in the period gets a row, so none vanish mid-replay.
    for (const [d, o, p, qty, amount] of data.value?.sales || []) {
      const r = row(p);
      if (inRange(d) && okOutlet(o)) { r.amount += amount; r.sold += qty; }
    }
    for (const [d, p, , good, damaged, reject] of data.value?.production || []) {
      const r = row(p);
      if (inRange(d)) { r.baked += good + damaged + reject; r.lost += damaged + reject; }
    }
    return [...rows.values()];
  });

  /** Whole bakery: an outlet sells bread but none of them bakes it. */
  const bakedSold = computed(() => {
    const rows = new Map(productRows.value.map((r) => [r.id, { name: r.name, baked: r.baked, sold: 0 }]));
    for (const [d, , p, qty] of data.value?.sales || []) if (inRange(d)) rows.get(p).sold += qty;
    return [...rows.values()].sort((a, b) => b.baked - a.baked);
  });

  /** Whole-bakery sales and collections per day, whatever is picked. */
  const bakeryDays = computed(() => {
    const zero = () => new Array(data.value?.days.length || 0).fill(0);
    const out = { sales: zero(), collected: zero() };
    for (const [d, , , , amount] of data.value?.sales || []) out.sales[d] += amount;
    for (const [d, , amount] of data.value?.collected || []) out.collected[d] += amount;
    return out;
  });

  /** The best sellers over the whole period, so colours never swap around. */
  const leaders = computed(() => {
    const rank = (column) => {
      const sums = new Map();
      for (const r of data.value?.sales || []) sums.set(r[column], (sums.get(r[column]) || 0) + r[4]);
      return [...sums].sort((a, b) => b[1] - a[1]).map(([id]) => id);
    };
    return { outlet: rank(1), product: rank(2) };
  });

  const outletRows = computed(() => {
    const rows = new Map();
    for (const [d, o, p, qty, amount] of data.value?.sales || []) {
      if (!rows.has(o)) {
        const outlet = outlets.value.get(o);
        rows.set(o, { id: o, name: outlet?.name, type: outlet?.type, amount: 0, sold: 0, credit: 0 });
      }
      if (inRange(d) && okProduct(p)) { rows.get(o).amount += amount; rows.get(o).sold += qty; }
    }
    for (const [d, o, amount] of data.value?.credit || []) {
      if (inRange(d) && rows.has(o)) rows.get(o).credit += amount;
    }
    return [...rows.values()];
  });

  /** Sales down to profit, one step per kind of cost. Whole bakery. */
  const moneySteps = computed(() => {
    const d = data.value;
    if (!d) return null;
    const sales = d.sales.reduce((t, r) => (inRange(r[0]) ? t + r[4] : t), 0);
    const ingredients = d.production.reduce((t, r) => (inRange(r[0]) ? t + r[6] : t), 0);
    const groups = new Map();
    let excluded = 0;
    for (const [day, typeId, amount] of d.expenses) {
      if (!inRange(day)) continue;
      const type = costTypes.value.get(typeId);
      if (!type?.in_profit) { excluded += amount; continue; }
      if (!groups.has(type.category)) groups.set(type.category, new Map());
      const g = groups.get(type.category);
      g.set(type.name, (g.get(type.name) || 0) + amount);
    }
    const label = {
      "Production Cost": "Bakery running costs",
      "Sale Cost": "Delivery and selling",
      "Administrative Cost": "Administration",
      "Other Cost": "Other costs",
    };
    const costs = [
      { key: "ingredients", label: "Ingredients used", amount: ingredients, parts: [] },
      ...[...groups].map(([key, parts]) => ({
        key,
        label: label[key] || key,
        amount: [...parts.values()].reduce((t, v) => t + v, 0),
        parts: [...parts].map(([name, amount]) => ({ name, amount })).sort((a, b) => b.amount - a.amount),
      })),
    ].sort((a, b) => b.amount - a.amount);
    return { sales, costs, profit: sales - costs.reduce((t, c) => t + c.amount, 0), excluded };
  });

  /**
   * Recorded expenses against the margin, for the whole bakery whatever is
   * picked: a watchman's pay belongs to no single car or product.
   *
   * Only overheads come off the margin. The others are already in it as part of
   * the cost of each unit, so they are shown but never taken off again.
   */
  const runningCosts = computed(() => {
    const d = data.value;
    if (!d) return null;
    const group = (key, label) => ({ key, label, amount: 0, names: new Map() });
    const margin = group("margin", "Already in the margin");
    const overhead = group("overhead", "Overheads");
    let excluded = 0;
    let shared = 0;
    for (const [day, typeId, amount, part] of d.expenses) {
      if (!inRange(day)) continue;
      const type = costTypes.value.get(typeId);
      if (!type?.in_profit) { excluded += amount; continue; }
      const g = type.in_unit_cost ? margin : overhead;
      g.amount += amount;
      g.names.set(type.name, (g.names.get(type.name) || 0) + amount);
      if (g === overhead) shared += part;
    }
    const finish = ({ names, ...g }) => ({
      ...g, parts: [...names].map(([name, amount]) => ({ name, amount })).sort((a, b) => b.amount - a.amount),
    });

    const [first, last] = picked.range || [0, d.days.length - 1];
    const months = [d.days[first].slice(0, 7), d.days[last].slice(0, 7)];
    const c = sumCosting(d.costing.rows.filter((r) => inRange(r.day)));
    return {
      margin: finish(margin),
      overhead: finish(overhead),
      excluded,
      shared,
      missing: d.missing_bills
        .filter((m) => m.month >= months[0] && m.month <= months[1])
        .map((m) => ({ name: costTypes.value.get(m.type_id).name, month: m.month })),
      costing: c,
      profit: c.margin === null ? null : c.margin - overhead.amount,
      // Missing costs can only bring this down.
      atMost: c.revenue - c.cost - overhead.amount,
    };
  });

  /** Good bread sold under its usual price, biggest first, and who sold it. */
  const belowUsual = computed(() => {
    const lines = [];
    const groups = { outlet: new Map(), product: new Map() };
    const add = (kind, id, lost, qty) => {
      const g = groups[kind].get(id) || { id, lost: 0, units: 0, lines: 0 };
      g.lost += lost; g.units += qty; g.lines += 1;
      groups[kind].set(id, g);
    };
    for (const [d, outlet, product, qty, price, usual] of data.value?.below_usual || []) {
      if (!inRange(d)) continue;
      const lost = (usual - price) * qty;
      // As elsewhere, a list ignores its own filter so the others stay visible.
      if (okProduct(product)) add("outlet", outlet, lost, qty);
      if (okOutlet(outlet)) add("product", product, lost, qty);
      if (okProduct(product) && okOutlet(outlet)) {
        lines.push({ day: data.value.days[d], outlet, product, qty, price, usual, lost });
      }
    }
    return {
      lines,
      lost: lines.reduce((t, l) => t + l.lost, 0),
      groups: { outlet: [...groups.outlet.values()], product: [...groups.product.values()] },
    };
  });

  const baking = computed(() => {
    const t = { planned: 0, good: 0, damaged: 0, reject: 0 };
    for (const [d, p, planned, good, damaged, reject] of data.value?.production || []) {
      if (!inRange(d) || !okProduct(p)) continue;
      t.planned += planned; t.good += good; t.damaged += damaged; t.reject += reject;
    }
    return { ...t, total: t.good + t.damaged + t.reject };
  });

  /** Average sales per weekday, over the days that had any sales. */
  const weekdays = computed(() => {
    const sums = WEEKDAYS.map((name) => ({ name, total: 0, days: 0 }));
    (series.value?.sales || []).forEach((v, i) => {
      if (!v) return;
      const w = sums[weekday(data.value.days[i])];
      w.total += v; w.days += 1;
    });
    return sums.map((w) => ({ name: w.name, average: w.days ? w.total / w.days : 0, days: w.days }));
  });

  return {
    picked, inRange, products, outlets, series, totals, before, patchyBefore, unitsSold,
    productRows, outletRows, moneySteps, baking, weekdays, bakedSold, bakeryDays, leaders,
    runningCosts, belowUsual, costs, productCosts, outletCosts, unitCosts, layerDays, gaps,
  };
}
