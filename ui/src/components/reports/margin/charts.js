/** Options for the Cost & Margin charts. */
import { base, esc, grid, INK, legend, line, PALETTE, tooltip, xAxis, yAxis } from "@/components/dashboard/charts";
import { compact, full } from "@/components/dashboard/dashboard";
import { LAYERS, percent, say } from "./margin";

export const LEFT = "#2f8f73";
export const UNSURE = "#e3cdb2";
const LOSS = "#c62828";
const FONT = "Roboto, sans-serif";
const narrow = () => window.innerWidth < 700;

/** Sankey nodes need unique names, so a hidden prefix keeps them apart. */
const plain = (name) => name.slice(name.indexOf(":") + 1);
const flow = ({ nodes, links, format }) => ({
  ...base(),
  tooltip: tooltip({
    formatter: (p) => p.dataType === "edge"
      ? `${esc(plain(p.data.source))} to ${esc(plain(p.data.target))}<br><b>${format(p.data.value)}</b>`
      : `${esc(plain(p.name))}<br><b>${format(p.value)}</b>`,
  }),
  series: [{
    type: "sankey",
    left: 4, right: narrow() ? 110 : 190, top: 10, bottom: 10,
    nodeWidth: 16,
    nodeGap: 20,
    draggable: false,
    layoutIterations: 0,
    emphasis: { focus: "adjacency" },
    lineStyle: { color: "gradient", opacity: 0.32, curveness: 0.5 },
    label: {
      color: INK, fontFamily: FONT, fontSize: narrow() ? 11 : 13, lineHeight: 17,
      formatter: (p) => `${plain(p.name)}  {b|${format(p.value).replace(/TSh | units/, "")}}`,
      rich: { b: { fontWeight: 700, fontFamily: FONT, color: INK, fontSize: narrow() ? 11 : 13 } },
    },
    data: nodes,
    links: links.filter((l) => l.value > 0),
  }],
});

/** Where the sales came from, and which cost took them. */
export function moneyFlow({ groups, totals, sure }) {
  const sources = groups.filter((g) => g.revenue > 0).sort((a, b) => b.revenue - a.revenue);
  const top = sources.slice(0, 7);
  const rest = sources.slice(7).reduce((t, g) => t + g.revenue, 0);
  const from = [...top.map((g) => [`in:${g.name}`, g.revenue, g.key]), ...(rest > 0 ? [["in:Others", rest, null]] : [])];
  const costs = totals.layers.map((l, i) => [`out:${l.label}`, l.amount || 0, PALETTE[i]]);
  // A loss has to come from somewhere, or the two sides would not balance.
  if (totals.left < 0) from.push(["in:Lost", -totals.left, null]);
  else costs.push([sure ? "out:Margin" : "out:Left, costs missing", totals.left, sure ? LEFT : UNSURE]);
  const used = (rows) => rows.filter((r) => r[1] > 0);
  return flow({
    format: (v) => `TSh ${compact(v)}`,
    nodes: [
      ...used(from).map(([name, , key]) => ({
        name, group: key, depth: 0,
        itemStyle: { color: name === "in:Lost" ? LOSS : "#b94610" },
      })),
      { name: "mid:Sales", depth: 1, itemStyle: { color: INK } },
      ...used(costs).map(([name, , color]) => ({ name, depth: 2, itemStyle: { color } })),
    ],
    links: [
      ...from.map(([source, value]) => ({ source, target: "mid:Sales", value })),
      ...costs.map(([target, value]) => ({ source: "mid:Sales", target, value })),
    ],
  });
}

/** Where a production's units went, and what became of them there. */
export function unitFlow({ made, places }) {
  const ends = [["Sold", "sold", LEFT], ["Given out", "given", "#c08a00"], ["Still in stock", "stock", "#2a78d6"]];
  const total = (k) => places.reduce((t, p) => t + p[k], 0);
  return flow({
    format: (v) => `${full(v)} units`,
    nodes: [
      { name: `a:Baked`, depth: 0, itemStyle: { color: INK }, value: made },
      ...places.map((p) => ({ name: `b:${p.name}`, depth: 1, itemStyle: { color: "#b94610" } })),
      ...ends.filter(([, k]) => total(k) > 0).map(([name, , color]) => ({ name: `c:${name}`, depth: 2, itemStyle: { color } })),
    ],
    links: places.flatMap((p) => [
      { source: "a:Baked", target: `b:${p.name}`, value: p.sold + p.given + p.stock },
      ...ends.map(([name, k]) => ({ source: `b:${p.name}`, target: `c:${name}`, value: p[k] })),
    ]),
  });
}

/** Big sellers to the right, good earners at the top. */
export function earnersMap({ groups }) {
  const rows = groups.filter((g) => g.revenue > 0 && g.kept.share !== null);
  const most = Math.max(1, ...rows.map((g) => g.units));
  const kinds = [
    ["Margin known", (g) => g.kept.kind !== "most" && g.kept.value >= 0, LEFT],
    ["Highest it can be", (g) => g.kept.kind === "most" && g.kept.value >= 0, "#c08a00"],
    ["Loss", (g) => g.kept.value < 0, LOSS],
  ].map(([name, test, color]) => ({ name, color, rows: rows.filter(test) })).filter((k) => k.rows.length);
  return {
    ...base(),
    grid: { ...grid, top: 48, right: 40, bottom: 26 },
    legend: legend({ left: 0, top: 0 }),
    tooltip: tooltip({
      formatter: ({ data: { g } }) =>
        `<b>${esc(g.name)}</b><br>Sales TSh ${full(g.revenue)}<br>${full(g.units)} units<br>Margin: ${say(g.kept, g.kept.share, percent)} of sales`,
    }),
    xAxis: { ...yAxis(), name: "Sales", nameLocation: "middle", nameGap: 30, nameTextStyle: { color: INK, fontFamily: FONT }, axisLine: { show: false }, axisTick: { show: false } },
    yAxis: { ...yAxis(), scale: true, axisLine: { show: false }, axisTick: { show: false }, axisLabel: { ...yAxis().axisLabel, formatter: (v) => `${v}%` } },
    series: kinds.map((k) => ({
      name: k.name,
      type: "scatter",
      color: k.color,
      itemStyle: { opacity: 0.82, borderColor: "#fff", borderWidth: 2 },
      symbolSize: (v, { data }) => 14 + Math.sqrt(data.g.units / most) * (narrow() ? 26 : 46),
      label: { show: rows.length <= 25, position: "top", color: INK, fontFamily: FONT, fontSize: 12, formatter: ({ data }) => data.g.name },
      labelLayout: { hideOverlap: true, moveOverlap: "shiftY" },
      data: k.rows.map((g) => ({ value: [g.revenue, g.kept.share], g })),
    })),
  };
}

/** Each day's sales, split into what they cost and what was left. */
export function dayColumns({ rows }) {
  const sure = rows.every((r) => r.kept.kind === "exact");
  const left = sure ? "Margin" : "Left, costs missing";
  const series = [
    ...LAYERS.map((l, i) => ({ name: l.label, color: PALETTE[i], data: rows.map((r) => r.layers[i].amount) })),
    { name: left, color: sure ? LEFT : UNSURE, data: rows.map((r) => Math.max(0, r.left)) },
  ];
  return {
    ...base(),
    grid: { ...grid, top: narrow() ? 92 : 44 },
    legend: legend({ left: 0, top: 0, itemGap: 12 }),
    tooltip: tooltip({
      trigger: "axis",
      axisPointer: { type: "shadow", shadowStyle: { color: "rgba(185, 70, 16, 0.07)" } },
      formatter: (ps) => {
        const r = rows[ps[0].dataIndex];
        return `<b>${esc(r.name)}</b>${line(INK, "Sales", full(r.revenue))}${LAYERS.map((l, i) =>
          line(PALETTE[i], l.label, r.layers[i].amount === null ? "Not known" : full(r.layers[i].amount))).join("")}${line(sure ? LEFT : UNSURE, left, full(r.left))}`;
      },
    }),
    xAxis: xAxis(rows.map((r) => r.short)),
    yAxis: yAxis(),
    series: series.map((s) => ({ ...s, type: "bar", stack: "sales", barMaxWidth: 26, animationDelay: (n) => n * 20 })),
  };
}

/** How quickly a production left the shelves. */
export function sellThrough({ days }) {
  const bar = (name, key, color) => ({
    name, type: "bar", stack: "out", color, barMaxWidth: 34,
    data: days.map((d) => d[key]), animationDelay: (n) => n * 80,
  });
  return {
    ...base(),
    grid,
    legend: legend({ left: 0, top: 0 }),
    tooltip: tooltip({
      trigger: "axis",
      axisPointer: { type: "shadow", shadowStyle: { color: "rgba(185, 70, 16, 0.07)" } },
      formatter: (ps) => `${esc(ps[0].axisValue)}${ps.map((p) => line(p.color, p.seriesName, `${full(p.value)} units`)).join("")}`,
    }),
    xAxis: xAxis(days.map((d) => d.label)),
    yAxis: yAxis(),
    series: [bar("Sold", "sold", LEFT), bar("Given out", "given", "#c08a00")],
  };
}
