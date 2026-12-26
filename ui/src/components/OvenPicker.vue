<template>
  <v-col cols="12" md="5">
    <v-select
      density="compact"
      hide-details
      :items="choices"
      label="Oven and units per load"
      :model-value="chosen"
      no-data-text="No oven set for this product"
      prepend-inner-icon="mdi-stove"
      variant="outlined"
      @update:model-value="pick"
    />
  </v-col>

  <v-col v-if="row.bake" cols="12">
    <v-alert
      density="compact"
      :type="row.bake.unavailable_reason ? 'warning' : 'info'"
      variant="tonal"
    >
      <template v-if="row.bake.unavailable_reason">
        {{ row.bake.unavailable_reason }}
        <span v-if="row.bake.litres != null">
          — needs {{ row.bake.litres }} litres ({{ row.bake.loads }} load(s),
          {{ row.bake.minutes }} min).
        </span>
      </template>
      <template v-else>
        {{ row.bake.oven_name }}: {{ row.bake.loads }} load(s) of
        {{ row.bake.units_per_load.toLocaleString() }}, {{ row.bake.minutes }} min
        <template v-if="row.bake.litres != null">
          — {{ row.bake.litres }} litres of {{ row.bake.fuel_name }}
        </template>
        · <strong>{{ money(row.bake.cost) }}</strong>
      </template>
    </v-alert>
  </v-col>
</template>

<script setup>
import { computed } from "vue";

// The row being filled in: it carries oven_id and units_per_load, and the
// ovens its product can use. An oven appears once for each rack size.
const row = defineModel({ type: Object, required: true });
const emit = defineEmits(["change"]);

const keyOf = (ovenId, units) => (ovenId ? `${ovenId}:${Number(units)}` : null);

const choices = computed(() =>
  (row.value.ovenOptions || []).map((o) => ({
    title: `${o.oven_name}, ${Number(o.units_per_load).toLocaleString()} per load`,
    value: keyOf(o.oven_id, o.units_per_load),
    oven: o,
  })),
);

const chosen = computed(() => keyOf(row.value.oven_id, row.value.units_per_load));

const money = (value) =>
  Number(value || 0).toLocaleString(undefined, {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });

function pick(key) {
  const { oven } = choices.value.find((c) => c.value === key);
  row.value.oven_id = oven.oven_id;
  row.value.units_per_load = Number(oven.units_per_load);
  emit("change");
}
</script>
