<template>
  <!-- Ranked bars whose rows slide past each other as the ranking changes. -->
  <ul class="race" :style="{ height: `${ranked.length * rowHeight}px` }">
    <li
      v-for="(row, rank) in ranked"
      :key="row.id"
      class="race-row"
      :style="{ transform: `translateY(${rank * rowHeight}px)`, height: `${rowHeight}px` }"
    >
      <button
        :aria-pressed="selected === row.id"
        class="race-button"
        :class="{ dim: selected !== null && selected !== row.id }"
        type="button"
        @click="$emit('pick', row.id)"
      >
        <span class="race-head">
          <span class="race-name">{{ row.name }}</span>
          <span class="race-value">{{ row.value === null ? "Not known yet" : format(row.value) }}</span>
        </span>
        <span class="race-track" :class="{ road: !!row.icon }">
          <span class="race-bar" :class="{ loss: row.value < 0 }" :style="{ width: `${share(row)}%` }" />
          <span v-if="row.icon" class="race-icon" :style="{ left: `${share(row)}%` }">
            <v-icon :icon="row.icon" size="20" />
          </span>
        </span>
        <span class="race-note">{{ row.note }}</span>
      </button>
    </li>
  </ul>
</template>

<script setup>
import { computed, onMounted, ref } from "vue";

const props = defineProps({
  rows: { type: Array, required: true },
  selected: { type: Number, default: null },
  format: { type: Function, required: true },
  rowHeight: { type: Number, default: 64 },
});
defineEmits(["pick"]);

// Bars start at zero and grow once mounted.
const ready = ref(false);
onMounted(() => requestAnimationFrame(() => (ready.value = true)));

const ranked = computed(() =>
  [...props.rows].sort((a, b) => (b.value ?? -Infinity) - (a.value ?? -Infinity) || a.name.localeCompare(b.name)),
);
const top = computed(() => Math.max(1, ...props.rows.map((r) => Math.abs(r.value))));
const share = (row) => (ready.value ? (Math.abs(row.value) / top.value) * 100 : 0);
</script>

<style scoped>
.race {
  position: relative;
  list-style: none;
  padding: 0;
  margin: 0;
}

.race-row {
  position: absolute;
  inset: 0 0 auto;
  transition: transform 0.6s cubic-bezier(0.22, 1, 0.36, 1);
}

.race-button {
  display: block;
  width: 100%;
  padding: 6px 10px;
  text-align: left;
  border-radius: 10px;
  transition: background 0.2s, opacity 0.3s;
}

.race-button:hover,
.race-button[aria-pressed="true"] {
  background: #fdf1e1;
}

.race-button.dim {
  opacity: 0.45;
}

.race-button:focus-visible {
  outline: 2px solid var(--cocoa);
}

.race-head {
  display: flex;
  justify-content: space-between;
  gap: 12px;
  font-size: 0.9375rem;
}

.race-name {
  font-weight: 500;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.race-value {
  font-weight: 700;
  font-variant-numeric: tabular-nums;
}

.race-track {
  display: block;
  position: relative;
  height: 8px;
  margin: 5px 0 4px;
  border-radius: 4px;
  background: #f8e8d3;
}

.race-track.road {
  margin-top: 11px;
  margin-bottom: 12px;
  margin-right: 24px;
}

.race-bar {
  display: block;
  height: 100%;
  border-radius: 0 4px 4px 0;
  background: var(--crust);
  transition: width 0.8s cubic-bezier(0.22, 1, 0.36, 1);
}

.race-bar.loss {
  background: #c62828;
}

/* The van or shop rides the end of its own bar. */
.race-icon {
  position: absolute;
  top: 50%;
  display: grid;
  place-items: center;
  width: 28px;
  height: 28px;
  margin: -14px 0 0 -4px;
  border-radius: 50%;
  background: #fff;
  color: var(--crust);
  box-shadow: 0 1px 4px rgb(74 26 16 / 30%);
  transition: left 0.8s cubic-bezier(0.22, 1, 0.36, 1);
}

.race-note {
  display: block;
  font-size: 0.8125rem;
  color: var(--soft);
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

@media (prefers-reduced-motion: reduce) {
  .race-row,
  .race-bar,
  .race-icon {
    transition: none;
  }
}
</style>
