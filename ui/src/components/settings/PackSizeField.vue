<template>
  <v-text-field
    autocomplete="off"
    bg-color="#BDBDBD"
    :disabled="!humanUnit"
    :error-messages="error"
    :hint="hint"
    :label="humanUnit ? `How many ${baseUnit || 'base units'} are in 1 ${humanUnit}?` : 'Pack size'"
    min="0"
    :model-value="text"
    persistent-hint
    step="any"
    :suffix="humanUnit ? baseUnit : ''"
    type="number"
    @update:model-value="onType"
  />
</template>

<script setup>
// The database stores the other way round, how many boxes one gram is, which
// nobody can type exactly (1/9000 never ends). People know the pack size, so
// that is what is asked for and the factor is worked out from it.
import { computed, ref, watch } from "vue";

const props = defineProps({
  modelValue: { type: [String, Number], default: "" }, // the stored factor
  humanUnit: { type: String, default: "" },
  baseUnit: { type: String, default: "" },
});
const emit = defineEmits(["update:modelValue"]);

// Ten digits hides floating-point noise: 9000, not 9000.000000000001.
const packSize = (factor) =>
  Number(factor) > 0 ? String(Number((1 / Number(factor)).toPrecision(10))) : "";

const text = ref(packSize(props.modelValue));
let sent = props.modelValue;

watch(
  () => props.modelValue,
  (value) => {
    if (value !== sent) text.value = packSize(value);
    sent = value;
  },
);

function onType (value) {
  text.value = value;
  sent = Number(value) > 0 ? String(1 / Number(value)) : "";
  emit("update:modelValue", sent);
}

const error = computed(() =>
  props.humanUnit && !(Number(props.modelValue) > 0)
    ? "Enter a number above zero"
    : "",
);

const hint = computed(() =>
  props.humanUnit
    ? `1 ${props.humanUnit} = ${Number(text.value || 0).toLocaleString("en-US", { maximumFractionDigits: 6 })} ${props.baseUnit}`
    : "Fill in the human readable unit first",
);
</script>
