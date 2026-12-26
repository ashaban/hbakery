<template>
  <MainDashboard v-if="$store.getters.hasTask('can_see_main_dashboard')" />
  <!-- /Home is where the router sends anyone refused elsewhere, so it must
       always render something: without the task it is the app launcher. -->
  <HomeApps v-else />
</template>

<script setup>
import { defineAsyncComponent } from "vue";
import HomeApps from "./HomeApps.vue";

const MainDashboard = defineAsyncComponent(
  () => import("@/components/dashboard/MainDashboard.vue"),
);
</script>
