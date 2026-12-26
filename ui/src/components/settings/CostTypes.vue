<template>
  <v-container fluid>
    <!-- 🔍 FILTERS -->
    <v-card class="pa-4 mb-4">
      <v-row dense>
        <v-col cols="12" sm="4">
          <v-text-field
            v-model="filters.search"
            append-inner-icon="mdi-close-circle"
            autocomplete="off"
            clearable
            label="Search Cost Type"
            @click:append-inner="filters.search = ''"
          />
        </v-col>
        <v-col cols="12" sm="4">
          <v-select
            v-model="filters.category"
            clearable
            :items="categories"
            label="Filter by Category"
          />
        </v-col>
        <v-col cols="12" sm="4">
          <v-select
            v-model="filters.counts_as"
            clearable
            :items="COUNTS_AS"
            label="Filter by How It Counts"
          />
        </v-col>
        <v-col class="d-flex justify-end" cols="12">
          <v-btn color="primary" @click="applyFilters">
            <v-icon start>mdi-filter</v-icon> Apply
          </v-btn>
          <v-btn class="ml-2" color="grey" @click="resetFilters">
            <v-icon start>mdi-refresh</v-icon> Reset
          </v-btn>
        </v-col>
      </v-row>
    </v-card>

    <!-- 🧾 TOTAL SUMMARY -->
    <v-alert border="start" class="mb-4" type="info" variant="outlined">
      <div class="d-flex justify-space-between flex-wrap">
        <div>
          <strong>Total Cost Types:</strong> {{ totals.total_types || "0" }}
        </div>
        <div>
          <strong>Overheads:</strong> {{ totals.overhead }}
        </div>
        <div>
          <strong>Already in the margin:</strong> {{ totals.in_margin }}
        </div>
        <div>
          <strong>Not counted:</strong> {{ totals.not_counted }}
        </div>
      </div>
    </v-alert>

    <!-- 📋 HEADER -->
    <div class="d-flex justify-space-between mb-4">
      <h3>Cost Types</h3>
      <v-btn
        v-if="$store.getters.hasTask('can_add_settings')"
        class="text-white"
        color="primary"
        size="small"
        @click="activateAddDialog"
      >
        <v-icon start>mdi-plus</v-icon> Add Cost Type
      </v-btn>
    </div>

    <!-- LOADING BAR -->
    <v-progress-linear :active="loading" :indeterminate="loading" />

    <!-- TABLE -->
    <v-data-table
      class="elevation-1"
      dense
      :headers="headers"
      height="400"
      :items="values"
      :loading="loading"
    >
      <template #item.counts_as="{ item }">
        <v-chip :color="COUNT_COLORS[countsAs(item)]" size="small">
          {{ option(COUNTS_AS, countsAs(item)).title }}
        </v-chip>
      </template>

      <template #item.covers="{ item }">
        {{ option(COVERS, item.covers).title }}
      </template>

      <template #item.category="{ item }">
        <v-chip
          :color="getCategoryColor(item.category)"
          size="small"
          variant="outlined"
        >
          {{ item.category }}
        </v-chip>
      </template>

      <template
        v-if="$store.getters.hasTask('can_add_settings')"
        #item.actions="{ item }"
      >
        <v-icon class="mr-2" color="primary" @click="activateEditDialog(item)">
          mdi-square-edit-outline
        </v-icon>
        <v-icon color="error" @click="confirmDelete(item)"> mdi-delete </v-icon>
      </template>
    </v-data-table>

    <!-- PAGINATION -->
    <div class="d-flex justify-end align-center mt-4">
      <v-pagination
        v-model="page"
        :length="totalPages"
        total-visible="7"
        @update:model-value="loadValues"
      />
    </div>

    <!-- ADD / EDIT DIALOG -->
    <v-dialog
      v-model="dialog"
      max-width="600"
      transition="dialog-top-transition"
    >
      <v-card class="rounded-xl pa-4" elevation="10">
        <v-toolbar class="rounded-lg flex-wrap px-4" color="primary" flat>
          <div class="d-flex align-center flex-wrap">
            <v-icon class="mr-2 text-white">mdi-tag-text</v-icon>
            <span class="text-white font-weight-bold text-h6">
              {{ isEditing ? "Edit Cost Type" : "Add Cost Type" }}
            </span>
          </div>
          <v-spacer />
          <v-btn color="white" icon="mdi-close" @click="dialog = false" />
        </v-toolbar>

        <v-card-text class="pt-6">
          <v-form @submit.prevent>
            <v-row dense>
              <v-col cols="12" sm="6">
                <v-text-field
                  v-model="state.name"
                  autocomplete="off"
                  bg-color="#E0E0E0"
                  :error-messages="v$.name.$errors.map((e) => e.$message)"
                  label="Cost Type Name"
                  required
                />
              </v-col>
              <v-col cols="12" sm="6">
                <v-select
                  v-model="state.category"
                  bg-color="#E0E0E0"
                  :error-messages="v$.category.$errors.map((e) => e.$message)"
                  :items="categories"
                  label="Category"
                  required
                />
              </v-col>
              <v-col cols="12">
                <v-select
                  v-model="state.counts_as"
                  bg-color="#E0E0E0"
                  :error-messages="v$.counts_as.$errors.map((e) => e.$message)"
                  :hint="option(COUNTS_AS, state.counts_as).hint"
                  :items="COUNTS_AS"
                  label="How It Counts"
                  persistent-hint
                  required
                />
              </v-col>
              <v-col cols="12">
                <v-select
                  v-model="state.covers"
                  bg-color="#E0E0E0"
                  :error-messages="v$.covers.$errors.map((e) => e.$message)"
                  :hint="`${option(COVERS, state.covers).hint} Fills in the dates of a new expense, and they can still be changed.`"
                  :items="COVERS"
                  label="Usually Covers"
                  persistent-hint
                  required
                />
              </v-col>
            </v-row>
          </v-form>
        </v-card-text>

        <v-card-actions class="d-flex justify-end mt-2">
          <v-btn
            color="success"
            :disabled="v$.$invalid"
            :loading="loading"
            @click="saveType"
          >
            <v-icon start>mdi-content-save</v-icon>
            {{ isEditing ? "Save Changes" : "Add Cost Type" }}
          </v-btn>
          <v-btn
            v-if="isEditing"
            color="error"
            @click="confirmDeleteDialog = true"
          >
            <v-icon start>mdi-delete</v-icon> Delete
          </v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>

    <!-- CONFIRM DELETE -->
    <v-dialog v-model="confirmDeleteDialog" persistent width="400">
      <v-card>
        <v-toolbar color="warning" :title="'Confirm Deleting ' + state.name">
          <v-btn
            color="white"
            icon="mdi-close"
            @click="confirmDeleteDialog = false"
          />
        </v-toolbar>
        <v-card-text
          >Are you sure you want to delete "{{ state.name }}"? This action
          cannot be undone.</v-card-text
        >
        <v-card-actions class="d-flex justify-end">
          <v-btn color="grey" @click="confirmDeleteDialog = false"
            >Cancel</v-btn
          >
          <v-btn color="error" @click="removeType">Delete</v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>
  </v-container>
</template>

<script setup>
import { onMounted, reactive, ref } from "vue";
import { useVuelidate } from "@vuelidate/core";
import { required } from "@vuelidate/validators";
import { useStore } from "vuex";
import { COUNTS_AS, countsAs, countsAsFields, COVERS } from "@/utils/costTypes";

const store = useStore();
const loading = ref(false);
const values = ref([]);
const dialog = ref(false);
const confirmDeleteDialog = ref(false);
const isEditing = ref(false);
const editingId = ref(null);
const page = ref(1);
const totalPages = ref(1);
const limit = 10;
const totals = reactive({
  total_types: 0,
  overhead: 0,
  in_margin: 0,
  not_counted: 0,
});

const filters = reactive({
  search: "",
  category: "",
  counts_as: null,
});

const categories = [
  "Production Cost",
  "Sale Cost",
  "Administrative Cost",
  "Other Cost",
];

const COUNT_COLORS = { overhead: "deep-orange", margin: "blue", none: "grey" };
const option = (list, value) => list.find((o) => o.value === value) || {};

const headers = [
  { title: "Name", key: "name" },
  { title: "Category", key: "category" },
  { title: "How It Counts", key: "counts_as", align: "center", sortable: false },
  { title: "Usually Covers", key: "covers" },
  { title: "Created Date", key: "created_at" },
  { title: "Actions", key: "actions", sortable: false, align: "center" },
];

const state = reactive({
  name: "",
  category: "",
  counts_as: "overhead",
  covers: "DAY",
});

// Validation rules
const rules = {
  name: { required },
  category: { required },
  counts_as: { required },
  covers: { required },
};
const v$ = useVuelidate(rules, state);

// Helper function to get category color
const getCategoryColor = (category) => {
  const colors = {
    "Production Cost": "blue",
    "Sale Cost": "green",
    "Administrative Cost": "orange",
    "Other Cost": "grey",
  };
  return colors[category] || "grey";
};

/* Load Cost Types */
async function loadValues() {
  loading.value = true;
  const params = new URLSearchParams({ page: page.value, limit });

  if (filters.search) params.append("search", filters.search);
  if (filters.category) params.append("category", filters.category);
  if (filters.counts_as) {
    const { affects_margin, in_unit_cost } = countsAsFields(filters.counts_as);
    params.append("affects_margin", affects_margin);
    if (affects_margin === "Yes") params.append("in_unit_cost", in_unit_cost);
  }

  try {
    const res = await fetch(`/expenditures/types?${params}`);
    const data = await res.json();
    values.value = data.data || [];
    totalPages.value = data.totalPages || 1;
    totals.total_types = data.totalRecords || 0;
    Object.assign(totals, data.counts);
  } catch (err) {
    console.error("Failed to load cost types", err);
  } finally {
    loading.value = false;
  }
}

function applyFilters() {
  page.value = 1;
  loadValues();
}

function resetFilters() {
  filters.search = "";
  filters.category = "";
  filters.counts_as = null;
  page.value = 1;
  loadValues();
}

function activateAddDialog() {
  isEditing.value = false;
  Object.assign(state, {
    name: "",
    category: "",
    counts_as: "overhead",
    covers: "DAY",
  });
  dialog.value = true;
  v$.value.$reset();
}

async function activateEditDialog(item) {
  isEditing.value = true;
  editingId.value = item.id;
  Object.assign(state, {
    name: item.name,
    category: item.category,
    counts_as: countsAs(item),
    covers: item.covers,
  });
  dialog.value = true;
}

/* Save */
async function saveType() {
  v$.value.$touch();
  if (v$.value.$invalid) return;
  loading.value = true;
  try {
    const payload = {
      name: state.name,
      category: state.category,
      ...countsAsFields(state.counts_as),
      covers: state.covers,
    };
    const method = isEditing.value ? "PUT" : "POST";
    const url = isEditing.value
      ? `/expenditures/types/${editingId.value}`
      : "/expenditures/types";
    const res = await fetch(url, {
      method,
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    if (!res.ok) throw new Error("Failed to save");
    dialog.value = false;
    loadValues();
  } finally {
    loading.value = false;
  }
}

/* Delete */
const toDelete = ref(null);
function confirmDelete(item) {
  toDelete.value = item;
  Object.assign(state, {
    name: item.name,
    category: item.category,
    counts_as: countsAs(item),
    covers: item.covers,
  });
  confirmDeleteDialog.value = true;
}

async function removeType() {
  loading.value = true;
  try {
    const res = await fetch(`/expenditures/types/${toDelete.value.id}`, {
      method: "DELETE",
    });
    if (!res.ok) {
      const { error } = await res.json().catch(() => ({}));
      throw new Error(error || "Failed to delete cost type");
    }
    loadValues();
    store.commit("setMessage", { type: "success", text: "Cost type deleted!" });
  } catch (err) {
    store.commit("setMessage", { type: "error", text: err.message, timeout: 10000 });
  } finally {
    confirmDeleteDialog.value = false;
    loading.value = false;
  }
}

onMounted(() => {
  loadValues();
});
</script>

<style scoped>
.v-alert strong {
  font-weight: 600;
}

.v-alert .d-flex > div {
  margin-right: 20px;
}

.v-alert .d-flex > div:last-child {
  margin-right: 0;
}
</style>
