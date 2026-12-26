<template>
  <!-- The sum behind the page, printed like a till receipt. It always adds up. -->
  <section :aria-label="`Receipt for ${title}`" class="receipt">
    <div class="paper">
      <header>
        <p class="shop">Cost &amp; Margin</p>
        <h2>{{ title }}</h2>
        <p>{{ subtitle }}</p>
      </header>

      <div class="switch" role="group">
        <button :aria-pressed="!each" type="button" @click="each = false">Everything</button>
        <button :aria-pressed="each" type="button" @click="each = true">One unit</button>
      </div>

      <div class="item head">
        <span>Sales<small>{{ full(totals.units) }} units, {{ full(totals.lines) }} lines</small></span>
        <b><CountUp :format="show" :value="part(totals.revenue)" /></b>
      </div>

      <div v-for="(l, i) in totals.layers" :key="l.key" class="cost">
        <button :aria-expanded="open === l.key" class="item" type="button" @click="open = open === l.key ? null : l.key">
          <span>
            <i :style="{ background: PALETTE[i] }" />{{ l.label }}
            <v-icon :icon="open === l.key ? 'mdi-chevron-up' : 'mdi-chevron-down'" size="16" />
            <small v-if="l.lines < totals.lines">{{ l.lines ? `known on ${full(l.lines)} of ${full(totals.lines)} lines` : "not recorded" }}</small>
          </span>
          <b v-if="l.amount !== null">{{ l.amount ? "−" : "" }}<CountUp :format="show" :value="part(l.amount)" /></b>
          <b v-else class="unknown">?</b>
        </button>
        <v-expand-transition>
          <div v-if="open === l.key" class="how">
            <p>{{ LAYERS[i].how }}</p>
            <ul v-if="gapsOf(l).length">
              <li v-for="g in gapsOf(l)" :key="g.index">
                <button type="button" @click="$emit('gap', g.index)">{{ full(g.lines) }} lines: {{ g.text }}</button>
                <small>{{ fixFor(g.reason) }}</small>
              </li>
            </ul>
          </div>
        </v-expand-transition>
      </div>

      <div class="total" :class="tone">
        <span>{{ result.kind === "exact" ? (totals.left < 0 ? "Loss" : "Margin") : "Left so far" }}</span>
        <b><CountUp :format="show" :value="part(totals.left)" /></b>
      </div>
      <p class="verdict">{{ verdict }}</p>
    </div>
  </section>
</template>

<script setup>
import { computed, ref } from "vue";
import { PALETTE } from "@/components/dashboard/charts";
import CountUp from "@/components/dashboard/CountUp.vue";
import { full } from "@/components/dashboard/dashboard";
import { fixFor, kept, LAYERS, money, percent } from "./margin";

const props = defineProps({
  title: { type: String, required: true },
  subtitle: { type: String, default: "" },
  totals: { type: Object, required: true },
  // [{ index, reason, lines }]
  gaps: { type: Array, default: () => [] },
});
defineEmits(["gap"]);

const each = ref(false);
const open = ref(null);
const show = (v) => (each.value ? money(v) : full(v));
const part = (v) => (each.value ? v / (props.totals.units || 1) : v);

const result = computed(() => kept(props.totals));
const tone = computed(() =>
  props.totals.left < 0 ? "loss" : result.value.kind === "exact" ? "sure" : "unsure",
);
const gapsOf = (l) =>
  props.gaps
    .filter((g) => g.reason.startsWith(`${l.label}:`))
    .map((g) => ({ ...g, text: g.reason.slice(l.label.length + 2) }));

const verdict = computed(() => {
  const r = result.value;
  const t = props.totals;
  if (r.kind === "none") return "Nothing was sold or given out.";
  if (r.kind === "exact") {
    return r.share === null ? "Nothing was earned here, so the whole cost is a loss."
      : `${percent(r.share)} of sales, before overheads. All five costs are known.`;
  }
  if (r.kind === "part") {
    return `${full(t.fullLines)} of ${full(t.lines)} lines have all five costs. Their margin is TSh ${full(r.value)}${r.share === null ? "" : `, ${percent(r.share)} of their sales`}.`;
  }
  return "The real margin is lower than this, because no line has all five costs recorded yet.";
});
</script>

<style scoped>
.receipt {
  filter: drop-shadow(0 2px 5px rgb(74 26 16 / 18%));
}

/* Torn along the bottom edge, like paper off a till roll. */
.paper {
  --tooth: 9px;
  padding: 22px 20px 34px;
  background: #fffdf8;
  color: var(--cocoa);
  border-radius: 6px 6px 0 0;
  mask:
    linear-gradient(#000 0 0) top / 100% calc(100% - var(--tooth)) no-repeat,
    conic-gradient(from 135deg at top, #0000, #000 1deg 89deg, #0000 90deg) bottom / calc(2 * var(--tooth)) var(--tooth) repeat-x;
}

header {
  text-align: center;
  padding-bottom: 14px;
  border-bottom: 2px dashed #dcc4a6;
}

.shop {
  font-size: 0.875rem;
  color: var(--soft);
}

h2 {
  font-size: 1.25rem;
  font-weight: 700;
  line-height: 1.3;
  overflow-wrap: anywhere;
}

header p:last-child {
  font-size: 0.875rem;
  color: var(--soft);
}

.switch {
  display: flex;
  margin: 14px 0 6px;
  padding: 3px;
  border-radius: 9px;
  background: #fbeedb;
}

.switch button {
  flex: 1;
  min-height: 32px;
  border-radius: 7px;
  font-size: 0.875rem;
}

.switch button[aria-pressed="true"] {
  background: #fff;
  font-weight: 700;
  box-shadow: 0 1px 3px rgb(74 26 16 / 20%);
}

.item {
  display: flex;
  justify-content: space-between;
  align-items: baseline;
  gap: 12px;
  width: 100%;
  padding: 9px 0;
  text-align: left;
  font-size: 0.9375rem;
}

.item b {
  font-variant-numeric: tabular-nums;
  white-space: nowrap;
}

.item.head {
  font-size: 1.0625rem;
  font-weight: 700;
}

.item small {
  display: block;
  font-size: 0.8125rem;
  font-weight: 400;
  color: var(--soft);
}

.item i {
  display: inline-block;
  width: 10px;
  height: 10px;
  margin-right: 8px;
  border-radius: 3px;
}

button.item:hover {
  background: #fdf3e4;
}

.unknown {
  color: #a86700;
}

.cost {
  border-top: 1px dotted #e2cdb2;
}

.how {
  padding: 2px 0 12px;
  font-size: 0.875rem;
  color: #5e3a2d;
}

.how ul {
  list-style: none;
  padding: 0;
  margin: 8px 0 0;
}

.how li + li {
  margin-top: 8px;
}

.how li button {
  text-align: left;
  color: #9c390b;
  font-weight: 700;
  text-decoration: underline;
  text-underline-offset: 3px;
}

.how small {
  display: block;
  font-size: 0.8125rem;
  color: var(--soft);
}

.total {
  display: flex;
  justify-content: space-between;
  align-items: baseline;
  gap: 12px;
  margin-top: 6px;
  padding-top: 14px;
  border-top: 2px dashed #dcc4a6;
  font-weight: 700;
  font-size: 1.0625rem;
}

.total b {
  font-size: 1.625rem;
  letter-spacing: -0.02em;
  font-variant-numeric: tabular-nums;
}

.total.sure b { color: #1f7359; }
.total.unsure b { color: #8a5a00; }
.total.loss b { color: #b3261e; }

.verdict {
  margin-top: 6px !important;
  font-size: 0.875rem;
  color: var(--soft);
}
</style>
