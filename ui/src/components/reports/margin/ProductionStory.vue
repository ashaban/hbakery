<template>
  <!-- One production, from its flour to its last loaf. -->
  <div class="story">
    <div class="story-bar">
      <button class="back" type="button" @click="$emit('back')">
        <v-icon icon="mdi-arrow-left" size="20" /> Back to the report
      </button>
      <span v-if="story" class="files">
        <button :disabled="!!saving" type="button" @click="save('xlsx')"><v-icon icon="mdi-file-excel" size="18" /> Excel</button>
        <button :disabled="!!saving" type="button" @click="save('pdf')"><v-icon icon="mdi-file-pdf-box" size="18" /> PDF</button>
      </span>
    </div>

    <p v-if="error" class="notice bad" role="alert">
      {{ error }} <button class="link" type="button" @click="load">Try again</button>
    </p>
    <div v-else-if="!story" class="waiting" role="status"><v-progress-circular color="#b94610" indeterminate /> Following this production</div>

    <template v-else>
      <section class="oven-door">
        <div>
          <p class="when">{{ bakedText }}</p>
          <h1>{{ story.batch_code }}</h1>
          <p>{{ madeBy }}</p>
        </div>
        <div :aria-label="fateText" class="tray" role="img">
          <div v-for="f in fate" :key="f.label" class="slice" :class="f.key" :style="{ flexGrow: f.units }" />
        </div>
        <ul class="fate">
          <li><b><CountUp :value="made" /></b> baked</li>
          <li v-for="f in fate" :key="f.key"><i :class="f.key" /><b><CountUp :value="f.units" /></b> {{ f.label }}, {{ percent((f.units / made) * 100) }}</li>
        </ul>
      </section>

      <div class="split">
        <div class="side">
          <MarginReceipt :gaps="gaps" :subtitle="picked ? story.batch_code : 'Everything sold or given out so far'" :title="picked ? picked.name : 'This production'" :totals="totals" @gap="showLines" />
        </div>

        <div class="main">
          <section class="panel">
            <h2>Has it paid for itself?</h2>
            <p class="lead">{{ paidText }}</p>
            <div class="payback">
              <span class="earned" :class="{ over: earned >= putIn }" :style="{ width: `${(earned / Math.max(earned, putIn, 1)) * 100}%` }" />
              <span class="needed" :style="{ left: `${(putIn / Math.max(earned, putIn, 1)) * 100}%` }" />
            </div>
            <p class="payback-key">
              <span>Sales so far <b>TSh {{ full(earned) }}</b></span>
              <span>Cost to bake all of it <b>TSh {{ full(putIn) }}</b></span>
            </p>
            <p v-if="unknownPutIn.length" class="foot">Not counted because it was not recorded: {{ unknownPutIn.join(" and ") }}. The real cost is higher.</p>
          </section>

          <section class="panel">
            <header>
              <h2>What it made</h2>
              <p>Tap a product to follow it through this page. What is kept is after bread given out.</p>
            </header>
            <div class="scroller">
              <table>
                <thead>
                  <tr>
                    <th>Product</th><th>Baked</th><th>Sold</th><th>Given out</th><th>In stock</th>
                    <th>Known cost each</th><th>Sold at</th><th>Kept, of sales</th>
                  </tr>
                </thead>
                <tbody>
                  <tr v-for="p in products" :key="p.id" :class="{ on: productId === p.id }">
                    <th scope="row"><button type="button" @click="productId = productId === p.id ? null : p.id">{{ p.name }}</button>
                      <small v-if="p.lost">{{ full(p.lost) }} damaged or rejected</small></th>
                    <td>{{ full(p.made) }}</td>
                    <td>{{ full(p.sold) }}</td>
                    <td>{{ full(p.given) }}</td>
                    <td>{{ full(p.remaining) }}</td>
                    <td>{{ p.each === null ? "Not known" : money(p.each) }}</td>
                    <td>{{ p.price === null ? "Not sold" : money(p.price) }}</td>
                    <td :class="{ loss: p.kept.share < 0 }">{{ p.kept.share === null ? (p.given ? "Only given out" : "Not sold") : say(p.kept, p.kept.share, percent) }}</td>
                  </tr>
                </tbody>
              </table>
            </div>
          </section>

          <section class="panel">
            <header>
              <h2>Where it went</h2>
              <p>Every unit{{ picked ? ` of ${picked.name}` : "" }}, by the place it ended up</p>
            </header>
            <v-chart aria-label="Units from this production by car or shop, and whether they were sold, given out or are still in stock" autoresize :option="flowOption" role="img" :style="{ height: `${Math.max(260, places.length * 54)}px` }" />
          </section>

          <div class="pair">
            <section class="panel">
              <header>
                <h2>How fast it moved</h2>
                <p>{{ speedText }}</p>
              </header>
              <v-chart v-if="days.length" aria-label="Units sold and given out per day" autoresize class="short" :option="speedOption" role="img" />
              <p v-else class="empty">Nothing has left yet.</p>
              <p v-if="leftEarly" class="foot warn"><v-icon color="#a86700" icon="mdi-alert" size="18" /> {{ leftEarly }}</p>
            </section>

            <section class="panel">
              <header>
                <h2>What went into it</h2>
                <p>TSh {{ full(ingredientTotal) }} of ingredients</p>
              </header>
              <ul class="bars">
                <li v-for="i in allIngredients ? ingredients : ingredients.slice(0, 7)" :key="i.name">
                  <span>{{ i.name }}<small>{{ i.quantity.toLocaleString("en-US", { maximumFractionDigits: 2 }) }} {{ i.unit }}</small></span>
                  <span class="track"><span :style="{ width: `${(i.cost / ingredients[0].cost) * 100}%` }" /></span>
                  <b>{{ full(i.cost) }}</b>
                </li>
              </ul>
              <button v-if="ingredients.length > 7" class="link" type="button" @click="allIngredients = !allIngredients">
                {{ allIngredients ? "Show fewer" : `Show all ${ingredients.length}` }}
              </button>
            </section>
          </div>

          <section class="panel">
            <header>
              <h2>Making and baking</h2>
              <p>The shift, the oven and what each was charged</p>
            </header>
            <div class="scroller">
              <table>
                <thead><tr><th>Product</th><th>Shift</th><th>Labour</th><th>Oven</th><th>Loads</th><th>Units a load</th><th>Minutes</th><th>Baking</th></tr></thead>
                <tbody>
                  <tr v-for="p in chosen" :key="p.id">
                    <th scope="row">{{ p.product_name }}</th>
                    <td>{{ p.labour?.basis === "PER_QUANTITY" ? "Piece work" : p.shift_name || "Not recorded" }}</td>
                    <td>{{ p.production_labour === null ? "Not known" : full(p.production_labour) }}</td>
                    <td>{{ p.oven_name || "Not recorded" }}</td>
                    <td>{{ p.bake_loads === null ? "" : full(p.bake_loads) }}</td>
                    <td>{{ p.bake_units_per_load === null ? "" : full(p.bake_units_per_load) }}</td>
                    <td>{{ p.bake_minutes === null ? "" : full(p.bake_minutes) }}</td>
                    <td>{{ p.baking === null ? "Not known" : full(p.baking) }}</td>
                  </tr>
                </tbody>
              </table>
            </div>
            <p v-if="story.staff.length" class="foot">Worked on it: {{ story.staff.map((s) => s.name).join(", ") }}.</p>
          </section>

          <section class="panel">
            <header>
              <h2>Its deliveries</h2>
              <p>{{ story.journeys.length }} {{ story.journeys.length === 1 ? "delivery" : "deliveries" }} carried bread from this production</p>
            </header>
            <div v-if="story.journeys.length" class="scroller">
              <table>
                <thead><tr><th>To</th><th>Day</th><th>Driver</th><th>Route</th><th>Units from here</th><th>All units</th><th>Cost each</th></tr></thead>
                <tbody>
                  <tr v-for="t in story.journeys" :key="t.id">
                    <th scope="row">{{ t.to_outlet }}</th>
                    <td>{{ dayLabel(t.day) }}</td>
                    <td>{{ t.driver_name || "Not recorded" }}</td>
                    <td>{{ t.route_name || (t.to_type === "CAR" ? "Not recorded" : "Shop") }}</td>
                    <td>{{ full(t.carried) }}</td>
                    <td>{{ full(t.units) }}</td>
                    <td>{{ t.cost === null || !t.units ? "Not known" : money(t.cost / t.units) }}</td>
                  </tr>
                </tbody>
              </table>
            </div>
          </section>

          <section ref="linesPanel" class="panel">
            <header>
              <h2>Every sale and give-out</h2>
              <p v-if="reason !== null">
                Missing: {{ story.reasons[reason] }}
                <button class="link" type="button" @click="reason = null">Show all</button>
              </p>
            </header>
            <LineList v-if="listed.length" :data="story" :lines="listed" @story="() => {}" />
            <p v-else class="empty">Nothing has been sold or given out from this production yet.</p>
          </section>
        </div>
      </div>
    </template>
  </div>
</template>

<script setup>
import { computed, nextTick, onMounted, ref } from "vue";
import { useStore } from "vuex";
import VChart from "vue-echarts";
import CountUp from "@/components/dashboard/CountUp.vue";
import { dayLabel, full, shiftDay } from "@/components/dashboard/dashboard";
import { sellThrough, unitFlow } from "./charts";
import LineList from "./LineList.vue";
import { download, kept, money, percent, positions, say, sumLines } from "./margin";
import MarginReceipt from "./MarginReceipt.vue";

const props = defineProps({ batchId: { type: Number, required: true } });
defineEmits(["back"]);

const store = useStore();
const story = ref(null);
const error = ref("");
const saving = ref("");
const productId = ref(null);
const reason = ref(null);
const linesPanel = ref(null);

async function load() {
  error.value = "";
  try {
    const res = await fetch(`/reports/margin/production/${props.batchId}`);
    const body = await res.json();
    if (!res.ok) throw new Error(body.error);
    story.value = body;
  } catch (err) {
    console.error("Production story failed:", err);
    error.value = err.message || "This production could not be loaded.";
  }
}
onMounted(load);

async function save(format) {
  saving.value = format;
  try {
    const filters = productId.value === null ? {} : { product: productId.value };
    await download({ production: props.batchId, group: format === "pdf" ? "product" : "lines", format, filters: JSON.stringify(filters) },
      `${story.value.batch_code}.${format}`);
  } catch (err) {
    store.commit("setMessage", { type: "error", text: err.message });
  } finally {
    saving.value = "";
  }
}

const at = computed(() => positions(story.value.columns));
const chosen = computed(() => story.value.productions.filter((p) => productId.value === null || p.product_id === productId.value));
const lines = computed(() => story.value.lines.filter((l) => productId.value === null || l[at.value.product] === productId.value));
const listed = computed(() => (reason.value === null ? lines.value : lines.value.filter((l) => l[at.value.reasons].includes(reason.value))));
const totals = computed(() => sumLines(lines.value, at.value));
const gaps = computed(() =>
  story.value.reasons
    .map((text, index) => ({ index, reason: text, lines: lines.value.filter((l) => l[at.value.reasons].includes(index)).length }))
    .filter((g) => g.lines),
);
async function showLines(index) {
  reason.value = index;
  await nextTick();
  linesPanel.value.scrollIntoView({ behavior: "smooth" });
}

const total = (list, key) => list.reduce((t, x) => t + (x[key] || 0), 0);
const made = computed(() => total(chosen.value, "made"));

const products = computed(() => {
  const ids = [...new Set(story.value.productions.map((p) => p.product_id))];
  return ids.map((id) => {
    const own = story.value.productions.filter((p) => p.product_id === id);
    const t = sumLines(story.value.lines.filter((l) => l[at.value.product] === id), at.value);
    return {
      id, name: own[0].product_name, made: total(own, "made"), remaining: total(own, "remaining"),
      lost: total(own, "damaged") + total(own, "reject"),
      sold: t.sold, given: t.units - t.sold,
      each: t.units ? t.cost / t.units : null,
      price: t.sold ? t.revenue / t.sold : null,
      kept: kept(t),
    };
  }).sort((a, b) => b.made - a.made);
});
const picked = computed(() => products.value.find((p) => p.id === productId.value));

const fate = computed(() => [
  { key: "sold", label: "sold", units: totals.value.sold },
  { key: "given", label: "given out", units: totals.value.units - totals.value.sold },
  { key: "stock", label: "still in stock", units: Math.max(0, total(chosen.value, "remaining")) },
].filter((f) => f.units > 0));
const fateText = computed(() => `${full(made.value)} baked: ${fate.value.map((f) => `${full(f.units)} ${f.label}`).join(", ")}`);

const bakedOn = computed(() => story.value.productions[0].produced_at);
const bakedText = computed(() =>
  bakedOn.value ? `Baked ${dayLabel(bakedOn.value.slice(0, 10), { withWeekday: true, withYear: true })} at ${bakedOn.value.slice(11)}` : "Not baked yet");
const madeBy = computed(() => {
  const shifts = [...new Set(story.value.productions.map((p) => p.shift_name).filter(Boolean))];
  const n = products.value.length;
  return `${n} ${n === 1 ? "product" : "products"}${shifts.length ? `, ${shifts.join(" and ")}` : ""}`;
});

// The whole bake is paid for up front, however little of it has sold.
const putIn = computed(() => total(chosen.value, "ingredients") + total(chosen.value, "production_labour") + total(chosen.value, "baking"));
const unknownPutIn = computed(() =>
  [["production_labour", "labour"], ["baking", "baking"]]
    .filter(([k]) => chosen.value.some((p) => p[k] === null)).map(([, name]) => name));
const earned = computed(() => totals.value.revenue);
const paidText = computed(() => {
  const gap = earned.value - putIn.value;
  const stock = total(chosen.value, "remaining");
  if (gap >= 0) return `Yes. Sales have covered the known cost of baking it, with TSh ${full(gap)} on top.`;
  return stock > 0
    ? `Not yet. It needs TSh ${full(-gap)} more, and ${full(stock)} units are still unsold.`
    : `No. It ended TSh ${full(-gap)} short, and nothing is left to sell.`;
});

const places = computed(() => {
  const map = new Map();
  const place = (id, name) => {
    if (!map.has(id)) map.set(id, { name, sold: 0, given: 0, stock: 0 });
    return map.get(id);
  };
  for (const l of lines.value) {
    const p = place(l[at.value.outlet], story.value.names.outlet[l[at.value.outlet]]);
    p[l[at.value.kind] === "SALE" ? "sold" : "given"] += l[at.value.qty];
  }
  for (const s of story.value.stock) {
    if (productId.value === null || s.product_id === productId.value) place(s.outlet_id, s.outlet).stock += Math.max(0, s.units);
  }
  // Two outlets can share a name, and the chart needs them kept apart.
  const list = [...map].map(([id, p]) => ({ id, ...p }));
  return list
    .map((p) => (list.filter((x) => x.name === p.name).length > 1 ? { ...p, name: `${p.name} (${p.id})` } : p))
    .sort((a, b) => b.sold + b.given + b.stock - a.sold - a.given - a.stock);
});
const flowOption = computed(() => unitFlow({ made: made.value, places: places.value }));

const days = computed(() => {
  if (!lines.value.length) return [];
  const dates = lines.value.map((l) => l[at.value.day]).sort();
  const last = dates[dates.length - 1];
  const map = new Map();
  // Quiet days are drawn too, unless a stray late sale would add months of them.
  const span = (Date.parse(last) - Date.parse(dates[0])) / 86400000;
  if (span <= 31) for (let d = dates[0]; d <= last; d = shiftDay(d, 1)) map.set(d, { label: dayLabel(d), sold: 0, given: 0 });
  else for (const d of new Set(dates)) map.set(d, { label: dayLabel(d), sold: 0, given: 0 });
  for (const l of lines.value) map.get(l[at.value.day])[l[at.value.kind] === "SALE" ? "sold" : "given"] += l[at.value.qty];
  return [...map].map(([day, d]) => ({ day, ...d }));
});
const speedOption = computed(() => sellThrough({ days: days.value }));
const speedText = computed(() => {
  let gone = 0;
  const i = days.value.findIndex((d) => (gone += d.sold + d.given) >= made.value * 0.9);
  const out = totals.value.units / (made.value || 1);
  if (i === -1) return `${percent(out * 100)} has left so far`;
  return i === 0 ? "Nine in every ten left on the first day" : `Nine in every ten had left by ${dayLabel(days.value[i].day)}`;
});

/** Bread cannot leave before it is baked, so one of the dates is wrong. */
const leftEarly = computed(() => {
  const baked = bakedOn.value?.slice(0, 10);
  const early = baked ? days.value.filter((d) => d.day < baked && d.sold + d.given) : [];
  if (!early.length) return "";
  const units = early.reduce((n, d) => n + d.sold + d.given, 0);
  return `${full(units)} units are recorded as leaving before ${dayLabel(baked)}, the day this was baked. Check the baking date or the sales dates.`;
});

const allIngredients = ref(false);
const ingredients = computed(() => {
  const ids = new Set(chosen.value.map((p) => p.id));
  const map = new Map();
  for (const i of story.value.ingredients) {
    if (!ids.has(i.production_id)) continue;
    const row = map.get(i.name) || { ...i, quantity: 0, cost: 0 };
    row.quantity += i.quantity;
    row.cost += i.cost;
    map.set(i.name, row);
  }
  return [...map.values()].sort((a, b) => b.cost - a.cost);
});
const ingredientTotal = computed(() => total(ingredients.value, "cost"));
</script>

<style scoped src="./margin.css"></style>
<style scoped>
.story-bar {
  display: flex;
  justify-content: space-between;
  gap: 12px;
  margin-bottom: 14px;
}

.back {
  min-height: 40px;
  font-weight: 700;
  color: #9c390b;
}

.oven-door {
  padding: 26px 28px;
  border-radius: 18px;
  background: var(--crust);
  color: #fff8ec;
}

.oven-door h1 {
  font-size: clamp(1.5rem, 3.4vw, 2.5rem);
  font-weight: 700;
  line-height: 1.15;
  letter-spacing: -0.02em;
  overflow-wrap: anywhere;
}

.when {
  color: var(--cream);
}

/* The batch as one long loaf, cut by what became of it. */
.tray {
  display: flex;
  gap: 4px;
  height: 58px;
  margin: 20px 0 14px;
}

.slice {
  flex-basis: 0;
  min-width: 6px;
  transform-origin: left;
  animation: bake 0.9s cubic-bezier(0.22, 1, 0.36, 1) both;
  transition: flex-grow 0.7s cubic-bezier(0.22, 1, 0.36, 1);
}

.slice:first-child { border-radius: 30px 4px 4px 16px; }
.slice:last-child { border-radius: 4px 30px 16px 4px; }
.slice:only-child { border-radius: 30px 30px 16px 16px; }

.slice.sold, .fate i.sold { background: linear-gradient(#f1bd6c, #fbdfa8 60%); }
.slice.given, .fate i.given { background: #e58a4e; }
.slice.stock, .fate i.stock { background: repeating-linear-gradient(135deg, #8a3009 0 8px, #9f3c0c 8px 16px); }

@keyframes bake {
  from { transform: scaleX(0); }
}

.fate {
  display: flex;
  flex-wrap: wrap;
  gap: 6px 24px;
  list-style: none;
  padding: 0;
  margin: 0;
}

.fate b {
  font-size: 1.25rem;
}

.fate i {
  display: inline-block;
  width: 14px;
  height: 14px;
  margin-right: 7px;
  border-radius: 4px;
  vertical-align: -1px;
}

.payback {
  position: relative;
  height: 26px;
  margin: 14px 0 10px;
  border-radius: 8px;
  background: #f8e8d3;
}

.earned {
  display: block;
  height: 100%;
  border-radius: 8px;
  background: #c08a00;
  transition: width 1s cubic-bezier(0.22, 1, 0.36, 1);
}

.earned.over {
  background: #2f8f73;
}

.needed {
  position: absolute;
  top: -5px;
  bottom: -5px;
  width: 3px;
  margin-left: -2px;
  border-radius: 2px;
  background: var(--cocoa);
}

.payback-key {
  display: flex;
  flex-wrap: wrap;
  justify-content: space-between;
  gap: 4px 20px;
}

.bars {
  list-style: none;
  padding: 0;
  margin: 0;
}

.bars li {
  display: grid;
  grid-template-columns: minmax(0, 1.1fr) minmax(0, 1fr) 76px;
  align-items: center;
  gap: 12px;
  padding: 5px 0;
  font-size: 0.9375rem;
}

.bars small {
  display: block;
  font-size: 0.8125rem;
  color: var(--soft);
}

.bars b {
  text-align: right;
  font-variant-numeric: tabular-nums;
}

.track span {
  display: block;
  height: 10px;
  min-width: 2px;
  border-radius: 0 4px 4px 0;
  background: var(--crust);
  transition: width 0.8s cubic-bezier(0.22, 1, 0.36, 1);
}

@media (max-width: 700px) {
  .oven-door {
    padding: 20px 16px;
  }
}
</style>
