<template>
  <div>
    <p v-if="!forecast.ready" class="wait">
      <template v-if="forecast.empty">{{ who }} sold nothing in the last eight weeks, so there is nothing to forecast from.</template>
      <template v-else>
        A forecast needs sales on at least {{ forecast.needed }} of the last 28 days. {{ forecast.have }} have been entered.
      </template>
    </p>
    <template v-else>
      <div class="headline">
        <p class="total"><small>TSh</small> {{ compact(forecast.total) }}</p>
        <p>
          expected from {{ dayLabel(forecast.coming[0].day) }} to {{ dayLabel(forecast.coming.at(-1).day, { withYear: true }) }}.
          Most likely between <b>{{ compact(forecast.low) }}</b> and <b>{{ compact(forecast.high) }}</b>.
          The last {{ forecast.before.days }} days entered made {{ compact(forecast.before.total) }}.
        </p>
      </div>
      <v-chart
        :aria-label="`Sales for the last four weeks and the forecast for the next ${forecast.coming.length} days`"
        autoresize
        class="plot"
        :option="option"
        role="img"
      />
      <h3>Units likely to be sold in the {{ forecast.coming.length }} days</h3>
      <ul class="units">
        <li v-for="p in forecast.products" :key="p.id" :class="{ dim: product !== null && product !== p.id }">
          <span>{{ products.get(p.id)?.name }}</span>
          <b>{{ full(p.units) }}</b>
          <small>{{ p.units / forecast.coming.length < 1 ? "under 1" : full(p.units / forecast.coming.length) }} a day</small>
        </li>
      </ul>
      <p class="note">{{ trust }} {{ basis }}</p>
    </template>
  </div>
</template>

<script setup>
import { computed } from "vue";
import VChart from "vue-echarts";
import { compact, dayLabel, full } from "./dashboard";
import { forecastLines } from "./charts";

const props = defineProps({
  forecast: { type: Object, required: true },
  products: { type: Map, required: true },
  product: { type: Number, default: null },
  who: { type: String, required: true },
});

const option = computed(() => {
  const { past, coming } = props.forecast;
  return forecastLines({
    labels: [...past, ...coming].map((d) => dayLabel(d.day, { withWeekday: true })),
    past: past.map((d) => d.value),
    coming,
  });
});

// Past about a quarter out, the figure is a rough guide and should say so.
const ROUGH = 25;
const trust = computed(() => {
  const { error } = props.forecast;
  if (error === null) return "There are not enough past weeks yet to test how close this gets.";
  const off = `Tested on past weeks, the 7-day total was off by ${error < 1 ? "less than 1" : Math.round(error)}% on average.`;
  return error > ROUGH ? `${off} Sales here go up and down a lot, so take this as a rough guide.` : off;
});
const basis = computed(() => {
  const { days, newest } = props.forecast;
  const left = newest.leftOut === "partial"
    ? ` ${dayLabel(newest.day)} is left out because only ${newest.sellers} of the usual ${full(newest.usual)} cars and shops are entered.`
    : newest.leftOut === "today" ? " Today is left out because it is not finished." : "";
  return `Based on ${days} days of sales.${left} It cannot see holidays, price changes or big orders coming.`;
});
</script>

<style scoped>
.wait {
  padding: 16px 0;
  color: var(--soft);
}

.headline {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px 18px;
  font-size: 0.9375rem;
  line-height: 1.5;
}

.headline p:last-child {
  flex: 1 1 260px;
}

.total {
  font-size: 2.5rem;
  font-weight: 700;
  line-height: 1.1;
  letter-spacing: -0.02em;
}

.total small {
  font-size: 1rem;
  letter-spacing: 0;
}

.plot {
  height: 250px;
  margin-top: 10px;
}

h3 {
  margin: 16px 0 6px;
  font-size: 0.9375rem;
  font-weight: 700;
}

.units {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(230px, 1fr));
  gap: 0 24px;
  margin: 0;
  padding: 0;
  list-style: none;
  font-size: 0.9375rem;
}

.units li {
  display: grid;
  grid-template-columns: minmax(0, 1fr) auto 84px;
  align-items: baseline;
  gap: 10px;
  padding: 5px 0;
  border-bottom: 1px solid var(--line);
  transition: opacity 0.3s;
}

.units li.dim {
  opacity: 0.4;
}

.units b,
.units small {
  text-align: right;
  font-variant-numeric: tabular-nums;
}

.units small,
.note {
  font-size: 0.875rem;
  color: var(--soft);
}

.note {
  margin-top: 14px;
  line-height: 1.5;
}
</style>
