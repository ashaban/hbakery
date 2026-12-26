<template>
  <span>{{ format(shown) }}</span>
</template>

<script setup>
// A number that runs to its new value instead of jumping there.
import { onBeforeUnmount, onMounted, ref, watch } from "vue";
import { reducedMotion } from "./dashboard";

const props = defineProps({
  value: { type: Number, default: 0 },
  format: { type: Function, default: (n) => Math.round(n).toLocaleString() },
  duration: { type: Number, default: 900 },
});

const shown = ref(0);
let frame = 0;

function run() {
  cancelAnimationFrame(frame);
  const from = shown.value;
  const to = props.value;
  if (reducedMotion() || props.duration <= 0 || from === to) {
    shown.value = to;
    return;
  }
  const began = performance.now();
  const step = (now) => {
    const t = Math.min(1, (now - began) / props.duration);
    shown.value = t === 1 ? to : from + (to - from) * (1 - (1 - t) ** 4);
    if (t < 1) frame = requestAnimationFrame(step);
  };
  frame = requestAnimationFrame(step);
}

onMounted(run);
watch(() => props.value, run);
onBeforeUnmount(() => cancelAnimationFrame(frame));
</script>
