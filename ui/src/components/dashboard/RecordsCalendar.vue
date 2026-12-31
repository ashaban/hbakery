<template>
  <!-- Which days still need sales or baking typed in. -->
  <div class="records">
    <div ref="strip" aria-label="Months" class="months" role="group">
      <button
        v-for="m in months"
        :key="m.key"
        :aria-label="`${m.name} ${m.key.slice(0, 4)}: ${m.done} of ${m.judged} days complete`"
        :aria-pressed="m.key === month"
        type="button"
        @click="show(m.key)"
      >
        <span class="month-bar"><span :style="{ height: `${m.judged ? (m.done / m.judged) * 100 : 0}%` }" /></span>
        {{ m.name.slice(0, 3) }}
      </button>
    </div>

    <div class="month-head">
      <v-btn aria-label="Month before" :disabled="at === 0" icon="mdi-chevron-left" size="small" variant="text" @click="show(months[at - 1].key)" />
      <strong aria-live="polite">{{ current.name }} {{ month.slice(0, 4) }}</strong>
      <v-btn aria-label="Month after" :disabled="at === months.length - 1" icon="mdi-chevron-right" size="small" variant="text" @click="show(months[at + 1].key)" />
    </div>

    <div aria-hidden="true" class="week-names"><span v-for="w in WEEKDAYS" :key="w">{{ w }}</span></div>
    <div class="days">
      <span v-for="n in weekday(`${month}-01`)" :key="`gap${n}`" />
      <template v-for="d in current.days" :key="d.day">
        <button
          v-if="d.state"
          :aria-label="`${dayLabel(d.day, { withWeekday: true })}: ${STATES[d.state].label}`"
          :aria-pressed="chosen === d.day"
          class="day"
          :class="d.state"
          type="button"
          @click="chosen = chosen === d.day ? null : d.day"
        >
          {{ Number(d.day.slice(8)) }}
          <v-icon :icon="STATES[d.state].icon" size="15" />
        </button>
        <span v-else class="day off">{{ Number(d.day.slice(8)) }}</span>
      </template>
    </div>

    <ul class="legend">
      <li v-for="s in counts" :key="s.key">
        <span class="swatch" :class="s.key"><v-icon :icon="s.icon" size="15" /></span>
        {{ s.label }} <b>{{ s.n }}</b>
      </li>
    </ul>

    <div v-if="detail" class="detail" role="status">
      <strong>{{ dayLabel(detail.day, { withWeekday: true, withYear: true }) }}</strong>
      <p>{{ detail.text }}</p>
      <router-link v-if="detail.state !== 'done'" :to="detail.state === 'baking' ? '/Productions' : '/Sales'">
        {{ detail.state === "baking" ? "Open productions" : "Open sales" }}
      </router-link>
    </div>
  </div>
</template>

<script setup>
import { computed, nextTick, onMounted, ref, watch } from "vue";
import { dayLabel, shiftDay, weekday, WEEKDAYS } from "./dashboard";

const props = defineProps({
  // [day, number of sales, products baked, cars and shops with bread but no sale]
  records: { type: Array, required: true },
  today: { type: String, required: true },
  // The day periods end on, so the calendar opens where the figures are.
  anchor: { type: String, required: true },
});

const NAMES = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
const STATES = {
  done: { label: "Complete", icon: "mdi-check" },
  sales: { label: "Sales missing", icon: "mdi-cash-remove" },
  baking: { label: "No baking entered", icon: "mdi-stove" },
  none: { label: "Nothing entered", icon: "mdi-minus" },
};

const byDay = computed(() => new Map(props.records.map((r) => [r[0], r])));
const first = computed(() => props.records[0]?.[0] || props.today);

function stateOf(day) {
  // Today is still being worked, so it is not judged.
  if (day < first.value || day >= props.today) return null;
  const [, sales, baked, unsold] = byDay.value.get(day) || [day, 0, 0, []];
  if (unsold.length || (baked && !sales)) return "sales";
  if (sales && !baked) return "baking";
  return sales ? "done" : "none";
}

const months = computed(() => {
  const out = [];
  let day = `${first.value.slice(0, 7)}-01`;
  while (day <= props.today) {
    const key = day.slice(0, 7);
    const days = [];
    for (; day.slice(0, 7) === key; day = shiftDay(day, 1)) days.push({ day, state: stateOf(day) });
    const judged = days.filter((d) => d.state);
    out.push({
      key, days, name: NAMES[Number(key.slice(5)) - 1],
      judged: judged.length, done: judged.filter((d) => d.state === "done").length,
    });
  }
  return out;
});

const wanted = ref(null);
const month = computed(() => {
  const key = wanted.value || props.anchor.slice(0, 7);
  return months.value.some((m) => m.key === key) ? key : months.value.at(-1).key;
});
const at = computed(() => months.value.findIndex((m) => m.key === month.value));
const current = computed(() => months.value[at.value]);
const counts = computed(() =>
  Object.entries(STATES).map(([key, s]) => ({
    key, ...s, n: current.value.days.filter((d) => d.state === key).length,
  })),
);

// Many months do not fit a phone, so keep the one on show in sight. Moves only
// the strip: scrollIntoView would drag the whole page to it.
const strip = ref(null);
function reveal() {
  const button = strip.value?.children[at.value];
  if (button) strip.value.scrollLeft = button.offsetLeft - (strip.value.clientWidth - button.offsetWidth) / 2;
}
onMounted(reveal);
watch(month, () => nextTick(reveal));

const chosen = ref(null);
function show(key) {
  wanted.value = key;
  chosen.value = null;
}

const count = (n, word) => `${n} ${word}${n === 1 ? "" : "s"}`;
const list = (names) => names.length < 2 ? names[0] : `${names.slice(0, -1).join(", ")} and ${names.at(-1)}`;
const detail = computed(() => {
  const state = chosen.value && stateOf(chosen.value);
  if (!state) return null;
  const [, sales, baked, unsold] = byDay.value.get(chosen.value) || [chosen.value, 0, 0, []];
  const parts = [];
  if (state === "none") parts.push("No sales and no baking are entered. That is fine if the bakery was closed.");
  else {
    parts.push(`${sales ? count(sales, "sale") : "No sales"} and ${baked ? `${count(baked, "product")} baked` : "no baking"} entered.`);
    if (unsold.length) parts.push(`${list(unsold)} got bread but ${unsold.length === 1 ? "has" : "have"} no sale that day or the next.`);
  }
  return { day: chosen.value, state, text: parts.join(" ") };
});
</script>

<style scoped>
.months {
  position: relative;
  display: flex;
  gap: 4px;
  overflow-x: auto;
  padding: 2px 2px 6px;
}

.months button {
  flex: 1 0 36px;
  display: grid;
  justify-items: center;
  gap: 4px;
  padding: 6px 0 4px;
  border-radius: 8px;
  font-size: 0.8125rem;
}

.months button:hover,
.months button[aria-pressed="true"] {
  background: #fdf1e1;
}

.months button[aria-pressed="true"] {
  font-weight: 700;
}

.month-bar {
  position: relative;
  width: 14px;
  height: 30px;
  border-radius: 4px;
  overflow: hidden;
  background: #f3dfc6;
}

.month-bar span {
  position: absolute;
  inset: auto 0 0;
  background: #2f8f73;
}

.month-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin: 6px 0;
}

.week-names,
.days {
  display: grid;
  grid-template-columns: repeat(7, minmax(0, 1fr));
  gap: 4px;
}

.week-names span {
  padding-bottom: 4px;
  font-size: 0.8125rem;
  text-align: center;
  color: var(--soft);
}

.day {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 3px;
  min-height: 44px;
  border-radius: 8px;
  font-size: 0.875rem;
  font-variant-numeric: tabular-nums;
}

.done { background: #dff0e9; color: #1d5c49; }
.sales { background: #f9d5cf; color: #8f1d14; font-weight: 700; }
.baking { background: #fdebc0; color: #6f4600; }
.none { background: #f3ece4; color: #6b4a3f; }

.day.off {
  color: #8d7166;
}

button.day:hover {
  filter: brightness(0.96);
}

button.day:focus-visible,
.day[aria-pressed="true"] {
  outline: 2px solid var(--cocoa);
}

.legend {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(160px, 1fr));
  gap: 8px 14px;
  margin: 14px 0 0;
  padding: 0;
  list-style: none;
  font-size: 0.875rem;
}

.swatch {
  display: inline-grid;
  place-items: center;
  width: 24px;
  height: 22px;
  margin-right: 6px;
  border-radius: 6px;
}

.detail {
  margin-top: 14px;
  padding: 10px 14px;
  border-radius: 10px;
  background: #fdf6ec;
  font-size: 0.9375rem;
  line-height: 1.5;
}

.detail a {
  color: #9c390b;
  font-weight: 700;
}
</style>
