<template>
  <div class="margin">
    <ProductionStory v-if="storyId !== null" :key="storyId" :batch-id="storyId" @back="closeStory" />

    <!-- Kept in place under a story, so going back returns to the same spot. -->
    <div v-show="storyId === null">
      <header class="top">
        <div>
          <h1>Cost &amp; Margin</h1>
          <p>What everything cost to make, bake, deliver and sell, and what was left. Before general overheads.</p>
        </div>
        <span class="files">
          <button :disabled="!lines.length || !!saving" type="button" @click="save('xlsx')"><v-icon icon="mdi-file-excel" size="18" /> Excel</button>
          <button :disabled="!lines.length || !!saving" type="button" @click="save('pdf')"><v-icon icon="mdi-file-pdf-box" size="18" /> PDF</button>
        </span>
      </header>

      <div class="controls">
        <div aria-label="Which bread" class="basis" role="group">
          <button :aria-pressed="basis === 'sold'" type="button" @click="setBasis('sold')">Sold in</button>
          <button :aria-pressed="basis === 'baked'" type="button" @click="setBasis('baked')">Baked in</button>
        </div>
        <div aria-label="Period" class="periods" role="group">
          <button v-for="p in presets" :key="p.key" :aria-pressed="period === p.key" type="button" @click="choose(p.key)">{{ p.label }}</button>
          <v-menu v-model="customOpen" :close-on-content-click="false">
            <template #activator="{ props: menu }">
              <button :aria-pressed="period === 'custom'" type="button" v-bind="menu"><v-icon icon="mdi-calendar-range" size="18" /> Choose dates</button>
            </template>
            <v-card class="pa-4" width="300">
              <DateField v-model="custom.from" :clearable="false" label="From" />
              <DateField v-model="custom.to" :clearable="false" label="To" />
              <p v-if="customError" class="custom-error" role="alert">{{ customError }}</p>
              <v-btn block color="#b94610" variant="flat" @click="applyCustom">Show these dates</v-btn>
            </v-card>
          </v-menu>
        </div>
        <v-autocomplete
          v-if="data"
          v-model="found"
          class="find"
          density="compact"
          flat
          hide-details
          item-title="title"
          :items="findable"
          placeholder="Find a production, product, shop, driver"
          prepend-inner-icon="mdi-magnify"
          return-object
          variant="solo-filled"
          @update:model-value="goTo"
        >
          <template #item="{ props: row, item }">
            <v-list-item v-bind="row" :subtitle="item.raw.kind" />
          </template>
        </v-autocomplete>
      </div>

      <p class="scope">
        {{ basis === "sold"
          ? "Bread sold or given out in these dates, whenever it was baked."
          : "Bread baked in these dates, with everything sold from it up to today." }}
        <template v-if="stale">No sales have been recorded since {{ dayLabel(anchor, { withYear: true }) }}, so periods end on that day.</template>
      </p>

      <p v-if="error" class="notice bad" role="alert">{{ error }} <button class="link" type="button" @click="load">Try again</button></p>
      <div v-if="!data && !error" class="waiting" role="status"><v-progress-circular color="#b94610" indeterminate /> Working out what everything cost</div>

      <template v-if="data">
        <!-- Where you are. Any step can be gone back to. -->
        <nav aria-label="Drill-down" class="trail">
          <button :disabled="!trail.length" type="button" @click="backTo(0)">Everything {{ basis }}, {{ rangeText }}</button>
          <template v-for="(f, i) in trail" :key="f.dim">
            <v-icon icon="mdi-chevron-right" size="18" />
            <span class="crumb">
              <button :disabled="i === trail.length - 1" type="button" @click="backTo(i + 1)">
                <small>{{ f.dim === "reasons" ? "Missing" : dimension(f.dim).label }}</small>{{ labelOf(f.dim, f.value) }}
              </button>
              <button :aria-label="`Remove ${labelOf(f.dim, f.value)}`" class="drop" type="button" @click="drop(i)"><v-icon icon="mdi-close" size="16" /></button>
            </span>
          </template>
          <span v-if="!trail.length" class="tip">Tap any name below to go deeper</span>
          <button v-if="batchInTrail !== null" class="open-story" type="button" @click="openStory(batchInTrail)">
            <v-icon icon="mdi-book-open-page-variant" size="18" /> See its full story
          </button>
        </nav>

        <div class="split" :class="{ busy: loading }">
          <div class="side">
            <MarginReceipt :gaps="gaps" :subtitle="rangeText" :title="receiptTitle" :totals="totals" @gap="drill('reasons', $event)" />
          </div>

          <div class="main">
            <section v-if="insights.length" class="hints">
              <button v-for="(h, i) in insights" :key="h.title" class="hint" :class="h.tone" :style="{ '--i': i }" type="button" @click="h.go">
                <v-icon :icon="h.icon" size="24" />
                <span><strong>{{ h.title }}</strong>{{ h.text }}</span>
              </button>
            </section>

            <section class="panel">
              <div aria-label="Break down by" class="dims" role="group">
                <button v-for="d in usable" :key="d.key" :aria-pressed="by === d.key" type="button" @click="by = d.key">
                  <v-icon :icon="d.icon" size="18" />{{ d.label }}
                </button>
                <button :aria-pressed="by === 'lines'" type="button" @click="showLines('new')"><v-icon icon="mdi-format-list-bulleted" size="18" />Every line</button>
              </div>
              <p v-if="blank.length" class="foot blank">Nothing recorded yet for {{ blank.join(", ").toLowerCase() }}. These appear here once they are filled in.</p>

              <LineList v-if="by === 'lines'" :data="data" :first="lineOrder" :lines="lines" @story="openStory" />

              <template v-else>
                <div class="views">
                  <h2>{{ heading }}</h2>
                  <div aria-label="Show as" class="switch" role="group">
                    <button v-for="v in VIEWS" :key="v.key" :aria-pressed="view === v.key" type="button" @click="view = v.key"><v-icon :icon="v.icon" size="18" />{{ v.label }}</button>
                  </div>
                </div>

                <p v-if="!groups.length" class="empty">Nothing here for these dates.</p>
                <template v-else-if="view === 'table'">
                  <div class="groups" role="table">
                    <div class="g-row g-head" role="row">
                      <span v-for="c in COLUMNS" :key="c.key" :class="c.key" role="columnheader">
                        <button :aria-label="`Order by ${c.label}`" type="button" @click="orderBy(c.key)">
                          {{ c.key === "name" ? dimension(by).label : c.label }}
                          <v-icon v-if="sort.key === c.key" :icon="sort.down ? 'mdi-arrow-down' : 'mdi-arrow-up'" size="14" />
                        </button>
                      </span>
                    </div>
                    <TransitionGroup name="slide">
                      <div v-for="g in shownGroups" :key="`${by}${g.key}`" class="g-row" role="row">
                        <span class="name" role="cell">
                          <button type="button" @click="drill(by, g.key)">{{ g.name }}</button>
                          <small>{{ g.note }}</small>
                        </span>
                        <span class="bar" role="cell">
                          <span class="stack" :title="barText(g)">
                            <i v-for="p in g.parts" :key="p.key" :class="{ hatch: p.key === 'unsure' }" :style="{ width: `${p.share}%`, background: p.color }" />
                          </span>
                        </span>
                        <span class="units" role="cell">{{ full(g.units) }}</span>
                        <span class="revenue" role="cell">{{ compact(g.revenue) }}</span>
                        <span class="cost" role="cell">{{ compact(g.cost) }}</span>
                        <span class="kept" :class="{ loss: g.kept.value < 0 }" role="cell">
                          <b>{{ say(g.kept, g.kept.value) }}</b>
                          <small v-if="g.kept.share !== null">{{ percent(g.kept.share) }} of sales</small>
                          <small v-if="g.kept.kind === 'part'">on {{ full(g.fullLines) }} of {{ full(g.lines) }} lines</small>
                        </span>
                        <span class="unit" role="cell">{{ g.kept.unit === null ? "" : say(g.kept, g.kept.unit, money) }}</span>
                        <span v-if="by === 'batch'" class="open" role="cell">
                          <button v-if="g.key" :aria-label="`Story of ${g.name}`" title="See its full story" type="button" @click="openStory(g.key)"><v-icon icon="mdi-book-open-page-variant" size="20" /></button>
                        </span>
                      </div>
                    </TransitionGroup>
                  </div>
                  <button v-if="groups.length > shownGroups.length" class="link more" type="button" @click="limit += 40">Show more of {{ groups.length }}</button>
                  <p class="key">
                    <span v-for="(l, i) in LAYERS" :key="l.key"><i :style="{ background: PALETTE[i] }" />{{ l.label }}</span>
                    <span><i :style="{ background: LEFT }" />Margin</span>
                    <span><i class="hatch" />Left, costs missing</span>
                    <span>Margin is after the cost of any bread given out.</span>
                  </p>
                </template>

                <template v-else>
                  <p class="foot chart-note">{{ chartNote }}</p>
                  <v-chart :key="view" :aria-label="`${heading}. ${chartNote}`" autoresize :class="['big', view]" :option="chartOption" role="img" @click="chartClick" />
                </template>
              </template>
            </section>
          </div>
        </div>
      </template>
    </div>
  </div>
</template>

<script setup>
import { computed, onMounted, reactive, ref, watch } from "vue";
import { useStore } from "vuex";
import moment from "moment";
import { use } from "echarts/core";
import { CanvasRenderer } from "echarts/renderers";
import { BarChart, SankeyChart, ScatterChart } from "echarts/charts";
import { GridComponent, LegendComponent, TooltipComponent } from "echarts/components";
import VChart from "vue-echarts";
import { PALETTE } from "@/components/dashboard/charts";
import { compact, dayLabel, full, shiftDay } from "@/components/dashboard/dashboard";
import DateField from "@/components/shared/DateField.vue";
import { dayColumns, earnersMap, LEFT, moneyFlow } from "./margin/charts";
import LineList from "./margin/LineList.vue";
import {
  dimension, DIMENSIONS, download, kept, LAYERS, matches, money, nameOf, percent, positions, say, sumLines,
} from "./margin/margin";
import MarginReceipt from "./margin/MarginReceipt.vue";
import ProductionStory from "./margin/ProductionStory.vue";

use([CanvasRenderer, BarChart, SankeyChart, ScatterChart, GridComponent, LegendComponent, TooltipComponent]);

const VIEWS = [
  { key: "table", label: "Ranking", icon: "mdi-format-list-numbered" },
  { key: "flow", label: "Money flow", icon: "mdi-chart-sankey" },
  { key: "map", label: "Best and worst", icon: "mdi-chart-bubble" },
  { key: "days", label: "Over time", icon: "mdi-chart-bar-stacked" },
];
const COLUMNS = [
  { key: "name", label: "Name" },
  { key: "bar", label: "Where each shilling went" },
  { key: "units", label: "Units" },
  { key: "revenue", label: "Sales" },
  { key: "cost", label: "Known cost" },
  { key: "kept", label: "Margin" },
  { key: "unit", label: "Per unit" },
];
const STALE_DAYS = 3;
const MAX_DAYS = 366;

const store = useStore();
const data = ref(null);
const loading = ref(false);
const error = ref("");
const saving = ref("");

// ── Period ───────────────────────────────────────────────────────────
const today = moment().format("YYYY-MM-DD");
const anchor = ref(today);
const stale = computed(() => anchor.value !== today);
const basis = ref("sold");
const period = ref("30");
const custom = reactive({ from: "", to: "" });
const customOpen = ref(false);
const customError = ref("");
const presets = computed(() => [
  { key: "1", label: stale.value ? "Last day" : "Today" },
  { key: "7", label: "7 days" },
  { key: "30", label: "30 days" },
  { key: "month", label: stale.value ? dayLabel(anchor.value).split(" ")[1] : "This month" },
  { key: "year", label: stale.value ? anchor.value.slice(0, 4) : "This year" },
]);

function dates() {
  const end = anchor.value;
  if (period.value === "month") return { from: `${end.slice(0, 7)}-01`, to: end };
  if (period.value === "year") return { from: `${end.slice(0, 4)}-01-01`, to: end };
  if (period.value === "custom") {
    const iso = (v) => moment(v, "DD/MM/YYYY").format("YYYY-MM-DD");
    return { from: iso(custom.from), to: iso(custom.to) };
  }
  return { from: shiftDay(end, 1 - Number(period.value)), to: end };
}
function choose(key) {
  period.value = key;
  load();
}
function setBasis(key) {
  basis.value = key;
  if (key === "baked" && !trail.value.length) by.value = "batch";
  load();
}
function applyCustom() {
  const a = moment(custom.from, "DD/MM/YYYY", true);
  const b = moment(custom.to, "DD/MM/YYYY", true);
  if (!a.isValid() || !b.isValid()) customError.value = "Choose both dates.";
  else if (b.isBefore(a)) customError.value = "The start date must be before the end date.";
  else if (b.diff(a, "days") >= MAX_DAYS) customError.value = "Choose one year or less.";
  else {
    customError.value = "";
    customOpen.value = false;
    choose("custom");
  }
}

let request = 0;
async function load() {
  const mine = ++request;
  loading.value = true;
  error.value = "";
  try {
    const res = await fetch(`/reports/margin/lines?${new URLSearchParams({ ...dates(), basis: basis.value })}`);
    const body = await res.json();
    if (mine !== request) return;
    if (!res.ok) throw new Error(body.error);
    // Nothing entered lately: open on the last recorded days, not on zeros.
    if (!data.value && !stale.value && body.latest && body.latest < shiftDay(today, -STALE_DAYS)) {
      anchor.value = body.latest;
      await load();
      return;
    }
    // Reasons are numbered per response, so that step cannot be carried over.
    trail.value = trail.value.filter((f) => f.dim !== "reasons");
    data.value = body;
  } catch (err) {
    if (mine !== request) return;
    console.error("Cost and margin report failed:", err);
    error.value = err instanceof TypeError || !err.message ? "The report could not be loaded. Check your connection." : err.message;
  } finally {
    if (mine === request) loading.value = false;
  }
}
onMounted(load);

const rangeText = computed(() => {
  const { from, to } = data.value;
  if (from === to) return dayLabel(from, { withWeekday: true, withYear: true });
  return `${dayLabel(from, { withYear: from.slice(0, 4) !== to.slice(0, 4) })} to ${dayLabel(to, { withYear: true })}`;
});

// ── Drilling ─────────────────────────────────────────────────────────
const trail = ref([]);
const by = ref("product");
const view = ref("table");
const lineOrder = ref("new");
const at = computed(() => positions(data.value.columns));
const lines = computed(() =>
  data.value ? data.value.lines.filter((l) => trail.value.every((f) => matches(l, at.value, f))) : [],
);
const totals = computed(() => sumLines(lines.value, at.value));
const labelOf = (dim, key) => nameOf(data.value, dim, key);

const spread = computed(() =>
  Object.fromEntries(DIMENSIONS.map((d) => [d.key, new Set(lines.value.map((l) => l[at.value[d.key]]))])),
);
const used = (key) => trail.value.some((f) => f.dim === key);
/** A dimension nobody has filled in has nothing to break down by. */
const isBlank = (key) => spread.value[key].size === 1 && spread.value[key].has(0);
const usable = computed(() =>
  DIMENSIONS.filter((d) => !used(d.key) && !isBlank(d.key) && !(d.key === "month" && spread.value.month.size < 2)),
);
const blank = computed(() => (lines.value.length ? DIMENSIONS.filter((d) => !used(d.key) && isBlank(d.key)).map((d) => d.label) : []));

/** The next question a manager would ask, skipping any with one answer. */
function nextStep() {
  const step = ["product", "outlet", "batch", "day"].find((k) => !used(k) && spread.value[k].size > 1);
  by.value = step || "lines";
}
function drill(dim, value) {
  trail.value = [...trail.value.filter((f) => f.dim !== dim), { dim, value }];
  if (by.value === "lines") return;
  if (dim === "reasons" ? used(by.value) : true) nextStep();
}
function backTo(n) {
  const from = trail.value[n];
  trail.value = trail.value.slice(0, n);
  if (from && from.dim !== "reasons") by.value = from.dim;
}
function drop(i) {
  trail.value = trail.value.filter((_, n) => n !== i);
}
function showLines(order) {
  lineOrder.value = order;
  by.value = "lines";
}
// Another period can make the current breakdown meaningless.
watch(usable, (list) => {
  if (by.value !== "lines" && list.length && !list.some((d) => d.key === by.value)) nextStep();
});

const receiptTitle = computed(() => {
  const last = trail.value[trail.value.length - 1];
  if (!last) return "Everything";
  return last.dim === "reasons" ? "Lines missing a cost" : labelOf(last.dim, last.value);
});
const batchInTrail = computed(() => trail.value.find((f) => f.dim === "batch")?.value || null);

const gaps = computed(() => {
  const counts = new Map();
  for (const l of lines.value) for (const i of l[at.value.reasons]) counts.set(i, (counts.get(i) || 0) + 1);
  return [...counts].map(([index, n]) => ({ index, lines: n, reason: data.value.reasons[index] })).sort((a, b) => b.lines - a.lines);
});

// ── A production's story ─────────────────────────────────────────────
const storyId = ref(null);
let returnTo = 0;
function openStory(id) {
  returnTo = window.scrollY;
  storyId.value = id;
  window.scrollTo({ top: 0 });
}
function closeStory() {
  storyId.value = null;
  requestAnimationFrame(() => window.scrollTo({ top: returnTo }));
}

// ── Finding one thing ────────────────────────────────────────────────
const found = ref(null);
const findable = computed(() =>
  ["batch", "product", "outlet", "driver", "route", "customer", "shift", "oven"].flatMap((dim) =>
    [...new Set(data.value.lines.map((l) => l[at.value[dim]]))]
      .filter(Boolean)
      .map((value) => ({ value: `${dim}${value}`, dim, id: value, title: labelOf(dim, value), kind: dimension(dim).label }))),
);
function goTo(item) {
  if (!item) return;
  trail.value = [];
  drill(item.dim, item.id);
  requestAnimationFrame(() => (found.value = null));
}

// ── Groups ───────────────────────────────────────────────────────────
const productionsOf = computed(() => {
  const map = new Map();
  for (const p of data.value?.productions || []) {
    if (!map.has(p.batch_id)) map.set(p.batch_id, []);
    map.get(p.batch_id).push(p);
  }
  return map;
});

function noteFor(dim, key, t) {
  if (dim === "batch" && key) {
    const own = productionsOf.value.get(key) || [];
    const when = own[0]?.produced_at;
    const sold = basis.value === "baked" && !trail.value.length
      ? `, ${full(t.units)} of ${full(own.reduce((n, p) => n + p.made, 0))} gone`
      : "";
    return `Baked ${when ? dayLabel(when.slice(0, 10)) : "date not known"}${sold}`;
  }
  const given = t.units - t.sold;
  return `${full(t.lines)} ${t.lines === 1 ? "line" : "lines"}${given && dim !== "kind" ? `, ${full(given)} given out` : ""}`;
}

/** Each shilling of sales, cut into its costs. Give-outs earn none, so theirs is all cost. */
function parts(t, k) {
  const whole = Math.max(t.revenue, t.cost, 1);
  const list = t.layers.map((l, i) => ({ key: l.key, color: PALETTE[i], share: ((l.amount || 0) / whole) * 100 }));
  if (t.left > 0) list.push(k.kind === "exact"
    ? { key: "margin", color: LEFT, share: (t.left / whole) * 100 }
    : { key: "unsure", color: undefined, share: (t.left / whole) * 100 });
  return list.filter((p) => p.share > 0);
}

const sort = reactive({ key: "revenue", down: true });
const limit = ref(40);
const inTime = computed(() => by.value === "day" || by.value === "month");
watch(by, () => {
  limit.value = 40;
  // Days read as a calendar, everything else as a ranking.
  sort.key = inTime.value ? "name" : "revenue";
  sort.down = !inTime.value;
});
function orderBy(key) {
  if (key === "bar") key = "share";
  if (sort.key === key) sort.down = !sort.down;
  else Object.assign(sort, { key, down: key !== "name" });
}

function groupBy(dim) {
  const map = new Map();
  for (const l of lines.value) {
    const k = l[at.value[dim]];
    if (!map.has(k)) map.set(k, []);
    map.get(k).push(l);
  }
  // Baked but never sold is the most important thing to notice, so those
  // productions are listed although they have no lines.
  if (dim === "batch" && basis.value === "baked" && !trail.value.length) {
    for (const id of productionsOf.value.keys()) if (!map.has(id)) map.set(id, []);
  }
  return [...map].map(([key, own]) => {
    const t = sumLines(own, at.value);
    const k = kept(t);
    return { ...t, key, name: labelOf(dim, key), short: dim === "day" ? dayLabel(key) : labelOf(dim, key), note: noteFor(dim, key, t), kept: k, parts: parts(t, k) };
  });
}
const groups = computed(() => {
  if (!data.value || by.value === "lines") return [];
  const value = {
    name: (g) => (inTime.value ? g.key : g.name),
    units: (g) => g.units, revenue: (g) => g.revenue, cost: (g) => g.cost,
    kept: (g) => g.kept.value ?? -Infinity, share: (g) => g.kept.share ?? -Infinity, unit: (g) => g.kept.unit ?? -Infinity,
  }[sort.key];
  return groupBy(by.value).sort((a, b) => {
    const [x, y] = [value(a), value(b)];
    const order = typeof x === "string" ? x.localeCompare(y, "en", { numeric: true }) : x === y ? 0 : x - y;
    return sort.down ? -order : order;
  });
});
const shownGroups = computed(() => groups.value.slice(0, limit.value));
const heading = computed(() => {
  const n = groups.value.length;
  return n === 1 ? `1 ${dimension(by.value).label.toLowerCase()}` : `${full(n)} ${dimension(by.value).many}`;
});
const barText = (g) =>
  [...g.layers.map((l) => `${l.label}: ${l.amount === null ? "not known" : full(l.amount)}`), `Left: ${full(g.left)}`].join("\n");

// ── Charts ───────────────────────────────────────────────────────────
const dayRows = computed(() => {
  const dim = spread.value.day.size > 92 ? "month" : "day";
  return { dim, rows: groupBy(dim).sort((a, b) => a.key.localeCompare(b.key)) };
});
const chartNote = computed(() => ({
  flow: `Sales by ${dimension(by.value).label.toLowerCase()} on the left, and the costs that took them on the right. Tap a name to drill in.`,
  map: "Further right sells more. Higher has a bigger margin. A bigger circle is more units. Tap one to drill in.",
  days: "Each column is that day's sales, split into what it cost and what was left. Tap one to drill in.",
}[view.value]));
const chartOption = computed(() => {
  if (view.value === "flow") return moneyFlow({ groups: groups.value, totals: totals.value, sure: kept(totals.value).kind === "exact" });
  if (view.value === "map") return earnersMap({ groups: groups.value });
  return dayColumns(dayRows.value);
});
function chartClick(e) {
  if (view.value === "days") drill(dayRows.value.dim, dayRows.value.rows[e.dataIndex].key);
  else if (view.value === "map") drill(by.value, e.data.g.key);
  else if (e.dataType === "node" && e.data.group !== undefined && e.data.group !== null) drill(by.value, e.data.group);
}

// ── What stands out ──────────────────────────────────────────────────
const MIN_SHARE = 0.01;
const insights = computed(() => {
  const list = [];
  const t = totals.value;
  if (!t.lines) return list;

  if (!used("product")) {
    // Tiny sellers swing wildly, so they are left out of best and worst.
    const products = groupBy("product").filter((g) => g.kept.share !== null && g.revenue >= t.revenue * MIN_SHARE);
    products.sort((a, b) => b.kept.share - a.kept.share);
    if (products.length > 1) {
      const best = products[0];
      const worst = products[products.length - 1];
      const marginText = (g) => (g.kept.value < 0
        ? `Loses ${money(-g.kept.unit)}${g.kept.kind === "most" ? " or more" : ""} on each one, counting bread given out.`
        : `Margin is ${g.kept.kind === "most" ? "at most " : ""}${percent(g.kept.share)} of its sales, ${money(g.kept.unit)} on each one.`);
      list.push({ icon: "mdi-trophy-outline", tone: "good", title: `${best.name} has the best margin`, text: marginText(best), go: () => drill("product", best.key) });
      list.push({ icon: "mdi-arrow-down-bold-circle-outline", tone: "bad", title: worst.kept.value < 0 ? `${worst.name} loses money` : `${worst.name} has the lowest margin`, text: marginText(worst), go: () => drill("product", worst.key) });
    }
  }

  const cheap = lines.value.filter((l) => l[at.value.kind] === "SALE" && l[at.value.revenue] < LAYERS.reduce((n, { key }) => n + (l[at.value[key]] || 0), 0));
  if (cheap.length) {
    const lost = -sumLines(cheap, at.value).left;
    list.push({
      icon: "mdi-cash-remove", tone: "bad", title: `${full(cheap.length)} ${cheap.length === 1 ? "sale" : "sales"} below cost`,
      text: `Sold for less than their known cost, losing at least TSh ${full(lost)}.`, go: () => showLines("worst"),
    });
  }

  const gifts = groupBy("kind").filter((g) => g.key !== "SALE").sort((a, b) => b.cost - a.cost);
  if (gifts.length && !used("kind")) {
    const cost = gifts.reduce((n, g) => n + g.cost, 0);
    list.push({
      icon: "mdi-gift-outline", tone: "", title: `TSh ${compact(cost)} given out`,
      text: `${full(gifts.reduce((n, g) => n + g.units, 0))} units at cost. Mostly ${gifts[0].name.replace("Given out: ", "").toLowerCase()}.`,
      go: () => drill("kind", gifts[0].key),
    });
  }

  const odd = dearest();
  if (odd) {
    list.push({
      icon: "mdi-sack", tone: "", title: `${odd.name} cost more than usual once`,
      text: `${money(odd.each)} of ingredients each in the production of ${dayLabel(odd.day)}, usually ${money(odd.usual)}.`,
      go: () => openStory(odd.batch),
    });
  }
  return list.slice(0, 4);
});

/** The production whose ingredients per unit strayed furthest above normal. */
function dearest() {
  const ids = new Set(lines.value.map((l) => l[at.value.production]));
  const byProduct = new Map();
  for (const p of data.value.productions) {
    if (!ids.has(p.id) || p.made < 50 || !p.ingredients || !p.produced_at) continue;
    if (!byProduct.has(p.product_id)) byProduct.set(p.product_id, []);
    byProduct.get(p.product_id).push({ name: p.product_name, batch: p.batch_id, day: p.produced_at.slice(0, 10), made: p.made, each: p.ingredients / p.made });
  }
  let worst = null;
  for (const rows of byProduct.values()) {
    if (rows.length < 4) continue;
    rows.sort((a, b) => a.each - b.each);
    const usual = rows[Math.floor(rows.length / 2)].each;
    const top = rows[rows.length - 1];
    const extra = (top.each - usual) * top.made;
    if (top.each > usual * 1.08 && (!worst || extra > worst.extra)) worst = { ...top, usual, extra };
  }
  return worst;
}

// ── Downloads ────────────────────────────────────────────────────────
async function save(format) {
  saving.value = format;
  try {
    const { from, to } = data.value;
    const filters = Object.fromEntries(trail.value.map((f) => [f.dim, f.value]));
    await download({ from, to, basis: data.value.basis, group: by.value, format, filters: JSON.stringify(filters) },
      `cost-and-margin-${by.value}-${from}-to-${to}.${format}`);
  } catch (err) {
    store.commit("setMessage", { type: "error", text: err.message });
  } finally {
    saving.value = "";
  }
}
</script>

<style scoped src="./margin/margin.css"></style>
<style scoped src="./margin/report.css"></style>
