/**
 * The sums behind the Cost & Margin report.
 *
 * The server sends one array per line, and every dimension is a column of it,
 * so filtering and grouping by anything is the same few lines. Costing rules
 * are the engine's: a cost nobody recorded is null, never zero, and only a
 * line with all five costs has a margin.
 */
import { compact, dayLabel, full } from "@/components/dashboard/dashboard";

export const LAYERS = [
  {
    key: "ingredients", label: "Ingredients", icon: "mdi-sack",
    how: "What each production drew from stock, at the price those ingredients were bought for, shared over every unit it made.",
  },
  {
    key: "production_labour", label: "Production labour", icon: "mdi-account-hard-hat",
    how: "The shift crew's pay for the day, shared by the flour each production used. Piece work is charged at its rate instead.",
  },
  {
    key: "baking", label: "Baking", icon: "mdi-stove",
    how: "The fuel or electricity the oven burnt for the loads it ran. A part-full load costs a full one.",
  },
  {
    key: "delivery", label: "Delivery", icon: "mdi-truck-fast",
    how: "The costs of the delivery that brought the bread, shared equally over every unit it carried.",
  },
  {
    key: "selling", label: "Selling", icon: "mdi-storefront",
    how: "The driver's or shopkeeper's pay for the day, shared over everything sold there that day.",
  },
];

export const DIMENSIONS = [
  { key: "product", label: "Product", many: "products", icon: "mdi-bread-slice" },
  { key: "batch", label: "Production", many: "productions", icon: "mdi-clipboard-text-clock" },
  { key: "outlet", label: "Car or shop", many: "cars and shops", icon: "mdi-storefront" },
  { key: "day", label: "Day", many: "days", icon: "mdi-calendar" },
  { key: "month", label: "Month", many: "months", icon: "mdi-calendar-month" },
  { key: "shift", label: "Shift", many: "shifts", icon: "mdi-account-group" },
  { key: "oven", label: "Oven", many: "ovens", icon: "mdi-stove" },
  { key: "route", label: "Route", many: "routes", icon: "mdi-map-marker-path" },
  { key: "driver", label: "Driver", many: "drivers", icon: "mdi-account-tie-hat" },
  { key: "customer", label: "Customer", many: "customers", icon: "mdi-account" },
  { key: "kind", label: "Sold or given out", many: "kinds", icon: "mdi-gift-outline" },
  { key: "quality", label: "Quality", many: "qualities", icon: "mdi-check-decagram" },
];
export const dimension = (key) => DIMENSIONS.find((d) => d.key === key);

/** Column positions, from the server's own list so the two cannot disagree. */
export const positions = (columns) => Object.fromEntries(columns.map((c, i) => [c, i]));

export function matches(line, at, { dim, value }) {
  return dim === "reasons" ? line[at.reasons].includes(value) : line[at[dim]] === value;
}

export function sumLines(lines, at) {
  const t = { units: 0, revenue: 0, sold: 0, lines: lines.length, fullLines: 0, fullUnits: 0, fullRevenue: 0, fullCost: 0, cost: 0 };
  const layers = LAYERS.map(({ key, label }) => ({ key, label, amount: 0, lines: 0, units: 0 }));
  for (const l of lines) {
    const qty = l[at.qty];
    let cost = 0;
    for (const layer of layers) {
      const v = l[at[layer.key]];
      if (v === null) continue;
      layer.amount += v;
      layer.lines += 1;
      layer.units += qty;
      cost += v;
    }
    t.units += qty;
    if (l[at.kind] === "SALE") t.sold += qty;
    t.revenue += l[at.revenue];
    t.cost += cost;
    if (!l[at.reasons].length) {
      t.fullLines += 1;
      t.fullUnits += qty;
      t.fullRevenue += l[at.revenue];
      t.fullCost += cost;
    }
  }
  t.layers = layers.map((l) => ({ ...l, amount: l.lines ? l.amount : null }));
  t.left = t.revenue - t.cost;
  t.margin = t.fullLines ? t.fullRevenue - t.fullCost : null;
  return t;
}

/**
 * What was kept, and how sure that is.
 *
 *   exact  every line is fully costed
 *   part   the margin of only the lines that are
 *   most   none are. Missing costs can only lower it, so this is a ceiling
 */
export function kept(t) {
  if (!t.lines) return { kind: "none", value: null, share: null, unit: null };
  const kind = t.fullLines === t.lines ? "exact" : t.fullLines ? "part" : "most";
  const [value, revenue, units] = kind === "most"
    ? [t.left, t.revenue, t.units]
    : [t.margin, t.fullRevenue, t.fullUnits];
  return {
    kind,
    value,
    share: revenue > 0 ? (value / revenue) * 100 : null,
    unit: units ? value / units : null,
  };
}

/** Says a figure in words that carry its certainty. */
export function say(k, value, format = compact) {
  if (value === null || k.kind === "none") return "Not known";
  if (k.kind !== "most") return format(value);
  return value < 0 ? `${format(value)} or worse` : `Up to ${format(value)}`;
}

export const percent = (v) => `${v.toFixed(1)}%`;
export const money = (v) => (Math.abs(v) < 100 ? v.toLocaleString("en-US", { maximumFractionDigits: 2 }) : full(v));

const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];

/** The name of a group: from the server, or from the date itself. */
export function nameOf(data, dim, key) {
  if (dim === "day") return dayLabel(key, { withWeekday: true, withYear: true });
  if (dim === "month") return `${MONTHS[Number(key.slice(5)) - 1]} ${key.slice(0, 4)}`;
  if (dim === "reasons") return data.reasons[key];
  return data.names[dim][key] ?? String(key);
}

/** What to do about a missing cost, matched on the engine's wording. */
const FIXES = [
  [/No oven recorded/, "Set the product's oven and bake time under Settings, Products. New productions then pick it up."],
  [/not linked to a shift/, "Create the shift covering that time, or pay the product per quantity."],
  [/no costs recorded/, "Give the delivery a route with costs. For shops, set them under Settings, Outlets."],
  [/No staff assigned/, "Add the shopkeeper under Settings, Outlets, Who Sells Here."],
  [/No driver recorded/, "Name the driver on each transfer to a vehicle."],
  [/No daily rate/, "Set a daily rate for these staff."],
];
export const fixFor = (reason) => FIXES.find(([p]) => p.test(reason))?.[1] || "";

/** Saves a download, or throws with the server's own message. */
export async function download(params, fallbackName) {
  const res = await fetch(`/reports/margin/export?${new URLSearchParams(params)}`);
  if (!res.ok) {
    const body = await res.json().catch(() => ({}));
    throw new Error(body.error || "The download failed");
  }
  const url = URL.createObjectURL(await res.blob());
  const a = document.createElement("a");
  a.href = url;
  a.download = fallbackName;
  document.body.appendChild(a);
  a.click();
  a.remove();
  URL.revokeObjectURL(url);
}
