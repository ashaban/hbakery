<template>
  <!-- The bottom of every drill: single sales, each with its arithmetic. -->
  <div>
    <div class="tools">
      <label>
        Order by
        <select v-model="order">
          <option v-for="o in ORDERS" :key="o.key" :value="o.key">{{ o.label }}</option>
        </select>
      </label>
      <span>{{ full(lines.length) }} lines. Open one to see how its cost was worked out.</span>
    </div>

    <ul class="lines">
      <li v-for="l in shown" :key="l[at.id]" :class="{ open: openId === l[at.id] }">
        <button :aria-expanded="openId === l[at.id]" class="row" type="button" @click="openId = openId === l[at.id] ? null : l[at.id]">
          <span class="what">
            <strong>{{ full(l[at.qty]) }} {{ name("product", l) }}</strong>
            <small>{{ dayLabel(l[at.day], { withWeekday: true }) }}, {{ name("outlet", l) }}{{ l[at.kind] === "SALE" ? "" : `. ${name("kind", l)}` }}{{ l[at.customer] ? `, ${name("customer", l)}` : "" }}</small>
          </span>
          <span class="num"><small>Sales</small>{{ money(l[at.revenue]) }}</span>
          <span class="num"><small>Known cost</small>{{ money(costOf(l)) }}</span>
          <span class="num" :class="{ loss: leftOf(l) < 0 }">
            <small>{{ l[at.reasons].length ? "At most" : "Margin" }}</small>{{ money(leftOf(l)) }}
          </span>
          <v-icon :icon="openId === l[at.id] ? 'mdi-chevron-up' : 'mdi-chevron-down'" size="20" />
        </button>

        <v-expand-transition>
          <div v-if="openId === l[at.id]" class="trace">
            <p>
              Sold at {{ money(l[at.price]) }} each.
              Made in <button type="button" @click="$emit('story', l[at.batch])">{{ name("batch", l) }}</button>,
              {{ quality(l) }} quality{{ l[at.sale] ? `, sale number ${l[at.sale]}` : "" }}.
            </p>
            <dl>
              <div v-for="(s, i) in explain(l)" :key="s.label">
                <dt><i :style="{ background: PALETTE[i] }" />{{ s.label }}</dt>
                <dd>{{ s.text }}<small v-if="s.fix">{{ s.fix }}</small></dd>
                <b>{{ s.amount === null ? "Not known" : money(s.amount) }}</b>
              </div>
            </dl>
          </div>
        </v-expand-transition>
      </li>
    </ul>
    <button v-if="shown.length < lines.length" class="more" type="button" @click="limit += 50">
      Show {{ Math.min(50, lines.length - shown.length) }} more of {{ full(lines.length) }}
    </button>
  </div>
</template>

<script setup>
import { computed, ref, watch } from "vue";
import { PALETTE } from "@/components/dashboard/charts";
import { dayLabel, full } from "@/components/dashboard/dashboard";
import { fixFor, LAYERS, money, nameOf, positions } from "./margin";

const props = defineProps({
  data: { type: Object, required: true },
  lines: { type: Array, required: true },
  first: { type: String, default: "new" },
});
defineEmits(["story"]);

const at = computed(() => positions(props.data.columns));
const name = (dim, l) => nameOf(props.data, dim, l[at.value[dim]]);
const quality = (l) => name("quality", l).toLowerCase();
const costOf = (l) => LAYERS.reduce((t, { key }) => t + (l[at.value[key]] || 0), 0);
const leftOf = (l) => l[at.value.revenue] - costOf(l);

const ORDERS = [
  { key: "new", label: "Newest first", by: (a, b) => (a[at.value.day] < b[at.value.day] ? 1 : a[at.value.day] > b[at.value.day] ? -1 : b[at.value.id] - a[at.value.id]) },
  { key: "worst", label: "Worst earners first", by: (a, b) => leftOf(a) / a[at.value.qty] - leftOf(b) / b[at.value.qty] },
  { key: "big", label: "Biggest sales first", by: (a, b) => b[at.value.revenue] - a[at.value.revenue] },
];
const order = ref(props.first);
watch(() => props.first, (v) => (order.value = v));
const limit = ref(50);
watch(() => props.lines, () => (limit.value = 50));
const openId = ref(null);
const shown = computed(() =>
  [...props.lines].sort(ORDERS.find((o) => o.key === order.value).by).slice(0, limit.value),
);

const productions = computed(() => new Map(props.data.productions.map((p) => [p.id, p])));
const transfers = computed(() => new Map(props.data.transfers.map((t) => [t.id, t])));

/** Each cost as the sum that produced it, or the reason there is none. */
function explain(l) {
  const a = at.value;
  const p = productions.value.get(l[a.production]);
  const t = transfers.value.get(l[a.transfer]);
  const qty = l[a.qty];
  const shared = (total, what) =>
    `${what} cost ${money(total)} and it made ${full(p.made)}, so ${money(total / p.made)} each × ${full(qty)}`;
  const words = {
    ingredients: () => shared(p.ingredients, "The ingredients for this production"),
    production_labour: () => shared(p.production_labour, p.labour?.basis === "PER_QUANTITY" ? "Piece work on this production" : "This production's share of the shift"),
    baking: () => shared(p.baking, p.oven_name ? `Baking in ${p.oven_name}` : "Baking"),
    delivery: () => (t && t.cost !== null
      ? `Delivery ${t.id} on ${dayLabel(t.day)}${t.driver_name ? ` with ${t.driver_name}` : ""} cost ${money(t.cost)} for ${full(t.units)} units`
      : "Sold where it was made, so it never travelled"),
    selling: () => `The day's selling pay at ${name("outlet", l)} came to ${money(l[a.selling] / qty)} for each unit sold`,
  };
  return LAYERS.map(({ key, label }) => {
    const amount = l[a[key]];
    if (amount !== null) {
      // A figure the production or delivery cannot explain is still the
      // engine's figure, so it is shown without inventing a sum for it.
      const known = !["ingredients", "production_labour", "baking"].includes(key) || (p?.made && p[key] !== null);
      return { label, amount, text: known ? words[key]() : `${money(amount / qty)} each × ${full(qty)}` };
    }
    const reason = l[a.reasons].map((i) => props.data.reasons[i]).find((r) => r.startsWith(`${label}:`)) || "";
    return { label, amount, text: reason.slice(label.length + 2) || "Not recorded", fix: fixFor(reason) };
  });
}
</script>

<style scoped>
.tools {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px 18px;
  margin-bottom: 10px;
  font-size: 0.875rem;
  color: var(--soft);
}

select {
  margin-left: 6px;
  padding: 7px 10px;
  border-radius: 8px;
  background: #fdf1e1;
  color: var(--cocoa);
  font-weight: 500;
  appearance: auto;
}

.lines {
  list-style: none;
  padding: 0;
  margin: 0;
}

.lines > li {
  border-top: 1px solid var(--line);
}

.lines > li.open {
  background: #fdf8f0;
}

.row {
  display: grid;
  grid-template-columns: minmax(0, 1fr) 100px 100px 100px 20px;
  align-items: center;
  gap: 12px;
  width: 100%;
  padding: 9px 8px;
  text-align: left;
}

.row:hover {
  background: #fdf3e4;
}

.what strong {
  font-weight: 700;
}

.row small {
  display: block;
  font-size: 0.8125rem;
  color: var(--soft);
  font-weight: 400;
}

.num {
  text-align: right;
  font-weight: 500;
  font-variant-numeric: tabular-nums;
}

.num.loss {
  color: #b3261e;
}

.trace {
  padding: 4px 14px 16px;
  font-size: 0.9375rem;
}

.trace p button,
.more {
  color: #9c390b;
  font-weight: 700;
  text-decoration: underline;
  text-underline-offset: 3px;
}

.trace dl {
  margin-top: 10px;
}

.trace dl > div {
  display: grid;
  grid-template-columns: 158px minmax(0, 1fr) auto;
  gap: 12px;
  padding: 7px 0;
  border-top: 1px dotted #e2cdb2;
}

.trace dt {
  font-weight: 500;
}

.trace dd small {
  display: block;
  font-size: 0.8125rem;
  color: var(--soft);
}

.trace i {
  display: inline-block;
  width: 10px;
  height: 10px;
  margin-right: 8px;
  border-radius: 3px;
}

.trace b {
  font-variant-numeric: tabular-nums;
}

.more {
  margin-top: 14px;
}

@media (max-width: 700px) {
  .row {
    grid-template-columns: 1fr 1fr 1fr 20px;
    gap: 4px 8px;
  }

  .what {
    grid-column: 1 / 4;
  }

  .row > .v-icon {
    grid-column: 4;
    grid-row: 1;
  }

  .num {
    text-align: left;
  }

  .trace dl > div {
    grid-template-columns: minmax(0, 1fr) auto;
  }

  .trace dd {
    grid-column: 1 / 3;
    grid-row: 2;
  }
}
</style>
