/**
 * The Cost & Margin report as a downloadable document.
 *
 * Exports what the screen is showing: the same dates, the same drill-down and
 * the same breakdown, down to the individual lines.
 *
 * Every cost column is `nullable`. A layer nobody could work out must reach
 * the spreadsheet as a dash, not a zero: once it is a 0 in Excel it will be
 * summed, charted and believed, and the margin it produces is too good by
 * exactly the amount that was missing.
 */

const { toWorkbook, toPdf } = require("./reportExport");
const { AT, DIMENSIONS, LAYERS, filterLines, groupLines, sumLines } = require("./marginExplorer");

/*
 * The five cost layers are spreadsheet-only. Thirteen columns of shillings do
 * not fit across A4 landscape — the figures wrap mid-number and become
 * unreadable — so the PDF answers "how did we do" and the spreadsheet answers
 * "where did it go".
 */
const LAYER_COLUMNS = [
  { key: "ingredients", header: "Ingredients", width: 16, type: "money", nullable: true, pdf: false },
  { key: "production_labour", header: "Labour", width: 15, type: "money", nullable: true, pdf: false },
  { key: "baking", header: "Baking", width: 15, type: "money", nullable: true, pdf: false },
  { key: "delivery", header: "Delivery", width: 15, type: "money", nullable: true, pdf: false },
  { key: "selling", header: "Selling", width: 15, type: "money", nullable: true, pdf: false },
  { key: "cost", header: "Known Cost", width: 16, type: "money", weight: 1.8 },
];
const GROUP_COLUMNS = (heading) => [
  { key: "label", header: heading, width: 28, type: "text", weight: 2.8 },
  { key: "units", header: "Units", width: 11, type: "qty", weight: 1.1 },
  { key: "revenue", header: "Sales", width: 16, type: "money", weight: 1.8 },
  ...LAYER_COLUMNS,
  { key: "left", header: "Left After Known Costs", width: 22, type: "money", weight: 2 },
  { key: "margin", header: "Margin", width: 16, type: "money", nullable: true, weight: 1.8 },
  { key: "margin_pct", header: "Margin %", width: 11, type: "money", nullable: true, weight: 1.1 },
  { key: "costed", header: "Lines Costed", width: 14, type: "text", weight: 1.4 },
];
const LINE_COLUMNS = [
  { key: "day", header: "Day", width: 12, type: "text", weight: 1.3 },
  { key: "product", header: "Product", width: 20, type: "text", weight: 1.8 },
  { key: "outlet", header: "Car or Shop", width: 20, type: "text", weight: 1.8 },
  { key: "batch", header: "Production", width: 24, type: "text", weight: 2.6 },
  { key: "kind", header: "Sold or Given Out", width: 20, type: "text", weight: 1.6 },
  { key: "qty", header: "Units", width: 9, type: "qty", weight: 0.9 },
  { key: "price", header: "Price", width: 12, type: "money", weight: 1.2 },
  { key: "revenue", header: "Sales", width: 15, type: "money", weight: 1.6 },
  ...LAYER_COLUMNS,
  { key: "margin", header: "Margin", width: 15, type: "money", nullable: true, weight: 1.6 },
  { key: "missing", header: "Not Known Because", width: 60, type: "text", pdf: false },
];

function subtitleOf(data, filters) {
  const period = data.batch_code
    ? `${data.batch_code}, everything sold to date`
    : `${data.basis === "baked" ? "Baked" : "Sold"} ${data.from} to ${data.to}`;
  const trail = Object.entries(filters).map(([dim, value]) =>
    dim === "reasons"
      ? `Missing: ${data.reasons[value]}`
      : `${DIMENSIONS[dim]}: ${data.names[dim][value] || value}`);
  return [period, ...trail].join("   ·   ");
}

/**
 * Rolls the gaps into the note, so a reader who only ever sees the download
 * still learns why lines are missing a margin.
 */
function noteOf(data, lines, total) {
  const parts = ["Margin is before overheads such as general electricity, the watchman and managers."];
  const open = total.lines - total.full;
  if (open) {
    parts.push(
      `${open} of ${total.lines} lines are not fully costed, so they carry no margin. ` +
      "A dash means not known, not zero."
    );
    const counts = data.reasons.map((reason, i) => [reason, lines.filter((l) => l[AT.reasons].includes(i)).length]);
    const top = counts.filter(([, n]) => n).sort((a, b) => b[1] - a[1]).slice(0, 5);
    parts.push(`Why: ${top.map(([reason, n]) => `${n} × ${reason}`).join("; ")}.`);
  }
  return parts.join("  ");
}

function buildSpec(data, { group, filters = {} }) {
  const lines = filterLines(data.lines, filters);
  const total = sumLines(lines);
  const name = (dim, key) => data.names[dim][key] || String(key);
  const common = { subtitle: subtitleOf(data, filters), note: noteOf(data, lines, total) };
  const totals = { ...total, left: total.revenue - total.cost, qty: total.units, costed: `${total.full} / ${total.lines}` };

  if (group === "lines") {
    return {
      ...common,
      title: "Cost & Margin — every line",
      sheet: "Lines",
      columns: LINE_COLUMNS,
      totals,
      rows: lines.map((l) => {
        const cost = LAYERS.reduce((t, k) => t + (l[AT[k]] || 0), 0);
        return {
          ...Object.fromEntries(LAYERS.map((k) => [k, l[AT[k]]])),
          day: l[AT.day],
          product: name("product", l[AT.product]),
          outlet: name("outlet", l[AT.outlet]),
          batch: name("batch", l[AT.batch]),
          kind: name("kind", l[AT.kind]),
          qty: l[AT.qty],
          price: l[AT.price],
          revenue: l[AT.revenue],
          cost,
          margin: l[AT.reasons].length ? null : l[AT.revenue] - cost,
          missing: l[AT.reasons].map((i) => data.reasons[i]).join("; "),
        };
      }),
    };
  }

  const inTime = group === "day" || group === "month";
  return {
    ...common,
    title: `Cost & Margin — by ${DIMENSIONS[group].toLowerCase()}`,
    sheet: DIMENSIONS[group],
    columns: GROUP_COLUMNS(DIMENSIONS[group]),
    totals,
    rows: groupLines(lines, group)
      .sort((a, b) => (inTime ? String(a.key).localeCompare(String(b.key)) : b.revenue - a.revenue))
      .map((g) => ({
        ...g,
        label: name(group, g.key),
        left: g.revenue - g.cost,
        costed: `${g.full} / ${g.lines}`,
      })),
  };
}

module.exports = {
  toWorkbook: (data, view) => {
    const spec = buildSpec(data, view);
    return toWorkbook(spec, spec.sheet);
  },
  toPdf: (data, view) => toPdf(buildSpec(data, view)),
};
