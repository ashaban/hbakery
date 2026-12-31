<template>
  <div class="dash">
    <div class="views">
      <div aria-label="Dashboard view" class="view-tabs" role="group">
        <button :aria-pressed="costingView" type="button" @click="chooseView('costing')">
          <v-icon icon="mdi-scale-balance" size="20" /> Cost &amp; Margin
        </button>
        <button :aria-pressed="!costingView" type="button" @click="chooseView('expenses')">
          <v-icon icon="mdi-receipt-text-outline" size="20" /> Recorded expenses
        </button>
      </div>
      <p>
        {{ costingView
          ? "What each unit cost to make, deliver and sell, then the overheads of the whole bakery."
          : "Whole bakery: sales less ingredients and every expense entered. Do not add this to Cost & Margin." }}
      </p>
    </div>

    <!-- Filters -->
    <div class="dash-bar">
      <div aria-label="Period" class="periods" role="group">
        <button
          v-for="p in presets"
          :key="p.key"
          :aria-pressed="period === p.key"
          class="period"
          type="button"
          @click="choosePeriod(p.key)"
        >
          {{ p.label }}
        </button>
        <v-menu v-model="customOpen" :close-on-content-click="false">
          <template #activator="{ props: menuProps }">
            <button
              :aria-pressed="period === 'custom'"
              class="period"
              type="button"
              v-bind="menuProps"
            >
              <v-icon icon="mdi-calendar-range" size="18" />
              Choose dates
            </button>
          </template>
          <v-card class="pa-4" width="300">
            <DateField v-model="custom.from" :clearable="false" label="From" />
            <DateField v-model="custom.to" :clearable="false" label="To" />
            <p v-if="customError" class="custom-error" role="alert">{{ customError }}</p>
            <v-btn block color="#b94610" variant="flat" @click="applyCustom">Show these dates</v-btn>
          </v-card>
        </v-menu>
      </div>

      <TransitionGroup class="chips" name="chip" tag="div">
        <button
          v-for="c in chips"
          :key="c.key"
          :aria-label="`Remove filter ${c.label}`"
          class="chip"
          type="button"
          @click="c.clear"
        >
          <v-icon :icon="c.icon" size="16" />
          {{ c.label }}
          <v-icon icon="mdi-close" size="16" />
        </button>
      </TransitionGroup>

      <v-btn
        aria-label="Refresh"
        class="ml-auto"
        icon="mdi-refresh"
        :loading="loading"
        size="small"
        variant="text"
        @click="load()"
      />
    </div>

    <p v-if="stale" class="notice">
      <v-icon icon="mdi-calendar-alert" size="18" />
      No sales have been recorded since {{ dayLabel(anchor, { withYear: true }) }}, so periods end on that day.
    </p>

    <div v-if="error" class="notice bad" role="alert">
      {{ error }}
      <v-btn class="ml-2" size="small" variant="outlined" @click="load()">Try again</v-btn>
    </div>

    <!-- First load -->
    <div v-if="!data && !error" aria-label="Loading the dashboard" class="hero loading" role="status">
      <div class="dough"><span /><span /><span /></div>
    </div>

    <template v-if="data">
      <!-- The chosen figure and its days -->
      <section class="hero">
        <div class="hero-main">
          <div class="hero-figure">
            <p class="hero-greeting">{{ greeting }}</p>
            <h1 class="hero-label">{{ metric.label }}, {{ rangeText }}</h1>
            <p class="hero-value" :class="{ unknown: totals[metric.key] === null }" :title="metric.money && totals[metric.key] !== null ? `TSh ${full(totals[metric.key])}` : ''">
              <template v-if="totals[metric.key] === null">Not known yet</template>
              <template v-else>
                <small v-if="metric.money">TSh</small>
                <CountUp :duration="playing ? 200 : 1000" :format="compact" :value="totals[metric.key]" />
              </template>
            </p>
            <p v-if="delta(metric)" class="hero-delta">
              <v-icon :icon="delta(metric).icon" size="20" />
              {{ delta(metric).text }} {{ compareText }}
            </p>
            <p class="hero-note">{{ heroNote }}</p>
            <p v-if="patchyBefore" class="hero-note">
              Not compared with the {{ data.days.length }} days before: only
              {{ data.previous.sale_days }} of them have sales recorded.
            </p>
            <div class="hero-actions">
              <button class="hero-button" type="button" @click="playing ? stop() : play()">
                <v-icon :icon="playing ? 'mdi-stop' : 'mdi-play'" size="20" />
                {{ playing ? "Stop" : "Replay the period" }}
              </button>
              <button :aria-pressed="asTable" class="hero-button quiet" type="button" @click="asTable = !asTable">
                <v-icon :icon="asTable ? 'mdi-chart-bar' : 'mdi-table'" size="18" />
                {{ asTable ? "Show chart" : "Show table" }}
              </button>
            </div>
          </div>

          <div class="hero-chart">
            <div v-if="asTable" class="hero-table">
              <table>
                <thead>
                  <tr>
                    <th>{{ bucketSize === 7 ? "Week from" : "Day" }}</th>
                    <th v-for="m in metrics" :key="m.key">{{ m.label }}</th>
                  </tr>
                </thead>
                <tbody>
                  <tr v-for="(b, i) in buckets" :key="b.from" :class="{ on: bucketOn(b) }">
                    <td><button type="button" @click="pickBucket(i)">{{ b.label }}</button></td>
                    <td v-for="m in metrics" :key="m.key">{{ b[m.key] === null ? "Not known" : full(b[m.key]) }}</td>
                  </tr>
                </tbody>
              </table>
            </div>
            <v-chart
              v-else
              ref="chart"
              :aria-label="`${metric.label} by ${bucketSize === 7 ? 'week' : 'day'}. Use Show table for the figures.`"
              autoresize
              :option="chartOption"
              role="img"
              @zr:click="chartClick"
            />
          </div>
        </div>

        <!-- The production line: what was baked, riding the belt -->
        <div v-if="belt.length" class="belt">
          <div class="belt-line" :style="{ animationDuration: `${belt.length * 5}s` }">
            <div v-for="copy in 2" :key="copy" :aria-hidden="copy === 2" class="belt-set">
              <button
                v-for="p in belt"
                :key="p.id"
                class="loaf"
                :class="{ on: picked.product === p.id }"
                :tabindex="copy === 2 ? -1 : 0"
                type="button"
                @click="toggle('product', p.id)"
              >
                <strong>{{ p.name }}</strong>
                <span>{{ full(p.baked) }} baked</span>
              </button>
            </div>
          </div>
        </div>
      </section>

      <!-- Figures: each one switches the chart above -->
      <section aria-label="Key figures" class="tiles">
        <button
          v-for="(m, i) in metrics"
          :key="m.key"
          :aria-pressed="metric.key === m.key"
          class="tile rise"
          :style="{ '--i': i }"
          type="button"
          @click="metricKey = m.key"
        >
          <span class="tile-label"><v-icon :icon="m.icon" size="18" />{{ m.label }}</span>
          <span v-if="totals[m.key] === null" class="tile-value unknown">Not known yet</span>
          <span v-else class="tile-value">
            <CountUp :duration="playing ? 200 : 1000" :format="compact" :value="totals[m.key]" />
          </span>
          <span v-if="delta(m)" class="tile-delta" :class="delta(m).good ? 'good' : 'poor'">
            <v-icon :icon="delta(m).icon" size="16" />{{ delta(m).text }}
          </span>
          <span v-else class="tile-delta none">{{ tileNote(m) }}</span>
          <svg aria-hidden="true" class="spark" preserveAspectRatio="none" viewBox="0 0 100 28">
            <path :key="`${data.from}${data.to}`" :d="spark(m.key)" pathLength="1" vector-effect="non-scaling-stroke" />
          </svg>
          <span v-if="ignoresFilter(m)" class="tile-scope">Whole bakery</span>
        </button>
      </section>

      <div class="grid">
        <!-- Needs attention -->
        <section class="panel rise span-5">
          <header><h2>Needs attention</h2></header>
          <p v-if="!data.attention.length" class="empty">
            <v-icon color="#2f8f73" icon="mdi-check-circle" /> Nothing needs your attention right now.
          </p>
          <ul class="alerts">
            <li v-for="(a, i) in shownAttention" :key="a.title" class="rise" :style="{ '--i': i }">
              <router-link class="alert" :class="a.level" :to="a.route">
                <v-icon :icon="ALERT_ICONS[a.kind]" size="22" />
                <span>
                  <strong>{{ a.title }}</strong>
                  <small>{{ a.level === "critical" ? "Urgent. " : "" }}{{ a.detail }}</small>
                </span>
                <v-icon icon="mdi-chevron-right" size="20" />
              </router-link>
            </li>
          </ul>
          <button v-if="data.attention.length > 5" class="more" type="button" @click="allAttention = !allAttention">
            {{ allAttention ? "Show fewer" : `Show all ${data.attention.length}` }}
          </button>
        </section>

        <!-- Where the money went -->
        <section class="panel rise span-7">
          <header>
            <h2>{{ costingView ? "From sales to margin" : "Where the money went" }}</h2>
            <p>{{ stepsNote }}</p>
          </header>
          <div v-if="steps.some((s) => s.amount)" class="steps">
            <div v-for="s in steps" :key="s.key" class="step-group">
              <component
                :is="s.parts?.length ? 'button' : 'div'"
                :aria-expanded="s.parts?.length ? openStep === s.key : undefined"
                class="step"
                :type="s.parts?.length ? 'button' : undefined"
                @click="s.parts?.length && (openStep = openStep === s.key ? null : s.key)"
              >
                <span class="step-name">
                  {{ s.label }}
                  <v-icon v-if="s.parts?.length" :icon="openStep === s.key ? 'mdi-chevron-up' : 'mdi-chevron-down'" size="16" />
                </span>
                <span class="step-track">
                  <span v-if="s.amount" class="step-bar" :class="s.kind" :style="{ left: `${s.left}%`, width: `${s.width}%` }" />
                </span>
                <span class="step-value">{{ s.amount === null ? "Not known" : `${s.kind === "cost" && s.amount ? "−" : ""}${compact(s.amount)}` }}</span>
              </component>
              <v-expand-transition>
                <ul v-if="openStep === s.key" class="parts">
                  <li v-for="p in s.parts" :key="p.name">
                    <span>{{ p.name }}</span><span>{{ full(p.amount) }}</span>
                  </li>
                </ul>
              </v-expand-transition>
            </div>
          </div>
          <p v-else class="empty">No sales or costs recorded {{ rangeText }}.</p>
          <p v-if="costingView" class="foot">
            <template v-if="costs.fullLines">Margin is before overheads, which are taken off below.</template>
            <template v-else>What is left here is not the margin, because some costs are still missing.</template>
          </p>
          <p v-else class="foot">
            Costs covering several days are spread over those days.
            <template v-if="moneySteps.excluded">
              Owner drawings and similar, TSh {{ compact(moneySteps.excluded) }}, are not counted.
            </template>
            Ingredients bought in the full period: TSh {{ compact(bought) }}.
          </p>
        </section>

        <!-- Days still to be typed in -->
        <section class="panel rise span-5">
          <header>
            <h2>Days with missing records</h2>
            <p>Tap a day to see what is missing</p>
          </header>
          <RecordsCalendar :anchor="anchor" :records="data.records" :today="data.today" />
        </section>

        <section class="panel rise span-7">
          <header>
            <h2>Sales forecast</h2>
            <p>{{ forecastFor }}, from the last eight weeks whatever dates you choose</p>
            <div class="switch" role="group">
              <button v-for="n in [7, 14]" :key="n" :aria-pressed="forecastDays === n" type="button" @click="forecastDays = n">{{ n }} days</button>
            </div>
          </header>
          <SalesForecast :forecast="forecast" :product="picked.product" :products="products" :who="forecastFor" />
        </section>

        <template v-if="costingView">
          <!-- Overheads off the margin -->
          <section class="panel rise span-5">
            <header>
              <h2>Profit after overheads</h2>
              <p>Whole bakery, {{ rangeText }}</p>
            </header>
            <div class="steps">
              <div v-for="s in profitSteps" :key="s.key" class="step">
                <span class="step-name">{{ s.label }}</span>
                <span class="step-track">
                  <span v-if="s.amount" class="step-bar" :class="s.kind" :style="{ left: `${s.left}%`, width: `${s.width}%` }" />
                </span>
                <span class="step-value">{{ s.amount === null ? "Not known" : `${s.kind === "cost" && s.amount ? "−" : ""}${compact(s.amount)}` }}</span>
              </div>
            </div>
            <ul v-if="profitWarnings.length" class="cautions">
              <li v-for="w in profitWarnings" :key="w"><v-icon icon="mdi-alert-outline" size="18" /> {{ w }}</li>
            </ul>
            <p class="foot">
              <template v-if="running.shared">
                Overheads include TSh {{ compact(running.shared) }} that is a share of costs covering several days.
              </template>
              Pay for managers and the watchman counts only if it is entered under Expenditures.
            </p>
          </section>

          <section class="panel rise span-7">
            <header>
              <h2>Running costs in detail</h2>
              <p>Everything entered under Expenditures, whole bakery, {{ rangeText }}</p>
              <div class="switch" role="group">
                <button :aria-pressed="!runningList" type="button" @click="runningList = false">Chart</button>
                <button :aria-pressed="runningList" type="button" @click="runningList = true">List</button>
              </div>
            </header>
            <p v-if="!runningGroups.length" class="empty">No running costs recorded {{ rangeText }}.</p>
            <div v-else class="running">
              <div v-if="runningList" class="running-lists">
                <div v-for="g in runningGroups" :key="g.key">
                  <h3>{{ g.label }}<b>{{ full(g.amount) }}</b></h3>
                  <ul class="parts">
                    <li v-for="p in g.parts" :key="p.name"><span>{{ p.name }}</span><span>{{ full(p.amount) }}</span></li>
                  </ul>
                </div>
              </div>
              <v-chart v-else :key="fontLoads" aria-label="Running costs, split into those already in the margin and overheads" autoresize class="chart" :option="runningOption" role="img" />
              <p class="foot">
                Only overheads are taken off. The rest, such as truck fuel, is already part of what each unit costs.
                <template v-if="running.excluded">Owner drawings and similar, TSh {{ compact(running.excluded) }}, are not counted.</template>
                {{ " " }}<router-link v-if="store.getters.hasTask('can_see_settings')" to="/DatabaseSettings?open=CostTypes">Change what counts as an overhead</router-link>
              </p>
            </div>
          </section>

          <!-- How much of the costing is filled in -->
          <section class="panel rise span-5">
            <header>
              <h2>Is the costing complete?</h2>
              <p>A margin is shown only for sales where all five costs are known</p>
            </header>
            <template v-if="costs.lines">
              <p class="ready">
                <strong><CountUp :format="(n) => `${share(n)}%`" :value="costs.fullShare" /></strong>
                {{ full(costs.fullLines) }} of {{ full(costs.lines) }} sale lines and give-outs are fully costed
              </p>
              <ul class="layers">
                <li v-for="(l, i) in costs.layers" :key="l.name">
                  <span>{{ l.name }}</span>
                  <span class="layer-track"><span :style="{ width: `${(l.lines / costs.lines) * 100}%`, background: PALETTE[i] }" /></span>
                  <b>{{ share((l.lines / costs.lines) * 100) }}%</b>
                </li>
              </ul>
              <template v-if="gaps.length">
                <h3>What is missing, and how to fix it</h3>
                <ul class="gaps">
                  <li v-for="g in gaps" :key="g.reason">
                    <span>{{ g.reason }}<small>{{ full(g.lines) }} lines. {{ fixFor(g.reason).text }}</small></span>
                    <router-link v-if="fixFor(g.reason).to" :to="fixFor(g.reason).to">Open</router-link>
                  </li>
                </ul>
              </template>
            </template>
            <p v-else class="empty">Nothing was sold or given out {{ rangeText }}.</p>
          </section>

          <section class="panel rise span-7 fill">
            <header>
              <h2>What one unit costs</h2>
              <p>TSh per unit, against the average price it sold at. Costs not known are left out.</p>
            </header>
            <v-chart
              v-if="unitCosts.length"
              aria-label="Cost of one unit of each product, by type of cost, with its selling price"
              autoresize
              :option="unitOption"
              role="img"
              :style="{ minHeight: `${100 + unitCosts.length * 38}px` }"
            />
            <p v-else class="empty">Nothing was sold or given out {{ rangeText }}.</p>
          </section>

          <section class="panel rise span-8">
            <header>
              <h2>Cost of bread over time</h2>
              <p>{{ bucketSize === 7 ? "By week" : "Day by day" }}, including bread given out. Only costs that are known</p>
            </header>
            <v-chart aria-label="Known costs over time, by type of cost" autoresize class="chart" :option="layersOption" role="img" />
          </section>
        </template>

        <!-- Money in against money out -->
        <section v-if="!costingView" class="panel rise span-8">
          <header>
            <h2>Money in and out</h2>
            <p>Whole bakery. Costs are ingredients used plus running costs</p>
            <div class="switch" role="group">
              <button :aria-pressed="!runningTotal" type="button" @click="runningTotal = false">
                {{ bucketSize === 7 ? "Weekly" : "Daily" }}
              </button>
              <button :aria-pressed="runningTotal" type="button" @click="runningTotal = true">Running total</button>
            </div>
          </header>
          <v-chart aria-label="Sales, money collected and costs over time" autoresize class="chart" :option="linesOption" role="img" />
        </section>

        <section class="panel rise span-4">
          <header>
            <h2>Share of sales</h2>
            <p>Tap a slice to follow it</p>
            <div class="switch" role="group">
              <button :aria-pressed="shareBy === 'product'" type="button" @click="shareBy = 'product'">Product</button>
              <button :aria-pressed="shareBy === 'outlet'" type="button" @click="shareBy = 'outlet'">Outlet</button>
            </div>
          </header>
          <v-chart
            v-if="slices.length"
            :key="shareBy"
            :aria-label="`Share of sales by ${shareBy}`"
            autoresize
            class="chart"
            :option="donutOption"
            role="img"
            @click="(e) => e.data.id && toggle(shareBy, e.data.id)"
          />
          <p v-else class="empty">No sales {{ rangeText }}.</p>
        </section>

        <section v-if="costingView" class="panel rise span-12">
          <header>
            <h2>Sold below the usual price</h2>
            <p>Against the price most sales of that bread had in the same week, {{ rangeText }}</p>
            <div v-if="belowUsual.lines.length" class="switch" role="group">
              <button :aria-pressed="belowBy === 'outlet'" type="button" @click="belowBy = 'outlet'">Outlet</button>
              <button :aria-pressed="belowBy === 'product'" type="button" @click="belowBy = 'product'">Product</button>
            </div>
          </header>
          <template v-if="belowUsual.lines.length">
            <BelowUsual
              :below="belowUsual"
              :by="belowBy"
              :outlet="picked.outlet"
              :outlets="outlets"
              :product="picked.product"
              :products="products"
              @pick="toggle"
            />
            <p class="foot">
              Damaged and rejected bread is not counted. The margin already uses the real selling price, so do not take this off again.
            </p>
          </template>
          <p v-else class="empty">No good bread was sold below its usual price {{ rangeText }}.</p>
        </section>

        <!-- Products -->
        <section class="panel rise span-6">
          <header>
            <h2>Products</h2>
            <p>Tap one to follow it everywhere</p>
            <div class="switch" role="group">
              <button v-if="costingView" :aria-pressed="productBy === 'margin'" type="button" @click="productBy = 'margin'">Margin</button>
              <button :aria-pressed="productBy === 'amount'" type="button" @click="productBy = 'amount'">Sales</button>
              <button :aria-pressed="productBy === 'sold'" type="button" @click="productBy = 'sold'">Units</button>
            </div>
          </header>
          <RaceBars
            :format="compact"
            :rows="productBars"
            :selected="picked.product"
            @pick="toggle('product', $event)"
          />
          <p v-if="!productBars.length" class="empty">No products sold or baked in this period.</p>
        </section>

        <!-- Outlets -->
        <section class="panel rise span-6">
          <header>
            <h2>Cars and shops</h2>
            <p>Tap one to follow it everywhere</p>
            <div v-if="costingView" class="switch" role="group">
              <button :aria-pressed="outletBy === 'margin'" type="button" @click="outletBy = 'margin'">Margin</button>
              <button :aria-pressed="outletBy === 'amount'" type="button" @click="outletBy = 'amount'">Sales</button>
            </div>
          </header>
          <RaceBars :format="compact" :row-height="76" :rows="outletBars" :selected="picked.outlet" @pick="toggle('outlet', $event)" />
          <p v-if="!outletBars.length" class="empty">No outlet sold anything in this period.</p>
          <template v-if="weekdayTop">
            <h3>Average sales by weekday</h3>
            <v-chart aria-label="Average sales by weekday" autoresize class="radar" :option="radarOption" role="img" />
          </template>
        </section>

        <section class="panel rise span-7">
          <header>
            <h2>What makes up sales</h2>
            <p>Best sellers {{ bucketSize === 7 ? "each week" : "each day" }}{{ picked.outlet === null ? "" : `, ${outlets.get(picked.outlet)?.name}` }}</p>
          </header>
          <v-chart aria-label="Sales over time, split by product" autoresize class="chart" :option="areasOption" role="img" />
        </section>

        <section class="panel rise span-5">
          <header>
            <h2>Baked against sold</h2>
            <p>Units, whole bakery, {{ rangeText }}</p>
          </header>
          <v-chart aria-label="Units baked and sold by product" autoresize class="chart" :option="pairsOption" role="img" />
        </section>

        <section v-if="!costingView" class="panel rise span-12">
          <header>
            <h2>Running costs in detail</h2>
            <p>A bigger block is a bigger cost, {{ rangeText }}. Ingredients are not included.</p>
          </header>
          <v-chart v-if="costGroups.length" :key="fontLoads" aria-label="Running costs by type" autoresize class="chart" :option="treeOption" role="img" />
          <p v-else class="empty">No running costs recorded {{ rangeText }}.</p>
        </section>

        <!-- Ingredients -->
        <section class="panel rise span-12">
          <header>
            <h2>How long ingredients will last</h2>
            <p>Stock now, at the pace of the last 30 days of baking. A full sack is 30 days or more.</p>
          </header>
          <div class="sacks">
            <IngredientSack
              v-for="item in sacks"
              :key="item.id"
              :active="sack?.id === item.id"
              :item="item"
              @click="sackId = item.id"
            />
          </div>
          <Transition mode="out-in" name="swap">
            <dl v-if="sack" :key="sack.id" class="sack-detail">
              <div><dt>Ingredient</dt><dd>{{ sack.name }}</dd></div>
              <div><dt>In stock</dt><dd>{{ amount(sack.balance) }} {{ sack.unit }}</dd></div>
              <div><dt>Used per day</dt><dd>{{ amount(sack.per_day) }} {{ sack.unit }}</dd></div>
              <div><dt>Used this period</dt><dd>{{ amount(sack.used) }} {{ sack.unit }}</dd></div>
              <div><dt>Cost of what was used</dt><dd>TSh {{ full(sack.used_cost) }}</dd></div>
              <div><dt>Bought this period</dt><dd>TSh {{ full(sack.bought_cost) }}</dd></div>
            </dl>
          </Transition>
        </section>

        <!-- Baking -->
        <section class="panel rise span-5">
          <header>
            <h2>Baking results</h2>
            <p>{{ picked.product ? products.get(picked.product)?.name : "All products" }}, {{ rangeText }}</p>
          </header>
          <template v-if="baking.total">
            <div class="oven">
              <svg aria-hidden="true" viewBox="0 0 120 120">
                <circle class="ring-back" cx="60" cy="60" r="50" />
                <circle
                  class="ring"
                  cx="60" cy="60" pathLength="100" r="50"
                  :style="{ strokeDasharray: `${goodShare} 100` }"
                />
              </svg>
              <div class="oven-text">
                <strong><CountUp :format="(n) => `${n.toFixed(1)}%`" :value="goodShare" /></strong>
                <span>came out good</span>
              </div>
            </div>
            <dl class="facts">
              <div><dt>Planned</dt><dd>{{ full(baking.planned) }}</dd></div>
              <div><dt>Baked</dt><dd>{{ full(baking.total) }}</dd></div>
              <div><dt><v-icon color="#d98a00" icon="mdi-alert" size="16" /> Damaged</dt><dd>{{ full(baking.damaged) }}</dd></div>
              <div><dt><v-icon color="#c62828" icon="mdi-close-circle" size="16" /> Rejected</dt><dd>{{ full(baking.reject) }}</dd></div>
            </dl>
          </template>
          <p v-else class="empty">No baking recorded {{ rangeText }}.</p>
          <template v-if="data.reasons.length">
            <h3>Why output differed from the plan, full period</h3>
            <p class="tags">
              <span v-for="r in data.reasons" :key="r.name">{{ r.name }} <b>{{ r.n }}</b></span>
            </p>
          </template>
          <template v-if="data.give_outs.length">
            <h3>Given out or written off, full period</h3>
            <ul class="lines">
              <li v-for="g in data.give_outs" :key="g.reason">
                <span>{{ title(g.reason) }}, {{ full(g.qty) }} units</span><b>TSh {{ compact(g.value) }}</b>
              </li>
            </ul>
          </template>
        </section>

        <!-- Finished goods -->
        <section class="panel rise span-7">
          <header>
            <h2>Bread in stock now</h2>
            <p>{{ full(stockTotal.units) }} good units worth TSh {{ compact(stockTotal.value) }} at list price</p>
          </header>
          <div v-if="stockTable.rows.length" class="heat">
            <table>
              <thead>
                <tr>
                  <th>Product</th>
                  <th v-for="o in stockTable.outlets" :key="o.id">{{ o.name }}</th>
                </tr>
              </thead>
              <tbody>
                <tr v-for="r in stockTable.rows" :key="r.id" :class="{ dim: picked.product && picked.product !== r.id }">
                  <th scope="row">{{ r.name }}</th>
                  <td
                    v-for="(q, i) in r.cells"
                    :key="i"
                    :class="{ negative: q < 0 }"
                    :style="heat(q)"
                  >
                    {{ q ? full(q) : "" }}
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
          <p v-else class="empty">No finished goods in stock.</p>
        </section>

        <!-- Debts -->
        <section class="panel rise span-7">
          <header>
            <h2>Money customers owe</h2>
            <p>TSh {{ full(debtTotal) }} from {{ data.debtors.length }} customers, as of now</p>
          </header>
          <ul v-if="data.debtors.length" class="debts">
            <li v-for="d in data.debtors.slice(0, 7)" :key="d.id">
              <span class="debt-name">{{ d.name }}<small>oldest {{ d.oldest_days }} days</small></span>
              <span class="debt-track"><span :style="{ width: `${(d.balance / data.debtors[0].balance) * 100}%` }" /></span>
              <b>{{ full(d.balance) }}</b>
            </li>
          </ul>
          <p v-else class="empty">Nobody owes the bakery anything.</p>
          <router-link v-if="data.debtors.length > 7" class="more" to="/DebtorsReport">See all debtors</router-link>
        </section>

        <!-- Coming up -->
        <section class="panel rise span-5">
          <header><h2>Today and coming up</h2></header>
          <ul class="lines">
            <li v-for="s in data.shifts" :key="s.name">
              <span><v-icon icon="mdi-account-clock-outline" size="18" /> {{ s.name }}, {{ s.starts }} to {{ s.ends }}</span>
              <b>{{ s.people }} people</b>
            </li>
            <li v-for="b in data.planned" :key="b.batch_code">
              <span><v-icon icon="mdi-stove" size="18" /> {{ dayLabel(b.at.slice(0, 10)) }} {{ b.at.slice(11) }}, {{ b.products }} products</span>
              <b>{{ full(b.units) }} units</b>
            </li>
            <li v-if="!data.shifts.length && !data.planned.length" class="empty">
              No shifts or batches scheduled.
            </li>
          </ul>
          <h3>Other balances</h3>
          <ul class="lines">
            <li><span>Loans to be paid back</span><b>TSh {{ full(data.loans_out) }}</b></li>
            <li><span>Money the bakery owes</span><b>TSh {{ full(data.payables) }}</b></li>
          </ul>
        </section>
      </div>
    </template>
  </div>
</template>

<script setup>
import { computed, onBeforeUnmount, onMounted, reactive, ref, watch } from "vue";
import { useStore } from "vuex";
import moment from "moment";
import { use } from "echarts/core";
import VChart from "vue-echarts";
import { CanvasRenderer } from "echarts/renderers";
import { BarChart, LineChart, PieChart, RadarChart, ScatterChart, TreemapChart } from "echarts/charts";
import { GridComponent, LegendComponent, RadarComponent, TooltipComponent } from "echarts/components";
import DateField from "@/components/shared/DateField.vue";
import BelowUsual from "./BelowUsual.vue";
import CountUp from "./CountUp.vue";
import IngredientSack from "./IngredientSack.vue";
import RaceBars from "./RaceBars.vue";
import RecordsCalendar from "./RecordsCalendar.vue";
import SalesForecast from "./SalesForecast.vue";
import {
  bakedAndSold, costTreemap, layerColumns, moneyLines, PALETTE, productAreas, shareDonut,
  unitCostBars, weekdayRadar,
} from "./charts";
import {
  compact, COST_LAYERS, dayLabel, full, reducedMotion, shiftDay, sumKnown, useDashboard, VIEWS,
} from "./dashboard";
import { forecastSales } from "./forecast";

use([
  CanvasRenderer, BarChart, LineChart, PieChart, RadarChart, ScatterChart, TreemapChart,
  GridComponent, LegendComponent, RadarComponent, TooltipComponent,
]);

const ALERT_ICONS = {
  ingredient: "mdi-sack",
  production: "mdi-stove",
  stock: "mdi-package-variant",
  outlet: "mdi-store-alert",
  money: "mdi-cash-remove",
  debt: "mdi-account-cash",
};
// A single day is shown inside its two weeks, so there is something to
// compare it with.
const CONTEXT_DAYS = 14;
const STALE_DAYS = 3;
const MAX_DAYS = 366;

const store = useStore();
const data = ref(null);
const loading = ref(false);
const error = ref("");
const {
  picked, products, outlets, series, totals, before, patchyBefore, unitsSold,
  productRows, outletRows, moneySteps, baking, weekdays, bakedSold, bakeryDays, leaders,
  runningCosts: running, belowUsual, costs, productCosts, outletCosts, unitCosts, layerDays, gaps,
} = useDashboard(data);

// ── Period ───────────────────────────────────────────────────────────
const today = moment().format("YYYY-MM-DD");
// The day periods end on: today, or the last sale when nothing is newer.
const anchor = ref(today);
const stale = computed(() => anchor.value !== today);
const period = ref("30");
const custom = reactive({ from: "", to: "" });
const customOpen = ref(false);
const customError = ref("");

const presets = computed(() => [
  { key: "today", label: stale.value ? "Last day" : "Today" },
  { key: "yesterday", label: stale.value ? "Day before" : "Yesterday" },
  { key: "7", label: "7 days" },
  { key: "30", label: "30 days" },
  { key: "month", label: stale.value ? dayLabel(anchor.value).split(" ")[1] : "This month" },
  { key: "year", label: stale.value ? anchor.value.slice(0, 4) : "This year" },
]);

function periodDates() {
  const end = anchor.value;
  switch (period.value) {
    case "today": return { from: shiftDay(end, 1 - CONTEXT_DAYS), to: end, single: true };
    case "yesterday": return { from: shiftDay(end, -CONTEXT_DAYS), to: shiftDay(end, -1), single: true };
    case "month": return { from: `${end.slice(0, 7)}-01`, to: end };
    case "year": return { from: `${end.slice(0, 4)}-01-01`, to: end };
    case "custom": return {
      from: moment(custom.from, "DD/MM/YYYY").format("YYYY-MM-DD"),
      to: moment(custom.to, "DD/MM/YYYY").format("YYYY-MM-DD"),
    };
    default: return { from: shiftDay(end, 1 - Number(period.value)), to: end };
  }
}

function choosePeriod(key) {
  period.value = key;
  load();
}

function applyCustom() {
  const a = moment(custom.from, "DD/MM/YYYY", true);
  const b = moment(custom.to, "DD/MM/YYYY", true);
  if (!a.isValid() || !b.isValid()) customError.value = "Choose both dates.";
  else if (b.isBefore(a)) customError.value = "The start date must be before the end date.";
  else if (b.diff(a, "days") >= MAX_DAYS) customError.value = "Choose one year or less.";
  else {
    customError.value = "";
    customOpen.value = false;
    choosePeriod("custom");
  }
}

// The cost blocks are drawn once, so if that happens before Roboto arrives they
// keep the fallback font. Draw them again when fonts finish loading.
const fontLoads = ref(0);
const fontsLoaded = () => { fontLoads.value++; };
onMounted(() => document.fonts.addEventListener("loadingdone", fontsLoaded));
onBeforeUnmount(() => document.fonts.removeEventListener("loadingdone", fontsLoaded));

let request = 0;
async function load() {
  stop();
  const mine = ++request;
  const { from, to, single } = periodDates();
  loading.value = true;
  error.value = "";
  try {
    const res = await fetch(`/reports/main-dashboard?from=${from}&to=${to}`);
    if (mine !== request) return;
    if (res.status === 403) {
      throw new Error("You don't have permission to see this yet. If it was just given to you, sign out and in again.");
    }
    if (!res.ok) throw new Error("The dashboard could not be loaded. Check your connection.");
    const body = await res.json();
    if (mine !== request) return;

    // Nothing entered for a while: end on the last recorded day instead of
    // opening on a screen of zeros. Only when the page first opens.
    if (!data.value && !stale.value && body.latest_sale && body.latest_sale < shiftDay(today, -STALE_DAYS)) {
      anchor.value = body.latest_sale;
      await load();
      return;
    }
    const last = body.days.length - 1;
    const first = !data.value;
    picked.range = single ? [last, last] : null;
    data.value = body;
    if (first) chooseView(view.value);
  } catch (err) {
    if (mine !== request) return;
    console.error("Dashboard load failed:", err);
    error.value = err instanceof TypeError
      ? "The dashboard could not be loaded. Check your connection."
      : err.message;
  } finally {
    if (mine === request) loading.value = false;
  }
}

onMounted(load);
onBeforeUnmount(() => {
  request++;
  stop();
});

// ── Selections ───────────────────────────────────────────────────────
// The new costing is how the bakery is run, so it is what opens. Recorded
// expenses count some of the same money again and stay on their own view.
const view = ref("costing");
const costingView = computed(() => view.value === "costing");
const metrics = computed(() => VIEWS[view.value]);
const metricKey = ref("sales");
const metric = computed(() => metrics.value.find((m) => m.key === metricKey.value));
const productBy = ref("amount");
const outletBy = ref("amount");

function chooseView(key) {
  stop();
  // Open on the margin once there is one; until then sales says more.
  const lead = key === "costing" && totals.value.margin !== null;
  metricKey.value = lead ? "margin" : "sales";
  productBy.value = outletBy.value = lead ? "margin" : "amount";
  view.value = key;
}

function toggle(kind, id) {
  picked[kind] = picked[kind] === id ? null : id;
}

const chips = computed(() => {
  const list = [];
  if (picked.range && !playing.value) {
    list.push({ key: "day", icon: "mdi-calendar", label: pickedText.value, clear: () => (picked.range = null) });
  }
  if (picked.outlet !== null) {
    list.push({ key: "outlet", icon: "mdi-store", label: outlets.value.get(picked.outlet)?.name, clear: () => (picked.outlet = null) });
  }
  if (picked.product !== null) {
    list.push({ key: "product", icon: "mdi-bread-slice", label: products.value.get(picked.product)?.name, clear: () => (picked.product = null) });
  }
  return list;
});

const ignoresFilter = (m) =>
  ["outlet", "product"].some((k) => picked[k] !== null && !m.follows.includes(k));

const pickedText = computed(() => {
  if (!picked.range || !data.value) return "";
  const [a, b] = picked.range.map((i) => data.value.days[i]);
  return a === b ? dayLabel(a, { withWeekday: true }) : `${dayLabel(a)} to ${dayLabel(b)}`;
});
const rangeText = computed(() => {
  if (picked.range) return pickedText.value;
  const { from, to } = data.value;
  const sameYear = from.slice(0, 4) === to.slice(0, 4);
  return `${dayLabel(from, { withYear: !sameYear })} to ${dayLabel(to, { withYear: true })}`;
});

// ── Headline ─────────────────────────────────────────────────────────
const greeting = computed(() => {
  const h = new Date().getHours();
  const part = h < 12 ? "morning" : h < 17 ? "afternoon" : "evening";
  const name = (store.state.auth.name || "").split(" ")[0];
  return `Good ${part}${name ? `, ${name}` : ""}`;
});

/** Never rounds up to 100% or down to 0% while something is outstanding. */
const share = (n) => (n > 99 && n < 100 ? 99 : n > 0 && n < 1 ? "<1" : Math.round(n));
const partCosted = computed(() => costs.value.lines > 0 && costs.value.fullLines < costs.value.lines);

function tileNote(m) {
  if (!m.costed || !partCosted.value) return "No comparison";
  if (m.key === "margin") return costs.value.fullLines ? `From ${share(costs.value.fullShare)}% of lines` : "Costs missing";
  return totals.value[m.key] ? "Some costs missing" : "No comparison";
}

const heroNote = computed(() => {
  if (ignoresFilter(metric.value)) return "This figure covers the whole bakery, not just what you picked.";
  const t = totals.value;
  switch (metric.value.key) {
    case "sales": return `${full(unitsSold.value)} units sold`;
    case "margin": {
      const c = costs.value;
      if (!c.lines) return "Nothing was sold or given out";
      if (c.margin === null) return "No sale here has all five costs recorded yet. See what is missing below.";
      const pct = c.marginShare === null ? "" : `${c.marginShare.toFixed(1)}% of sales, before overheads. `;
      return partCosted.value ? `${pct}From the ${share(c.fullShare)}% of lines that are fully costed.` : pct;
    }
    case "cost":
      return partCosted.value ? "Only costs that are known, so the real cost is higher" : "All five costs, including bread given out";
    case "giveOuts":
      return partCosted.value ? "Known costs of bread given out or written off" : "What the bread given out or written off cost";
    case "collected": return "Payments with sales, plus old debts paid back";
    case "ingredients": return "At the price each ingredient was bought for";
    case "expenses": return "Everything recorded under expenditures that affects profit";
    case "profit":
      if (picked.range && !playing.value) {
        return "Baking counts on the day it was done, so a single day can look off if the bread sold on another";
      }
      return t.sales && picked.outlet === null && picked.product === null
      ? `${((t.profit / t.sales) * 100).toFixed(1)}% of sales, after ingredients and running costs`
      : "Sales after ingredients and running costs";
    default: return `${full(baking.value.damaged + baking.value.reject)} damaged or rejected`;
  }
});

const compareText = computed(() => {
  if (!picked.range) return `on the ${data.value.days.length} days before`;
  return picked.range[0] === picked.range[1] ? "on the same day a week earlier" : "on the week before";
});

function delta(m) {
  const was = before.value?.[m.key];
  // A percentage of zero, or of a loss, means nothing.
  if (!was || was < 0 || playing.value || totals.value[m.key] === null) return null;
  const pct = ((totals.value[m.key] - was) / was) * 100;
  if (Math.abs(pct) < 0.05) return null;
  const up = pct > 0;
  return {
    icon: up ? "mdi-arrow-up" : "mdi-arrow-down",
    text: `${Math.abs(pct) >= 1000 ? full(Math.abs(pct)) : Math.abs(pct).toFixed(1)}%`,
    good: up !== !!m.lowerIsBetter,
  };
}

// ── Chart ────────────────────────────────────────────────────────────
const chart = ref(null);
const asTable = ref(false);
// Past about three months a bar per day is too thin to read or to tap.
const bucketSize = computed(() => (data.value?.days.length > 92 ? 7 : 1));

const buckets = computed(() => {
  const days = data.value.days;
  const out = [];
  for (let i = 0; i < days.length; i += bucketSize.value) {
    const to = Math.min(i + bucketSize.value, days.length) - 1;
    const b = { from: i, to, label: dayLabel(days[i], { withWeekday: bucketSize.value === 1 }) };
    for (const m of metrics.value) b[m.key] = sumKnown(series.value[m.key].slice(i, to + 1));
    out.push(b);
  }
  return out;
});

const bucketOn = (b) => !!picked.range && b.from >= picked.range[0] && b.to <= picked.range[1];

function pickBucket(i) {
  stop();
  const b = buckets.value[i];
  if (!b) return;
  const same = picked.range && picked.range[0] === b.from && picked.range[1] === b.to;
  picked.range = same ? null : [b.from, b.to];
}

// The whole column is the target, not just the bar, so a small day is as
// easy to tap as a big one.
function chartClick(event) {
  const point = [event.offsetX, event.offsetY];
  if (!chart.value?.containPixel("grid", point)) return;
  pickBucket(Math.round(chart.value.convertFromPixel({ seriesIndex: 0 }, point)[0]));
}

const chartOption = computed(() => {
  const m = metric.value;
  const cream = "rgba(255, 240, 214, 0.85)";
  return {
    animation: !reducedMotion(),
    animationDuration: 700,
    animationEasing: "cubicOut",
    animationDelay: (i) => i * (600 / buckets.value.length),
    animationDurationUpdate: playing.value ? 120 : 600,
    animationDelayUpdate: 0,
    grid: { left: 4, right: 18, top: 14, bottom: 4, containLabel: true },
    tooltip: {
      trigger: "axis",
      axisPointer: { type: "shadow", shadowStyle: { color: "rgba(255, 240, 214, 0.12)" } },
      borderWidth: 0,
      padding: [10, 14],
      textStyle: { color: "#4a1a10", fontFamily: "Roboto, sans-serif" },
      formatter: ([p]) => {
        const b = buckets.value[p.dataIndex];
        const when = bucketSize.value === 7 ? `Week from ${b.label}` : b.label;
        return `${when}<br><b style="font-size:16px">${b[m.key] === null ? "Not known" : `${m.money ? "TSh " : ""}${full(b[m.key])}`}</b>`;
      },
    },
    xAxis: {
      type: "category",
      data: buckets.value.map((b) => dayLabel(data.value.days[b.from])),
      axisLine: { lineStyle: { color: "rgba(255, 240, 214, 0.4)" }, onZero: true },
      axisTick: { show: false },
      axisLabel: { color: cream, hideOverlap: true, fontSize: 12 },
    },
    yAxis: {
      type: "value",
      splitNumber: 4,
      splitLine: { lineStyle: { color: "rgba(255, 240, 214, 0.16)" } },
      axisLabel: { color: cream, fontSize: 12, formatter: (v) => (v ? compact(v).replace(".0M", "M") : "0") },
    },
    series: [{
      type: "bar",
      barMaxWidth: 24,
      barCategoryGap: "25%",
      data: buckets.value.map((b) => ({
        value: b[m.key],
        itemStyle: {
          color: "#fbdfa8",
          opacity: !picked.range || bucketOn(b) ? 1 : 0.3,
          borderRadius: b[m.key] < 0 ? [0, 0, 4, 4] : [4, 4, 0, 0],
        },
      })),
    }],
  };
});

function spark(key) {
  const values = buckets.value.map((b) => b[key]).filter((v) => v !== null);
  const low = Math.min(0, ...values);
  const span = Math.max(...values, 0) - low || 1;
  const step = 100 / Math.max(1, values.length - 1);
  return values
    .map((v, i) => `${i ? "L" : "M"}${(i * step).toFixed(1)} ${(26 - ((v - low) / span) * 24).toFixed(1)}`)
    .join("");
}

// ── Supporting charts ────────────────────────────────────────────────
const runningTotal = ref(false);
const bucketLabels = computed(() => buckets.value.map((b) => dayLabel(data.value.days[b.from])));
// During a replay the lines are drawn only as far as it has got.
const shown = computed(() =>
  playing.value && picked.range
    ? buckets.value.filter((b) => b.to <= picked.range[1]).length
    : buckets.value.length,
);
const bucketed = (values) =>
  buckets.value.map((b) => values.slice(b.from, b.to + 1).reduce((t, v) => t + v, 0));

const linesOption = computed(() => {
  const { sales, collected } = bakeryDays.value;
  // Taken from sales and profit, which are always whole-bakery.
  const costs = sales.map((v, i) => v - series.value.profit[i]);
  const shape = (values) => {
    const out = bucketed(values);
    if (!runningTotal.value) return out;
    let sum = 0;
    return out.map((v) => (sum += v));
  };
  return moneyLines({
    labels: bucketLabels.value, sales: shape(sales), collected: shape(collected),
    costs: shape(costs), shown: shown.value, live: playing.value,
  });
});

const colorOf = (kind, id) => PALETTE[leaders.value[kind].indexOf(id)];
const shareBy = ref("product");
const slices = computed(() => {
  const kind = shareBy.value;
  const rows = (kind === "product" ? productRows : outletRows).value.filter((r) => r.amount > 0);
  const named = leaders.value[kind].slice(0, PALETTE.length)
    .map((id) => rows.find((r) => r.id === id)).filter(Boolean)
    .map((r) => ({ id: r.id, name: r.name, value: r.amount, color: colorOf(kind, r.id) }));
  const rest = rows.filter((r) => !colorOf(kind, r.id)).reduce((t, r) => t + r.amount, 0);
  return rest > 0 ? [...named, { id: null, name: "Others", value: rest }] : named;
});
const donutOption = computed(() =>
  shareDonut({ slices: slices.value, picked: picked[shareBy.value], live: playing.value }),
);

const areasOption = computed(() => {
  const top = leaders.value.product.slice(0, PALETTE.length);
  const layers = [...top, null].map((id) => ({
    id,
    name: id === null ? "Others" : products.value.get(id)?.name,
    color: id === null ? undefined : colorOf("product", id),
    values: new Array(data.value.days.length).fill(0),
  }));
  for (const [d, o, p, , amount] of data.value.sales) {
    if (picked.outlet !== null && picked.outlet !== o) continue;
    const at = top.indexOf(p);
    layers[at === -1 ? layers.length - 1 : at].values[d] += amount;
  }
  return productAreas({
    labels: bucketLabels.value, shown: shown.value, live: playing.value,
    layers: layers.map((l) => ({ ...l, values: bucketed(l.values) })),
  });
});

const layersOption = computed(() => layerColumns({
  labels: bucketLabels.value, shown: shown.value, live: playing.value,
  layers: COST_LAYERS.map((name, i) => ({ name, values: bucketed(layerDays.value[i]) })),
}));
const unitOption = computed(() =>
  unitCostBars({ rows: unitCosts.value, layers: COST_LAYERS, live: playing.value }),
);

const belowBy = ref("outlet");

const forecastDays = ref(7);
const forecast = computed(() => forecastSales({
  recent: data.value.recent, today: data.value.today,
  outlet: picked.outlet, product: picked.product, days: forecastDays.value,
}));
const forecastFor = computed(() =>
  [products.value.get(picked.product)?.name, outlets.value.get(picked.outlet)?.name].filter(Boolean).join(" at ") || "Whole bakery",
);

const pairsOption = computed(() => bakedAndSold({ rows: bakedSold.value, live: playing.value }));
const radarOption = computed(() => weekdayRadar({ weekdays: weekdays.value }));

const COST_KINDS = ["Sale Cost", "Production Cost", "Other Cost", "Administrative Cost"];
const COST_COLORS = [PALETTE[0], PALETTE[1], PALETTE[3], PALETTE[4]];
const costGroups = computed(() =>
  moneySteps.value.costs
    .filter((c) => c.parts.length)
    .map((c) => ({ ...c, color: COST_COLORS[COST_KINDS.indexOf(c.key)] || "#b9a99a" })),
);
const runningList = ref(false);
const runningGroups = computed(() =>
  [{ ...running.value.margin, color: PALETTE[1] }, { ...running.value.overhead, color: PALETTE[0] }]
    .filter((g) => g.amount > 0),
);
const runningOption = computed(() => costTreemap({ groups: runningGroups.value }));
const treeOption = computed(() => costTreemap({ groups: costGroups.value }));

// ── Replay ───────────────────────────────────────────────────────────
// Adds the days up one at a time; every panel follows because they all read
// the same selected range.
const playing = ref(false);
let timer = 0;

function play() {
  const steps = buckets.value.length;
  if (steps < 2) return;
  playing.value = true;
  asTable.value = false;
  let i = 0;
  const pace = Math.min(500, Math.max(110, 9000 / steps));
  const tick = () => {
    picked.range = [0, buckets.value[i].to];
    i += 1;
    if (i < steps) timer = setTimeout(tick, pace);
    else timer = setTimeout(stop, 900);
  };
  tick();
}

function stop() {
  clearTimeout(timer);
  if (!playing.value) return;
  playing.value = false;
  picked.range = null;
}

// ── Panels ───────────────────────────────────────────────────────────
const allAttention = ref(false);
const shownAttention = computed(() =>
  allAttention.value ? data.value.attention : data.value.attention.slice(0, 5),
);

const belt = computed(() => productRows.value.filter((p) => p.baked > 0).sort((a, b) => b.baked - a.baked));

/** A margin bar, or null when none of its lines are fully costed. */
const marginBar = (c) => ({
  value: c?.margin ?? null,
  note: !c ? "Nothing sold"
    : c.margin === null ? `Costs missing on all ${full(c.lines)} lines`
    : `${c.marginShare === null ? "Given out only" : `${c.marginShare.toFixed(1)}% of sales`}${c.fullLines < c.lines ? `, ${full(c.fullLines)} of ${full(c.lines)} lines costed` : ""}`,
});

const productBars = computed(() =>
  productRows.value.map((p) => ({
    id: p.id,
    name: p.name,
    ...(productBy.value === "margin" ? marginBar(productCosts.value.get(p.id)) : {
    value: p[productBy.value],
    note: `${full(p.sold)} sold${picked.outlet === null ? `, ${full(p.baked)} baked` : ""}${p.lost && picked.outlet === null ? `, ${full(p.lost)} damaged or rejected` : ""}`,
    }),
  })),
);

const outletBars = computed(() =>
  outletRows.value.map((o) => ({
    id: o.id,
    name: o.name,
    icon: o.type === "CAR" ? "mdi-truck-fast" : "mdi-storefront",
    ...(outletBy.value === "margin" ? marginBar(outletCosts.value.get(o.id)) : {
    value: o.amount,
    note: `${full(o.sold)} units${o.credit && picked.product === null ? `, ${compact(o.credit)} on credit` : ""}`,
    }),
  })),
);

const weekdayTop = computed(() =>
  data.value.days.length >= 14 ? Math.max(...weekdays.value.map((w) => w.average)) : 0,
);

const openStep = ref(null);
const bought = computed(() => data.value.ingredients.reduce((t, i) => t + i.bought_cost, 0));
/** Bars float: each cost starts where the one before it stopped. */
function floating(sales, items, end) {
  const spent = items.reduce((t, c) => t + (c.amount || 0), 0);
  const left = sales - spent;
  const low = Math.min(0, left);
  const span = Math.max(sales, 1) - low;
  const pct = (v) => (v / span) * 100;
  let level = sales;
  const rows = [{ key: "sales", label: "Sales", kind: "sales", amount: sales, left: pct(-low), width: pct(sales) }];
  for (const c of items) {
    level -= c.amount || 0;
    rows.push({ ...c, kind: "cost", left: pct(level - low), width: pct(c.amount || 0) });
  }
  rows.push({ key: "left", amount: left, left: 0, width: pct(Math.abs(left)), ...end(left) });
  return rows;
}

const steps = computed(() => {
  if (!costingView.value) {
    const { sales, costs: items } = moneySteps.value;
    return floating(sales, items, (v) => ({
      label: v < 0 ? "Loss after expenses" : "Profit after expenses", kind: v < 0 ? "loss" : "profit",
    }));
  }
  const c = costs.value;
  // Only fully costed lines add up to a margin. With none, show what is known.
  if (c.fullLines) {
    return floating(c.fullRevenue, c.layers.map((l) => ({ key: l.name, label: l.name, amount: l.full })), (v) => ({
      label: v < 0 ? "Loss" : "Margin", kind: v < 0 ? "loss" : "profit",
    }));
  }
  return floating(c.revenue, c.layers.map((l) => ({ key: l.name, label: l.name, amount: l.lines ? l.amount : null })), () => ({
    label: "Left before missing costs", kind: "unknown",
  }));
});

const stepsNote = computed(() => {
  if (!costingView.value) return `From sales down to profit after expenses, whole bakery, ${rangeText.value}`;
  const c = costs.value;
  if (!c.fullLines) return `Known costs only, ${rangeText.value}`;
  return partCosted.value
    ? `Only the ${full(c.fullLines)} of ${full(c.lines)} lines that are fully costed, ${rangeText.value}`
    : `Including bread given out, ${rangeText.value}`;
});

/** Margin, less overheads, down to the profit. */
const profitSteps = computed(() => {
  const { costing: c, overhead, profit } = running.value;
  const top = Math.max(c.margin ?? 0, overhead.amount, 1);
  const low = Math.min(0, c.margin ?? 0, profit ?? 0);
  const pct = (v) => (v / (top - low)) * 100;
  const bar = (from, to) => ({ left: pct(Math.min(from, to) - low), width: pct(Math.abs(to - from)) });
  const signed = (v) => (v < 0 ? "loss" : "profit");
  const start = c.margin ?? overhead.amount;
  return [
    { key: "margin", label: partCostedAll.value ? "Margin so far" : "Margin", kind: signed(c.margin), amount: c.margin, ...bar(0, c.margin ?? 0) },
    { key: "overhead", label: "Overheads", kind: "cost", amount: overhead.amount, ...bar(start, start - overhead.amount) },
    {
      key: "profit", kind: signed(profit), amount: profit, ...bar(0, profit ?? 0),
      label: `${profit < 0 ? "Loss" : "Profit"}${partCostedAll.value ? " so far" : " after overheads"}`,
    },
  ];
});
const partCostedAll = computed(() => {
  const c = running.value.costing;
  return c.fullLines < c.lines;
});
const profitWarnings = computed(() => {
  const { costing: c, atMost, missing } = running.value;
  const list = [];
  if (partCostedAll.value) {
    const n = c.lines - c.fullLines;
    list.push(`${full(n)} of ${full(c.lines)} sale lines and give-outs ${n === 1 ? "is" : "are"} left out because a cost is missing. With them, the result can be at most TSh ${compact(atMost)}.`);
  }
  const months = new Map();
  for (const m of missing) months.set(m.name, [...(months.get(m.name) || []), monthName(m.month)]);
  for (const [name, when] of months) list.push(`${name} for ${when.join(", ")} is not entered yet, so the result looks better than it is.`);
  return list;
});
const monthName = (month) => moment(month, "YYYY-MM").format("MMMM");

// Matched on the wording costingEngine sends, as the Cost & Margin report shows it.
const FIXES = [
  [/No oven recorded/, "Set each product's oven and bake time under Settings, Products. New productions then pick it up.", "/Ovens"],
  [/not linked to a shift/, "Create the shift that covers that time, or pay the product per quantity.", "/Shifts"],
  [/no costs recorded/, "Give each route its costs. For shops, set them under Settings, Outlets.", "/DeliveryRoutes"],
  [/No staff assigned/, "Add the shopkeeper under Settings, Outlets, Who Sells Here."],
  [/No driver recorded/, "Name the driver on each transfer to a vehicle.", "/StockTransfers"],
  [/No daily rate/, "Set a daily rate for these staff.", "/Staffs"],
];
function fixFor(reason) {
  const [, text = "", to] = FIXES.find(([pattern]) => pattern.test(reason)) || [];
  return { text, to };
}

const sackId = ref(null);
const sacks = computed(() =>
  [...data.value.ingredients].sort((a, b) => (a.days_left ?? 1e9) - (b.days_left ?? 1e9)),
);
const sack = computed(() => sacks.value.find((s) => s.id === sackId.value) || sacks.value[0]);
const amount = (n) => n.toLocaleString("en-US", { maximumFractionDigits: Math.abs(n) < 100 ? 2 : 0 });

const goodShare = computed(() => (baking.value.total ? (baking.value.good / baking.value.total) * 100 : 0));

const stockTable = computed(() => {
  const has = (i) => new Set(data.value.stock.map((r) => r[i]));
  const outletIds = has(0);
  const productIds = has(1);
  const cell = new Map(data.value.stock.map(([o, p, q]) => [`${o}|${p}`, q]));
  const cols = data.value.outlets.filter((o) => outletIds.has(o.id));
  return {
    outlets: cols,
    rows: data.value.products.filter((p) => productIds.has(p.id)).map((p) => ({
      id: p.id, name: p.name, cells: cols.map((o) => cell.get(`${o.id}|${p.id}`) || 0),
    })),
  };
});
const stockTop = computed(() => Math.max(1, ...data.value.stock.map((r) => r[2])));
const stockTotal = computed(() =>
  data.value.stock.reduce((t, [, p, q]) => ({
    units: t.units + q,
    value: t.value + q * (products.value.get(p)?.price || 0),
  }), { units: 0, value: 0 }),
);
function heat(q) {
  if (q <= 0) return {};
  const depth = Math.sqrt(q / stockTop.value);
  return {
    background: `color-mix(in oklab, #b94610 ${Math.round(8 + depth * 92)}%, #fff6e8)`,
    color: depth > 0.55 ? "#fff" : "#4a1a10",
  };
}

const debtTotal = computed(() => data.value.debtors.reduce((t, d) => t + d.balance, 0));
const title = (s) => s.charAt(0) + s.slice(1).toLowerCase().replace(/_/g, " ");

// A filter naming something absent from the new period would blank the page.
watch(data, () => {
  if (picked.outlet !== null && !outletRows.value.some((o) => o.id === picked.outlet)) picked.outlet = null;
  if (picked.product !== null && !productRows.value.some((p) => p.id === picked.product)) picked.product = null;
});
</script>

<style scoped src="./dashboard.css"></style>
