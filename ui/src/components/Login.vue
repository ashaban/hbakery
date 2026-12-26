<template>
  <div class="login">
    <!-- The brand poster. Its background is a flat orange, so it runs
         seamlessly into the panel around it at any screen size. -->
    <div class="login-brand">
      <img
        alt="Hanein Bakery. Mkate Halisi, Ladha Maridhawa"
        class="login-poster"
        src="/mkate.jpeg"
      />
    </div>

    <main class="login-main">
      <InstanceBadge class="login-badge" />

      <div class="login-panel">
        <h1 class="login-title">Sign in</h1>
        <p class="login-subtitle">Bakery Management System</p>

        <v-alert
          v-if="loginError"
          class="mb-6"
          density="comfortable"
          role="alert"
          type="error"
          variant="tonal"
        >
          {{ loginError }}
        </v-alert>

        <v-form @submit.prevent="authenticate">
          <label class="login-label" for="login-username">Username</label>
          <v-text-field
            id="login-username"
            v-model="state.username"
            autocapitalize="none"
            autocomplete="username"
            :autofocus="$vuetify.display.width > 900"
            class="login-field"
            color="#b94610"
            :error-messages="v$.username.$errors.map((e) => e.$message)"
            rounded="lg"
            spellcheck="false"
            variant="outlined"
          />

          <label class="login-label" for="login-password">Password</label>
          <v-text-field
            id="login-password"
            v-model="state.password"
            autocomplete="current-password"
            class="login-field"
            color="#b94610"
            :error-messages="v$.password.$errors.map((e) => e.$message)"
            rounded="lg"
            :type="passwordVisible ? 'text' : 'password'"
            variant="outlined"
          >
            <template #append-inner>
              <v-btn
                :aria-label="passwordVisible ? 'Hide password' : 'Show password'"
                density="comfortable"
                :icon="passwordVisible ? 'mdi-eye-off' : 'mdi-eye'"
                size="small"
                variant="text"
                @click="passwordVisible = !passwordVisible"
              />
            </template>
          </v-text-field>

          <v-btn
            block
            class="login-submit"
            color="#b94610"
            :loading="loading"
            rounded="lg"
            size="x-large"
            type="submit"
            variant="flat"
          >
            Sign in
          </v-btn>
        </v-form>

        <p class="login-help">
          Forgot your password? Ask your system administrator to reset it.
        </p>
      </div>
    </main>
  </div>
</template>

<script>
import { reactive, ref } from "vue";
import { useStore } from "vuex";
import { useRouter } from "vue-router";
import { useVuelidate } from "@vuelidate/core";
import { helpers, required } from "@vuelidate/validators";
import InstanceBadge from "@/components/shared/InstanceBadge.vue";

export default {
  components: { InstanceBadge },
  setup() {
    const store = useStore();
    const router = useRouter();
    const loginError = ref("");
    const passwordVisible = ref(false);
    const loading = ref(false);

    const state = reactive({
      username: "",
      password: "",
    });

    const rules = {
      username: {
        required: helpers.withMessage("Enter your username", required),
      },
      password: {
        required: helpers.withMessage("Enter your password", required),
      },
    };

    const v$ = useVuelidate(rules, state);

    async function authenticate() {
      if (loading.value || !(await v$.value.$validate())) return;

      loading.value = true;
      loginError.value = "";

      fetch("/auth/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: state.username,
          password: state.password,
        }),
      })
        .then((response) => {
          // A server fault is not a wrong password; let catch report it.
          if (response.status >= 500) {
            throw new Error(`Login failed with status ${response.status}`);
          }
          return response.json();
        })
        .then((authResp) => {
          if (!authResp.token) {
            loginError.value =
              "Wrong username or password. Check them and try again.";
            return;
          }

          // Update Vue store
          store.state.auth.token = authResp.token;
          store.state.auth.username = state.username;
          store.state.auth.name = authResp.name;
          store.state.auth.role =
            authResp.roles?.map((r) => r.display).join(", ") || "";
          store.state.auth.tasks = authResp.tasks || [];
          store.state.auth.outlets = authResp.outlets || [];

          // Save to localStorage
          localStorage.setItem("token", authResp.token);
          localStorage.setItem("username", state.username);
          localStorage.setItem("name", authResp.name);
          localStorage.setItem("role", authResp.role);
          localStorage.setItem("tasks", JSON.stringify(authResp.tasks));
          localStorage.setItem("outlets", JSON.stringify(authResp.outlets));

          store.state.denyAccess = false;

          // Start the inactivity clock for the session we just opened.
          // Without this, tracking only ever began on a page load that
          // already had a token, so someone who logged in and walked
          // away was never signed out at all.
          store.commit("updateActivity");
          store.dispatch("startActivityTracking");

          router.push("/Home");
        })
        .catch((err) => {
          console.error(err);
          loginError.value =
            "Could not reach the system. Check your connection and try again.";
        })
        .finally(() => {
          loading.value = false;
        });
    }

    return {
      passwordVisible,
      loginError,
      loading,
      state,
      authenticate,
      v$,
    };
  },
};
</script>

<style scoped>
/* Colours are taken from the poster and the bread packaging. */
.login {
  --crust: #b94610;
  --cream: #f9dca4;
  --cocoa: #4a1a10;

  /* Covers the app shell, so the page is always the full window. */
  position: fixed;
  inset: 0;
  z-index: 1010;
  display: grid;
  grid-template-columns: minmax(0, 11fr) minmax(0, 9fr);
  overflow-y: auto;
  background: #fffaf2;
  color: var(--cocoa);
}

.login-brand {
  position: sticky;
  top: 0;
  height: 100vh;
  height: 100dvh;
  display: flex;
  align-items: flex-end;
  justify-content: center;
  overflow: hidden;
  background: var(--crust);
}

/* The striped band from the foot of the bread bag: the loaf stands on it. */
.login-brand::after {
  content: "";
  position: absolute;
  inset: auto 0 0;
  height: 44px;
  background: linear-gradient(
    var(--cream) 0 5px,
    #e2600f 5px 14px,
    var(--cream) 14px 19px,
    #e2600f 19px
  );
}

.login-poster {
  display: block;
  height: min(calc(100% - 72px), 800px);
  max-width: 100%;
  object-fit: contain;
  object-position: bottom;
  /* The last rows of the photo are a dark line; tuck them under the band. */
  margin-bottom: 36px;
  /* Fade the photo's faint edge shading into the panel. */
  mask-image: linear-gradient(to right, transparent, #000 5% 90%, transparent);
}

.login-main {
  position: relative;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 88px 32px 48px;
}

.login-badge {
  position: absolute;
  top: 24px;
  right: 24px;
}

.login-panel {
  width: 100%;
  max-width: 400px;
}

.login-title {
  font-size: 2.5rem;
  font-weight: 700;
  line-height: 1.1;
  letter-spacing: -0.02em;
}

.login-subtitle {
  margin: 8px 0 36px;
  font-size: 1.0625rem;
  color: #7a564a;
}

.login-label {
  display: block;
  margin-bottom: 6px;
  font-size: 0.9375rem;
  font-weight: 500;
}

.login-field {
  margin-bottom: 12px;
}

.login-field :deep(.v-field) {
  background: #fff;
}

.login-submit {
  margin-top: 8px;
  font-size: 1.0625rem;
  font-weight: 700;
  letter-spacing: 0;
  text-transform: none;
}

.login-submit:focus-visible {
  outline: 3px solid var(--cocoa);
  outline-offset: 2px;
}

.login-help {
  margin-top: 24px;
  font-size: 0.9375rem;
  line-height: 1.5;
  color: #7a564a;
}

/* Phones and upright tablets: the poster's name becomes a banner on top. */
@media (max-width: 900px) {
  .login {
    grid-template-columns: minmax(0, 1fr);
    grid-template-rows: max-content 1fr;
  }

  .login-brand {
    position: relative;
    height: auto;
    padding-bottom: 19px;
  }

  .login-brand::after {
    height: 19px;
  }

  .login-poster {
    width: min(100%, 440px);
    height: auto;
    margin: 0;
    /* Only the top of the poster: the bakery's name. */
    aspect-ratio: 534 / 206;
    object-fit: cover;
    object-position: top;
  }

  .login-main {
    align-items: flex-start;
    padding: 40px 24px 32px;
  }

  .login-badge {
    top: 16px;
    right: 16px;
  }

  .login-title {
    font-size: 2rem;
  }

  .login-subtitle {
    margin-bottom: 28px;
  }
}
</style>
