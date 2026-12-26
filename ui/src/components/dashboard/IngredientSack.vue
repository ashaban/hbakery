<template>
  <!-- A flour sack filled to how long the ingredient will last. -->
  <button
    :aria-pressed="active"
    class="sack"
    :class="[state, { active }]"
    type="button"
  >
    <svg aria-hidden="true" class="sack-art" viewBox="0 0 80 92">
      <defs>
        <clipPath :id="clip"><path :d="BODY" /></clipPath>
      </defs>
      <path class="sack-back" :d="BODY" />
      <g :clip-path="`url(#${clip})`">
        <g class="sack-level" :style="{ transform: `translateY(${ready ? 88 - level * 70 : 92}px)` }">
          <path
            class="sack-wave"
            d="M-80 4 q10 -6 20 0 t20 0 t20 0 t20 0 t20 0 t20 0 t20 0 t20 0 V100 H-80 Z"
          />
        </g>
      </g>
      <path class="sack-edge" :d="BODY" />
      <path class="sack-tie" d="M29 17 H51" />
    </svg>
    <span class="sack-days">
      <v-icon v-if="state !== 'fine' && state !== 'unused'" icon="mdi-alert" size="14" />
      {{ daysText }}
    </span>
    <span class="sack-name">{{ item.name }}</span>
  </button>
</template>

<script setup>
import { computed, onMounted, ref, useId } from "vue";

const props = defineProps({
  item: { type: Object, required: true },
  active: { type: Boolean, default: false },
});

const BODY =
  "M28 4 C34 9 46 9 52 4 L51 17 C66 24 72 42 71 62 C70 82 66 88 40 88 C14 88 10 82 9 62 C8 42 14 24 29 17 Z";
const clip = `sack-${useId()}`;
// A full sack is a month's supply.
const FULL_DAYS = 30;

const ready = ref(false);
onMounted(() => requestAnimationFrame(() => (ready.value = true)));

const level = computed(() =>
  props.item.days_left === null
    ? props.item.balance > 0 ? 1 : 0
    : Math.min(1, props.item.days_left / FULL_DAYS),
);
const state = computed(() => {
  const d = props.item.days_left;
  if (d === null) return "unused";
  return d <= 3 ? "critical" : d <= 7 ? "low" : "fine";
});
const daysText = computed(() => {
  const d = props.item.days_left;
  if (d === null) return "Not in use";
  if (props.item.balance <= 0) return "Finished";
  if (d > 90) return "90+ days";
  const n = Math.max(1, Math.round(d));
  return `${n} day${n === 1 ? "" : "s"}`;
});
</script>

<style scoped>
.sack {
  --fill: #2f8f73;
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 10px 6px;
  border-radius: 12px;
  transition: background 0.2s, transform 0.25s;
}

.sack.low {
  --fill: #d98a00;
}

.sack.critical {
  --fill: #c62828;
}

.sack.unused {
  --fill: #b9a99a;
}

.sack:hover,
.sack.active {
  background: #fdf1e1;
  transform: translateY(-3px);
}

.sack:focus-visible {
  outline: 2px solid var(--cocoa);
}

.sack-art {
  width: 64px;
  height: 74px;
}

.sack-back {
  fill: #fbf3e6;
}

.sack-edge {
  fill: none;
  stroke: #b08c68;
  stroke-width: 1.5;
}

.sack-tie {
  stroke: var(--crust);
  stroke-width: 4;
  stroke-linecap: round;
}

.sack-level {
  transition: transform 1.6s cubic-bezier(0.22, 1, 0.36, 1);
}

.sack-wave {
  fill: var(--fill);
  animation: slosh 3.2s linear infinite;
}

.sack.critical .sack-tie {
  stroke: var(--fill);
}

.sack-days {
  margin-top: 6px;
  font-size: 0.9375rem;
  font-weight: 700;
  white-space: nowrap;
}

.sack-name {
  font-size: 0.8125rem;
  line-height: 1.25;
  color: var(--soft);
  text-align: center;
}

@keyframes slosh {
  to {
    transform: translateX(40px);
  }
}

@media (prefers-reduced-motion: reduce) {
  .sack-wave {
    animation: none;
  }
  .sack-level {
    transition: none;
  }
}
</style>
