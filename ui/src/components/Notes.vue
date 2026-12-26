<template>
  <v-container class="notes" fluid>
    <div class="d-flex flex-wrap align-center ga-3 mb-5">
      <div class="flex-grow-1">
        <h2 class="text-h5 font-weight-bold">Notes</h2>
        <p class="text-body-2 text-medium-emphasis">
          Your own notes. Only you can see them.
        </p>
      </div>
      <v-btn-toggle
        v-model="view"
        color="primary"
        density="comfortable"
        divided
        mandatory
        variant="outlined"
      >
        <v-btn prepend-icon="mdi-note-text-outline" value="notes">Notes</v-btn>
        <v-btn prepend-icon="mdi-calendar-text-outline" value="dated">By date</v-btn>
        <v-btn prepend-icon="mdi-archive-outline" value="archive">Archive</v-btn>
      </v-btn-toggle>
    </div>

    <div class="tools mb-4">
      <button
        v-if="view !== 'archive'"
        class="composer"
        type="button"
        @click="openNew"
      >
        <v-icon icon="mdi-pencil-plus-outline" /> Take a note…
      </button>
      <v-text-field
        v-model="q"
        autocomplete="off"
        bg-color="white"
        class="search"
        clearable
        density="comfortable"
        hide-details
        label="Search notes"
        prepend-inner-icon="mdi-magnify"
        variant="outlined"
      />
    </div>

    <div v-if="tags.length && view !== 'archive'" class="d-flex flex-wrap ga-2 mb-5">
      <v-chip
        v-for="t in tags"
        :key="t.tag"
        :color="tag === t.tag ? 'primary' : undefined"
        prepend-icon="mdi-tag-outline"
        size="small"
        :variant="tag === t.tag ? 'flat' : 'outlined'"
        @click="tag = tag === t.tag ? null : t.tag"
      >
        {{ t.tag }}<span class="ml-1 opacity-70">{{ t.n }}</span>
      </v-chip>
    </div>

    <template v-for="section in sections" :key="section.key">
      <template v-if="section.notes.length">
        <h3 v-if="section.title" class="text-subtitle-2 text-medium-emphasis mb-2">
          {{ section.title }}
        </h3>
        <div class="grid mb-6">
          <article
            v-for="n in section.notes"
            :key="n.id"
            class="note"
            :style="paper(n.color)"
          >
            <button class="note-open" type="button" @click="openEdit(n)">
              <strong v-if="n.title" class="note-title">{{ n.title }}</strong>
              <v-chip
                v-if="n.note_date"
                class="my-1"
                :color="when(n.note_date).color"
                prepend-icon="mdi-calendar-outline"
                size="small"
                variant="flat"
              >
                {{ formatDMY(n.note_date) }} · {{ when(n.note_date).text }}
              </v-chip>
              <span v-if="n.body" class="note-body">{{ n.body }}</span>
              <span v-if="n.tags.length" class="d-flex flex-wrap ga-1 mt-1">
                <v-chip v-for="t in n.tags" :key="t" label size="x-small">{{ t }}</v-chip>
              </span>
            </button>
            <footer>
              <span class="text-caption">{{ stamp(n.updated_at) }}</span>
              <v-spacer />
              <v-btn
                v-for="a in actions(n)"
                :key="a.label"
                :aria-label="a.label"
                :icon="a.icon"
                size="small"
                :title="a.label"
                variant="text"
                @click="a.run"
              />
            </footer>
          </article>
        </div>
      </template>
    </template>

    <v-alert v-if="failed" type="error" variant="tonal">
      Your notes could not be loaded.
      <template #append>
        <v-btn size="small" variant="text" @click="load">Try again</v-btn>
      </template>
    </v-alert>
    <v-empty-state
      v-else-if="loaded && !notes.length"
      :icon="view === 'archive' ? 'mdi-archive-outline' : 'mdi-note-text-outline'"
      :text="empty.text"
      :title="empty.title"
    />

    <!-- WRITE / EDIT -->
    <v-dialog v-model="dialog" max-width="640" :persistent="changed" scrollable>
      <v-card v-if="form" class="rounded-lg" :style="paper(form.color)">
        <v-card-text
          class="pb-2"
          @keydown.ctrl.enter="save"
          @keydown.meta.enter="save"
        >
          <v-text-field
            v-model="form.title"
            autocomplete="off"
            autofocus
            class="title-field"
            hide-details
            placeholder="Title"
            variant="plain"
          />
          <v-textarea
            v-model="form.body"
            auto-grow
            hide-details
            placeholder="Write your note here"
            rows="5"
            variant="plain"
          />
          <v-row class="mt-3" dense>
            <v-col cols="12" sm="7">
              <v-combobox
                v-model="form.tags"
                chips
                closable-chips
                density="comfortable"
                hide-details
                :items="tags.map((t) => t.tag)"
                label="Tags (press Enter after each)"
                multiple
                variant="outlined"
              />
            </v-col>
            <v-col cols="12" sm="5">
              <DateField v-model="form.date" label="Date (optional)" />
            </v-col>
          </v-row>
        </v-card-text>
        <v-card-actions class="flex-wrap px-4">
          <button
            v-for="c in COLORS"
            :key="c.label"
            :aria-label="c.label"
            :aria-pressed="form.color === c.value"
            class="swatch"
            :style="{ background: c.paper }"
            :title="c.label"
            type="button"
            @click="form.color = c.value"
          />
          <v-btn
            :aria-label="form.pinned ? 'Unpin' : 'Pin to top'"
            :icon="form.pinned ? 'mdi-pin' : 'mdi-pin-outline'"
            size="small"
            :title="form.pinned ? 'Unpin' : 'Pin to top'"
            @click="form.pinned = !form.pinned"
          />
          <v-spacer />
          <v-btn @click="dialog = false">Cancel</v-btn>
          <v-btn
            color="primary"
            :disabled="!hasText"
            :loading="saving"
            variant="flat"
            @click="save"
          >Save</v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>

    <v-dialog v-model="confirmDialog" max-width="420">
      <v-card class="rounded-lg">
        <v-card-title>Delete this note?</v-card-title>
        <v-card-text>
          “{{ (toDelete?.title || toDelete?.body || "").slice(0, 80) }}” will be
          gone for good. To keep it out of the way instead, archive it.
        </v-card-text>
        <v-card-actions>
          <v-spacer />
          <v-btn @click="confirmDialog = false">Cancel</v-btn>
          <v-btn color="error" variant="flat" @click="remove">Delete</v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>
  </v-container>
</template>

<script setup>
import { computed, onBeforeUnmount, onMounted, ref, watch } from "vue";
import { useStore } from "vuex";
import moment from "moment";
import { formatDMY, toISODateOnly } from "@/utils/date.js";
import DateField from "@/components/shared/DateField.vue";

const COLORS = [
  { value: null, label: "No colour", paper: "#ffffff" },
  { value: "yellow", label: "Yellow", paper: "#fff3c4" },
  { value: "green", label: "Green", paper: "#dcf3df" },
  { value: "blue", label: "Blue", paper: "#dcebfc" },
  { value: "purple", label: "Purple", paper: "#eae2fa" },
  { value: "pink", label: "Pink", paper: "#fbdfe9" },
  { value: "orange", label: "Orange", paper: "#ffe3cf" },
  { value: "grey", label: "Grey", paper: "#e6eaee" },
];
const paper = (color) => ({
  background: COLORS.find((c) => c.value === color)?.paper || "#ffffff",
});

const store = useStore();
const notes = ref([]);
const tags = ref([]);
const q = ref("");
const tag = ref(null);
const view = ref("notes");
const loaded = ref(false);
const failed = ref(false);
const dialog = ref(false);
const form = ref(null);
const saving = ref(false);
const confirmDialog = ref(false);
const toDelete = ref(null);
let original = "";

const today = () => moment().format("YYYY-MM-DD");

const sections = computed(() => {
  if (view.value === "archive") return [{ key: "archive", notes: notes.value }];
  const split = (key, title, otherTitle, test) => [
    { key, title, notes: notes.value.filter((n) => test(n)) },
    { key: `${key}-rest`, title: otherTitle, notes: notes.value.filter((n) => !test(n)) },
  ];
  if (view.value === "dated") {
    return split("coming", "Coming up", "Past", (n) => n.note_date >= today());
  }
  const anyPinned = notes.value.some((n) => n.pinned);
  return split("pinned", "Pinned", anyPinned ? "Others" : "", (n) => n.pinned);
});

const empty = computed(() => {
  if (q.value || tag.value) return { title: "No notes match", text: "" };
  if (view.value === "archive") return { title: "Nothing archived", text: "" };
  if (view.value === "dated") {
    return {
      title: "No dated notes",
      text: "Give a note a date and it shows here, soonest first.",
    };
  }
  return {
    title: "No notes yet",
    text: "Jot down anything: things to buy, a supplier's number, an order to follow up.",
  };
});

const hasText = computed(() => !!(form.value?.title?.trim() || form.value?.body?.trim()));
const changed = computed(() => !!form.value && JSON.stringify(form.value) !== original);

/** "today", "in 5 days", "3 days ago". Orange when it is close. */
function when (date) {
  const days = moment(date).diff(moment(today()), "days");
  const plural = Math.abs(days) === 1 ? "day" : "days";
  if (days < 0) return { text: `${-days} ${plural} ago`, color: "grey-darken-1" };
  return {
    text: days === 0 ? "today" : `in ${days} ${plural}`,
    color: days <= 3 ? "orange-darken-4" : "primary",
  };
}

const stamp = (ts) => moment(ts).format("DD/MM/YYYY HH:mm");

async function api (url, method = "GET", body) {
  const res = await fetch(url, {
    method,
    ...(body && {
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
    }),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.error || "Something went wrong with your notes");
  return data;
}

const say = (text, type = "success") => store.commit("setMessage", { type, text });

let latest = 0;
async function load () {
  // Typing quickly starts several searches; only the last may fill the page.
  const mine = ++latest;
  const archived = view.value === "archive";
  const params = new URLSearchParams({ archived: archived ? 1 : 0, view: view.value });
  if (q.value) params.set("q", q.value);
  if (tag.value && !archived) params.set("tag", tag.value);
  try {
    const [list, allTags] = await Promise.all([api(`/notes?${params}`), api("/notes/tags")]);
    if (mine !== latest) return;
    notes.value = list;
    tags.value = allTags;
    failed.value = false;
    loaded.value = true;
    // The last note with the chosen tag is gone: stop filtering by it.
    if (tag.value && !allTags.some((t) => t.tag === tag.value)) tag.value = null;
  } catch {
    if (mine === latest) failed.value = true;
  }
}

let timer;
watch(q, () => {
  clearTimeout(timer);
  timer = setTimeout(load, 250);
});
watch([tag, view], load);
onMounted(load);
onBeforeUnmount(() => clearTimeout(timer));

function open (values) {
  form.value = values;
  original = JSON.stringify(values);
  dialog.value = true;
}

function openNew () {
  open({
    id: null, title: "", body: "", color: null, pinned: false, date: "",
    tags: tag.value ? [tag.value] : [],
  });
}

function openEdit (n) {
  open({
    id: n.id, title: n.title, body: n.body, color: n.color, pinned: n.pinned,
    date: n.note_date ? formatDMY(n.note_date) : "",
    tags: [...n.tags],
  });
}

async function save () {
  if (!hasText.value || saving.value) return;
  const { id, date, ...rest } = form.value;
  saving.value = true;
  try {
    await api(id ? `/notes/${id}` : "/notes", id ? "PUT" : "POST", {
      ...rest,
      title: rest.title || "",
      body: rest.body || "",
      note_date: toISODateOnly(date),
    });
    dialog.value = false;
    say(id ? "Note saved" : "Note added");
    await load();
  } catch (err) {
    say(err.message, "error");
  } finally {
    saving.value = false;
  }
}

async function patch (n, change, message) {
  try {
    await api(`/notes/${n.id}`, "PUT", change);
    if (message) say(message);
    await load();
  } catch (err) {
    say(err.message, "error");
  }
}

const actions = (n) => [
  {
    label: n.pinned ? "Unpin" : "Pin to top",
    icon: n.pinned ? "mdi-pin" : "mdi-pin-outline",
    run: () => patch(n, { pinned: !n.pinned }),
  },
  {
    label: n.archived ? "Restore" : "Archive",
    icon: n.archived ? "mdi-archive-arrow-up-outline" : "mdi-archive-arrow-down-outline",
    run: () => patch(n, { archived: !n.archived }, n.archived ? "Note restored" : "Note archived"),
  },
  {
    label: "Delete",
    icon: "mdi-delete-outline",
    run: () => {
      toDelete.value = n;
      confirmDialog.value = true;
    },
  },
];

async function remove () {
  confirmDialog.value = false;
  try {
    await api(`/notes/${toDelete.value.id}`, "DELETE");
    say("Note deleted");
    await load();
  } catch (err) {
    say(err.message, "error");
  }
}
</script>

<style scoped>
.notes {
  max-width: 1400px;
}

.tools {
  display: flex;
  flex-wrap: wrap;
  gap: 12px;
}

.composer,
.search {
  flex: 1 1 280px;
}

.composer {
  display: flex;
  align-items: center;
  gap: 12px;
  min-height: 48px;
  padding: 0 16px;
  border: 1px solid rgba(0, 0, 0, 0.2);
  border-radius: 6px;
  background: #fff;
  color: rgba(0, 0, 0, 0.65);
  text-align: left;
  cursor: text;
}

.grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(min(260px, 100%), 1fr));
  gap: 16px;
  align-items: start;
}

.note {
  border: 1px solid rgba(0, 0, 0, 0.12);
  border-radius: 10px;
  transition: box-shadow 0.15s;
}

.note:hover {
  box-shadow: 0 3px 12px rgba(0, 0, 0, 0.14);
}

.note-open {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: 4px;
  width: 100%;
  padding: 14px 16px 6px;
  text-align: left;
  cursor: pointer;
}

.note-title {
  font-size: 1.0625rem;
  overflow-wrap: anywhere;
}

.note-body {
  display: -webkit-box;
  overflow: hidden;
  font-size: 0.9375rem;
  line-height: 1.5;
  white-space: pre-wrap;
  overflow-wrap: anywhere;
  -webkit-line-clamp: 12;
  -webkit-box-orient: vertical;
}

.note footer {
  display: flex;
  align-items: center;
  padding: 0 6px 4px 16px;
  color: rgba(0, 0, 0, 0.65);
}

.title-field :deep(input) {
  font-size: 1.25rem;
  font-weight: 500;
}

.swatch {
  width: 26px;
  height: 26px;
  border: 1px solid rgba(0, 0, 0, 0.35);
  border-radius: 50%;
  cursor: pointer;
}

.swatch[aria-pressed="true"] {
  outline: 2px solid rgb(var(--v-theme-primary));
  outline-offset: 2px;
}

/* All three views have to fit beside the menu on a phone. */
@media (max-width: 600px) {
  .notes :deep(.v-btn-toggle .v-btn) {
    padding: 0 10px;
    letter-spacing: 0;
  }

  .notes :deep(.v-btn-toggle .v-btn__prepend) {
    display: none;
  }
}

.composer:focus-visible,
.note-open:focus-visible,
.swatch:focus-visible {
  outline: 2px solid rgb(var(--v-theme-primary));
  outline-offset: 2px;
}
</style>
