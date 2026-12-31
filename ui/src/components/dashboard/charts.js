/** Options for the dashboard's supporting charts, and the parts the margin report shares. */
import { compact, full, reducedMotion } from "./dashboard";

export const INK = "#4a1a10";
export const SOFT = "#7a564a";
const LINE = "#f0dfca";
export const OTHER = "#b9a99a";
// Fixed order, checked for colour-blind separation between neighbours. A
// sixth name folds into Other rather than getting an invented colour.
export const PALETTE = ["#c2500f", "#2a78d6", "#c08a00", "#7a4fc4", "#5f8a1e"];

// Tooltips are HTML, and names in them were typed by users.
export const esc = (s) =>
  String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const dot = (color) =>
  `<span style="display:inline-block;width:9px;height:9px;border-radius:50%;margin-right:6px;background:${color}"></span>`;
export const line = (color, name, value) =>
  `<div style="display:flex;justify-content:space-between;gap:20px"><span>${dot(color)}${esc(name)}</span><b>${value}</b></div>`;

export const base = () => ({
  animation: !reducedMotion(),
  animationDuration: 1300,
  animationEasing: "cubicOut",
  textStyle: { fontFamily: "Roboto, sans-serif", color: INK },
});
export const tooltip = (extra) => ({
  borderWidth: 0,
  padding: [10, 14],
  textStyle: { color: INK, fontFamily: "Roboto, sans-serif", fontSize: 13 },
  confine: true,
  ...extra,
});
export const legend = (extra = {}) => ({
  icon: "circle",
  itemWidth: 10,
  itemHeight: 10,
  itemGap: 16,
  textStyle: { color: INK, fontSize: 13, fontFamily: "Roboto, sans-serif" },
  ...extra,
});
export const xAxis = (labels, extra = {}) => ({
  type: "category",
  data: labels,
  axisLine: { lineStyle: { color: "#d9c3aa" } },
  axisTick: { show: false },
  axisLabel: { color: SOFT, fontSize: 12, hideOverlap: true },
  ...extra,
});
export const yAxis = () => ({
  type: "value",
  splitNumber: 4,
  splitLine: { lineStyle: { color: LINE } },
  axisLabel: { color: SOFT, fontSize: 12, formatter: (v) => (v ? compact(v).replace(".0M", "M") : "0") },
});
export const grid = { left: 4, right: 18, top: 40, bottom: 4, containLabel: true };

/** Sales, collections and costs. `shown` cuts the lines short in a replay. */
export function moneyLines({ labels, sales, collected, costs, shown, live }) {
  const rows = [
    ["Sales", sales, PALETTE[0]],
    ["Money collected", collected, PALETTE[1]],
    ["Costs", costs, PALETTE[2]],
  ];
  return {
    ...base(),
    animationDurationUpdate: live ? 120 : 700,
    grid,
    legend: legend({ left: 0, top: 0 }),
    tooltip: tooltip({
      trigger: "axis",
      axisPointer: { lineStyle: { color: "#c9a78f" } },
      formatter: (ps) =>
        `${esc(ps[0].axisValue)}${ps.map((p) => line(p.color, p.seriesName, full(p.value ?? 0))).join("")}`,
    }),
    xAxis: xAxis(labels, { boundaryGap: false }),
    yAxis: yAxis(),
    series: rows.map(([name, values, color], i) => ({
      name,
      type: "line",
      smooth: 0.25,
      smoothMonotone: "x",
      symbol: "circle",
      symbolSize: 8,
      showSymbol: false,
      color,
      lineStyle: { width: 2 },
      itemStyle: { borderColor: "#fff", borderWidth: 2 },
      areaStyle: i === 0 ? { opacity: 0.1 } : undefined,
      data: values.map((v, n) => (n < shown ? v : null)),
    })),
  };
}

/**
 * Recorded sales, then the forecast. One colour, because it is one measure:
 * dashes and the shaded range say which part has not happened yet.
 */
export function forecastLines({ labels, past, coming }) {
  const blank = past.map(() => null);
  const ends = past.length - 1;
  // Starts the forecast at the last recorded day so the line is not broken.
  const joined = (values) => [...blank.slice(0, ends), past[ends], ...values];
  const dash = { width: 2, type: [6, 5] };
  const shared = { type: "line", symbol: "circle", symbolSize: 8, showSymbol: false, color: PALETTE[0], itemStyle: { borderColor: "#fff", borderWidth: 2 } };
  const edge = { type: "line", stack: "range", symbol: "none", silent: true, lineStyle: { opacity: 0 } };
  return {
    ...base(),
    grid,
    legend: legend({
      left: 0, top: 0, itemGap: 12,
      data: [
        { name: "Recorded" },
        { name: "Forecast", icon: "path://M0,4h4v2h-4zM6,4h4v2h-4z", itemStyle: { borderWidth: 0 } },
        { name: "Likely range", icon: "roundRect" },
      ],
    }),
    tooltip: tooltip({
      trigger: "axis",
      axisPointer: { lineStyle: { color: "#c9a78f" } },
      formatter: ([{ dataIndex: i, axisValue }]) => {
        const c = coming[i - past.length];
        const body = c
          ? `${line(PALETTE[0], "Forecast", full(c.value))}Likely ${full(c.low)} to ${full(c.high)}`
          : past[i] === null ? "<br>No sales entered" : line(PALETTE[0], "Recorded", full(past[i]));
        return `${esc(axisValue)}${body}`;
      },
    }),
    xAxis: xAxis(labels, { boundaryGap: false, axisLabel: { color: SOFT, fontSize: 12, hideOverlap: true, formatter: (v) => v.split(" ").slice(1).join(" ") } }),
    yAxis: yAxis(),
    series: [
      { ...edge, name: "low", data: joined(coming.map((c) => c.low)) },
      {
        ...edge, name: "Likely range", color: "#f3cfae", areaStyle: { color: PALETTE[0], opacity: 0.16 },
        data: [...blank.slice(0, ends), past[ends] === null ? null : 0, ...coming.map((c) => c.high - c.low)],
      },
      { ...shared, name: "Recorded", lineStyle: { width: 2 }, data: past },
      { ...shared, name: "Forecast", lineStyle: dash, data: joined(coming.map((c) => c.value)) },
    ],
  };
}

/** Share of sales. Slices carry the id so a click can filter the page. */
export function shareDonut({ slices, picked, live }) {
  const total = slices.reduce((t, s) => t + s.value, 0) || 1;
  const byName = new Map(slices.map((s) => [s.name, s]));
  return {
    ...base(),
    animationDurationUpdate: live ? 120 : 700,
    tooltip: tooltip({
      formatter: (p) => `${line(p.color, p.name, `TSh ${full(p.value)}`)}${((p.value / total) * 100).toFixed(1)}% of sales`,
    }),
    legend: legend({
      bottom: 0,
      left: "center",
      itemGap: 12,
      formatter: (name) => `${name} ${Math.round(((byName.get(name)?.value || 0) / total) * 100)}%`,
    }),
    series: [{
      type: "pie",
      radius: ["44%", "70%"],
      center: ["50%", "38%"],
      startAngle: 90,
      animationType: "scale",
      animationEasing: "elasticOut",
      padAngle: 1.5,
      itemStyle: { borderRadius: 5 },
      label: { show: false },
      emphasis: { scaleSize: 9 },
      data: slices.map((s) => ({
        id: s.id,
        name: s.name,
        value: s.value,
        itemStyle: { color: s.color || OTHER, opacity: picked === null || picked === s.id ? 1 : 0.35 },
      })),
    }],
  };
}

/** Which products make up each day's sales. */
export function productAreas({ labels, layers, shown, live }) {
  return {
    ...base(),
    animationDurationUpdate: live ? 120 : 700,
    grid: { ...grid, top: 64 },
    legend: legend({ left: 0, top: 0, itemGap: 12 }),
    tooltip: tooltip({
      trigger: "axis",
      axisPointer: { lineStyle: { color: "#c9a78f" } },
      formatter: (ps) =>
        `${esc(ps[0].axisValue)}${[...ps].reverse().map((p) => line(p.color, p.seriesName, full(p.value ?? 0))).join("")}`,
    }),
    xAxis: xAxis(labels, { boundaryGap: false }),
    yAxis: yAxis(),
    series: layers.map((l) => ({
      name: l.name,
      type: "line",
      stack: "sales",
      color: l.color || OTHER,
      showSymbol: false,
      // White edges keep neighbouring bands apart without a border colour.
      lineStyle: { width: 1.5, color: "#fff" },
      areaStyle: { opacity: 0.9 },
      emphasis: { focus: "series" },
      data: l.values.map((v, n) => (n < shown ? v : null)),
    })),
  };
}

export function bakedAndSold({ rows, live }) {
  const make = (name, key, color) => ({
    name,
    type: "bar",
    color,
    barMaxWidth: 14,
    barGap: "15%",
    itemStyle: { borderRadius: [4, 4, 0, 0] },
    animationDelay: (i) => i * 60,
    data: rows.map((r) => r[key]),
  });
  return {
    ...base(),
    animationDurationUpdate: live ? 120 : 700,
    grid,
    legend: legend({ left: 0, top: 0 }),
    tooltip: tooltip({
      trigger: "axis",
      axisPointer: { type: "shadow", shadowStyle: { color: "rgba(185, 70, 16, 0.07)" } },
      formatter: (ps) =>
        `${esc(ps[0].axisValue)}${ps.map((p) => line(p.color, p.seriesName, `${full(p.value)} units`)).join("")}`,
    }),
    xAxis: xAxis(rows.map((r) => r.name), {
      axisLabel: { color: SOFT, fontSize: 12, interval: 0, rotate: 40 },
    }),
    yAxis: yAxis(),
    series: [make("Baked", "baked", PALETTE[2]), make("Sold", "sold", PALETTE[0])],
  };
}

/** The five costs stacked per day. Unknown costs are simply absent. */
export function layerColumns({ labels, layers, shown, live }) {
  return {
    ...base(),
    animationDurationUpdate: live ? 120 : 700,
    grid: { ...grid, top: 64 },
    legend: legend({ left: 0, top: 0, itemGap: 12 }),
    tooltip: tooltip({
      trigger: "axis",
      axisPointer: { type: "shadow", shadowStyle: { color: "rgba(185, 70, 16, 0.07)" } },
      formatter: (ps) =>
        `${esc(ps[0].axisValue)}${[...ps].reverse().map((p) => line(p.color, p.seriesName, p.value ? full(p.value) : "Not known")).join("")}`,
    }),
    xAxis: xAxis(labels),
    yAxis: yAxis(),
    series: layers.map((l, i) => ({
      name: l.name,
      type: "bar",
      stack: "cost",
      barMaxWidth: 22,
      color: PALETTE[i],
      animationDelay: (n) => n * 20,
      data: l.values.map((v, n) => (n < shown ? v : null)),
    })),
  };
}

/** One unit of each product: its costs stacked, with the price as a marker. */
export function unitCostBars({ rows, layers, live }) {
  const byName = new Map(rows.map((r) => [r.name, r]));
  const money = (v) => (v === null ? "Not known" : full(v));
  const narrow = window.innerWidth < 700;
  const prices = yAxis();
  return {
    ...base(),
    animationDurationUpdate: live ? 120 : 700,
    grid: { ...grid, top: narrow ? 88 : 40 },
    legend: legend({
      left: 0, top: 0, itemGap: 12,
      data: [...layers, { name: "Selling price", icon: "diamond" }],
    }),
    tooltip: tooltip({
      trigger: "axis",
      axisPointer: { type: "shadow", shadowStyle: { color: "rgba(185, 70, 16, 0.07)" } },
      formatter: (ps) => {
        const r = byName.get(ps[0].axisValue);
        return `<b>${esc(r.name)}</b>, one unit${layers.map((name, i) => line(PALETTE[i], name, money(r.layers[i]))).join("")}${line(INK, "Selling price", money(r.price))}`;
      },
    }),
    xAxis: { ...prices, splitNumber: narrow ? 2 : 5, axisLabel: { ...prices.axisLabel, hideOverlap: true } },
    yAxis: xAxis(rows.map((r) => r.name), {
      inverse: true,
      axisLabel: { color: INK, fontSize: 13, interval: 0 },
    }),
    series: [
      ...layers.map((name, i) => ({
        name,
        type: "bar",
        stack: "unit",
        barMaxWidth: 16,
        color: PALETTE[i],
        animationDelay: (n) => n * 60,
        data: rows.map((r) => r.layers[i]),
      })),
      {
        name: "Selling price",
        type: "scatter",
        symbol: "diamond",
        symbolSize: 13,
        color: INK,
        itemStyle: { borderColor: "#fff", borderWidth: 1.5 },
        z: 5,
        data: rows.map((r) => r.price),
      },
    ],
  };
}

export function weekdayRadar({ weekdays }) {
  const top = Math.max(1, ...weekdays.map((w) => w.average));
  return {
    ...base(),
    tooltip: tooltip({
      formatter: () => weekdays.map((w) => line(PALETTE[0], w.name, `TSh ${full(w.average)}`)).join(""),
    }),
    radar: {
      radius: "70%",
      center: ["50%", "52%"],
      splitNumber: 4,
      indicator: weekdays.map((w) => ({ name: `${w.name}\n${compact(w.average)}`, max: top * 1.05, min: 0 })),
      axisName: { fontFamily: "Roboto, sans-serif", color: INK, fontSize: 12, lineHeight: 16 },
      axisLine: { lineStyle: { color: LINE } },
      splitLine: { lineStyle: { color: LINE } },
      splitArea: { show: false },
    },
    series: [{
      type: "radar",
      symbolSize: 8,
      color: PALETTE[0],
      lineStyle: { width: 2 },
      areaStyle: { opacity: 0.18 },
      data: [{ value: weekdays.map((w) => w.average) }],
    }],
  };
}

/** Running costs: a block per kind, split into the individual costs. */
export function costTreemap({ groups }) {
  // A cut-off amount reads as a wrong one ("135" for 135K), so blocks too small
  // to fit it show only their name; the tooltip always has both.
  const total = groups.reduce((sum, g) => sum + g.amount, 0);
  const roomy = window.innerWidth < 700 ? 0.08 : 0.018;
  return {
    ...base(),
    tooltip: tooltip({
      formatter: (p) => `${esc(p.name)}<br><b>TSh ${full(p.value)}</b>`,
    }),
    series: [{
      type: "treemap",
      left: 0, right: 0, top: 0, bottom: 0,
      roam: false,
      nodeClick: false,
      breadcrumb: { show: false },
      visibleMin: 120,
      label: { color: "#fff", fontSize: 13, fontFamily: "Roboto, sans-serif", overflow: "truncate", formatter: (p) => (p.value >= total * roomy ? `${p.name}\n${compact(p.value)}` : p.name) },
      upperLabel: { show: true, height: 26, color: INK, fontWeight: 700, fontSize: 13, fontFamily: "Roboto, sans-serif", formatter: (p) => `${p.name}  ${compact(p.value)}` },
      itemStyle: { gapWidth: 2, borderWidth: 0, borderColor: "#fff" },
      levels: [
        { itemStyle: { gapWidth: 6, borderColor: "#fff" }, upperLabel: { show: false } },
        { itemStyle: { gapWidth: 2, borderColor: "#fff" } },
      ],
      data: groups.map((g) => ({
        name: g.label,
        value: g.amount,
        children: g.parts.map((p) => ({ name: p.name, value: p.amount, itemStyle: { color: g.color, borderRadius: 4 } })),
      })),
    }],
  };
}
