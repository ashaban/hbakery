<template>
  <!-- Bread sold for less than it usually went for at the time. -->
  <div class="below">
    <div>
      <p class="lost">
        <strong>TSh {{ full(below.lost) }}</strong>
        less than at the usual prices, on {{ full(below.lines.length) }} sale {{ below.lines.length === 1 ? "line" : "lines" }}
      </p>
      <RaceBars
        :format="full"
        :rows="rows"
        :selected="by === 'outlet' ? outlet : product"
        @pick="$emit('pick', by, $event)"
      />
    </div>
    <div>
      <h3>{{ all || below.lines.length <= SHORT ? "Each sale, biggest first" : `The ${SHORT} biggest` }}</h3>
      <ul :class="{ long: all }">
        <li v-for="(l, i) in all ? below.lines : below.lines.slice(0, SHORT)" :key="i">
          <span>
            {{ products.get(l.product)?.name }}, {{ outlets.get(l.outlet)?.name }}
            <small>{{ dayLabel(l.day, { withWeekday: true }) }}: {{ full(l.qty) }} at {{ full(l.price) }}, usually {{ full(l.usual) }}</small>
          </span>
          <b>{{ full(l.lost) }}</b>
        </li>
      </ul>
      <button v-if="below.lines.length > SHORT" type="button" @click="all = !all">
        {{ all ? "Show fewer" : `Show all ${below.lines.length}` }}
      </button>
    </div>
  </div>
</template>

<script setup>
import { computed, ref } from "vue";
import RaceBars from "./RaceBars.vue";
import { dayLabel, full } from "./dashboard";

const SHORT = 6;
const props = defineProps({
  below: { type: Object, required: true },
  by: { type: String, required: true },
  outlets: { type: Map, required: true },
  products: { type: Map, required: true },
  outlet: { type: Number, default: null },
  product: { type: Number, default: null },
});
defineEmits(["pick"]);

const all = ref(false);
const rows = computed(() =>
  props.below.groups[props.by].map((g) => ({
    id: g.id,
    name: props[`${props.by}s`].get(g.id)?.name || "",
    value: g.lost,
    note: `${full(g.units)} units on ${g.lines} ${g.lines === 1 ? "line" : "lines"}`,
  })),
);
</script>

<style scoped>
.below {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(min(100%, 340px), 1fr));
  gap: 16px 32px;
}

.lost {
  margin-bottom: 10px;
  font-size: 0.9375rem;
}

.lost strong {
  display: block;
  font-size: 1.75rem;
  line-height: 1.2;
}

h3 {
  margin: 0 0 6px;
  font-size: 0.9375rem;
  font-weight: 700;
}

ul {
  margin: 0;
  padding: 0;
  list-style: none;
}

ul.long {
  max-height: 420px;
  overflow: auto;
  padding-right: 8px;
}

li {
  display: flex;
  justify-content: space-between;
  align-items: baseline;
  gap: 16px;
  padding: 7px 0;
  border-bottom: 1px solid var(--line);
  font-size: 0.9375rem;
}

li small {
  display: block;
  font-size: 0.84375rem;
  color: var(--soft);
}

li b {
  font-variant-numeric: tabular-nums;
}

.below > div > button {
  margin-top: 10px;
  color: #9c390b;
  font-size: 0.9375rem;
  font-weight: 700;
}
</style>
