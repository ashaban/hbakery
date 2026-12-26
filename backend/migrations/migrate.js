#!/usr/bin/env node
/**
 * Migration runner.
 *
 * Until now migrations were applied by hand and nothing recorded which had
 * run. That is survivable with one database and impossible with two: the
 * moment a test instance exists, "has this been applied over there?" has to
 * have an answer that is not someone's memory.
 *
 * ── Why a ledger and not just re-running everything ──────────────────
 *
 * Eleven of these migrations cannot be re-run. Some drop a column that a
 * later one replaced (021 → 022 → 023 rebuilt work_shift three times), and
 * a dropped column cannot be dropped twice. Others re-add a constraint that
 * is already there. Re-running the folder would fail partway and leave the
 * database half-migrated, which is worse than not starting.
 *
 * So each file runs exactly once, is recorded in schema_migrations, and runs
 * inside its own transaction — a failure rolls that file back whole and
 * stops the run rather than limping on to the next one.
 *
 * ── Adopting a database that predates the ledger ─────────────────────
 *
 * Production and this dev machine both have migrations applied with no
 * record of it. `detect` probes the schema for something each migration
 * created and reports what is already there; `baseline` then writes those
 * into the ledger without running them. After that, `up` is safe.
 *
 * Usage:
 *   node migrate.js status              what is applied, what is pending
 *   node migrate.js detect              probe the schema for what is present
 *   node migrate.js baseline            record everything detect finds
 *   node migrate.js baseline 019        record 001..019 as applied
 *   node migrate.js up                  apply everything pending
 *   node migrate.js up --dry-run        say what up would do
 *
 * Any connection option the app takes works here too, because it loads the
 * same config:
 *   node migrate.js up --postgres:database=hbakery_test
 */

const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const pool = require("../db");

const DIR = __dirname;

/**
 * How to tell, from the schema alone, that a migration has already run.
 *
 * Each probe names something that exists only afterwards. They are as
 * specific as the migration is: 021, 022 and 023 all rebuilt work_shift, so
 * each is identified by the column it alone added, not by the table.
 */
const MARKERS = {
  "001": "SELECT to_regclass('public.sale_customer_debt') IS NOT NULL",
  "002": "SELECT to_regclass('public.loan') IS NOT NULL",
  "003": col("stock_transfer", "updated_at"),
  "004": col("sale", "is_bulk"),
  "005": "SELECT EXISTS(SELECT 1 FROM pg_proc WHERE proname = 'assert_transfer_ledger_consistent')",
  "006": "SELECT to_regclass('public.audit_log') IS NOT NULL",
  "007": task("can_see_sales_report"),
  "008": col("expenditure", "created_by"),
  "009": col("product_production", "cancelled_at"),
  "010": "SELECT to_regclass('public.production_plan') IS NOT NULL",
  "011": col("production_plan_route", "outlet_id"),
  "012": constraint("production_plan_route_has_staff_or_outlet"),
  "013": col("product", "units_per_batch"),
  "014": "SELECT to_regclass('public.payable') IS NOT NULL",
  "015": "SELECT to_regclass('public.customer_order') IS NOT NULL",
  "016": "SELECT EXISTS(SELECT 1 FROM region)",
  "017": "SELECT to_regclass('public.pay_group') IS NOT NULL",
  "018": "SELECT to_regclass('public.board') IS NOT NULL",
  "019": "SELECT to_regclass('public.card_comment_reaction') IS NOT NULL",
  "020": col("product_ledger", "movement_at"),
  "021": "SELECT to_regclass('public.work_shift') IS NOT NULL",
  "022": col("work_shift", "days_of_week"),
  "023": col("work_shift", "end_day_offset"),
  "024": "SELECT to_regclass('public.delivery_cost_type') IS NOT NULL",
  "025": "SELECT to_regclass('public.delivery_route') IS NOT NULL",
  "026": "SELECT to_regclass('public.oven') IS NOT NULL",
  "027": task("can_see_cost_and_margin"),
  "028": task("can_see_main_dashboard"),
  "029": col("product_production", "bake_units_per_load"),
  "030": col("staff", "staff_types"),
  "031": `SELECT numeric_precision IS NULL FROM information_schema.columns
          WHERE table_name = 'item' AND column_name = 'conversion_factor'`,
  "032": "SELECT to_regclass('public.notes') IS NOT NULL",
  "033": col("cost_type", "in_unit_cost"),
};

function col(table, column) {
  return `SELECT EXISTS(SELECT 1 FROM information_schema.columns
            WHERE table_schema = 'public' AND table_name = '${table}'
              AND column_name = '${column}')`;
}
function constraint(name) {
  return `SELECT EXISTS(SELECT 1 FROM pg_constraint WHERE conname = '${name}')`;
}
function task(code) {
  return `SELECT EXISTS(SELECT 1 FROM tasks WHERE code = '${code}')`;
}

const LEDGER = `
  CREATE TABLE IF NOT EXISTS schema_migrations (
    filename   TEXT PRIMARY KEY,
    checksum   TEXT NOT NULL,
    applied_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    -- TRUE when the file was recorded by baseline rather than actually run
    -- here, so a puzzling schema can be traced back to an adoption.
    baselined  BOOLEAN NOT NULL DEFAULT FALSE
  )`;

const files = () =>
  fs.readdirSync(DIR)
    .filter((f) => /^\d{3}_.*\.sql$/.test(f))
    .sort();

const numberOf = (f) => f.slice(0, 3);
const read = (f) => fs.readFileSync(path.join(DIR, f), "utf8");
const sum = (text) => crypto.createHash("sha256").update(text).digest("hex").slice(0, 16);

async function applied(client) {
  await client.query(LEDGER);
  const { rows } = await client.query("SELECT filename, checksum, baselined FROM schema_migrations");
  return new Map(rows.map((r) => [r.filename, r]));
}

/** Probes the schema for each migration's marker. */
async function detect(client) {
  const out = [];
  for (const f of files()) {
    const probe = MARKERS[numberOf(f)];
    if (!probe) {
      out.push({ file: f, present: null, note: "no marker defined" });
      continue;
    }
    try {
      const { rows } = await client.query(probe);
      out.push({ file: f, present: rows[0][Object.keys(rows[0])[0]] === true });
    } catch (e) {
      // A probe that cannot run means the objects it references are absent,
      // which is itself the answer.
      out.push({ file: f, present: false, note: e.message.split("\n")[0] });
    }
  }
  return out;
}

async function cmdStatus(client) {
  const done = await applied(client);
  let pending = 0;
  for (const f of files()) {
    const rec = done.get(f);
    if (rec) {
      const drift = rec.checksum !== sum(read(f));
      console.log(
        `  ${rec.baselined ? "baselined" : "applied  "}  ${f}` +
          (drift ? "   ⚠ file changed since it was applied" : "")
      );
    } else {
      pending++;
      console.log(`  PENDING    ${f}`);
    }
  }
  console.log(`\n${done.size} recorded, ${pending} pending`);
}

async function cmdDetect(client) {
  const found = await detect(client);
  for (const r of found) {
    console.log(
      `  ${r.present === null ? "unknown" : r.present ? "present" : "absent "}  ${r.file}` +
        (r.note ? `   (${r.note})` : "")
    );
  }
  const n = found.filter((r) => r.present).length;
  console.log(`\n${n} of ${found.length} appear to be applied already`);
  return found;
}

async function cmdBaseline(client, upto) {
  const done = await applied(client);
  let mark;

  if (upto) {
    // An explicit cut-off: everything at or below this number is declared
    // applied, whatever the schema says.
    mark = files().filter((f) => numberOf(f) <= String(upto).padStart(3, "0"));
    console.log(`Baselining 001..${String(upto).padStart(3, "0")}`);
  } else {
    const found = await detect(client);
    mark = found.filter((r) => r.present).map((r) => r.file);
    console.log("Baselining what the schema shows as already present");
  }

  let n = 0;
  for (const f of mark) {
    if (done.has(f)) continue;
    await client.query(
      `INSERT INTO schema_migrations (filename, checksum, baselined)
       VALUES ($1, $2, TRUE) ON CONFLICT (filename) DO NOTHING`,
      [f, sum(read(f))]
    );
    n++;
    console.log(`  recorded  ${f}`);
  }
  console.log(`\n${n} newly recorded. Run 'status' to see what is left.`);
}

async function cmdUp(client, dryRun) {
  const done = await applied(client);
  const pending = files().filter((f) => !done.has(f));

  if (!pending.length) {
    console.log("Nothing pending.");
    return;
  }
  if (dryRun) {
    console.log("Would apply:");
    pending.forEach((f) => console.log("  ", f));
    return;
  }

  for (const f of pending) {
    const text = read(f);
    process.stdout.write(`  applying  ${f} ... `);
    try {
      // Per file, not per run: a failure undoes that migration only, and
      // everything before it stays applied and recorded.
      await client.query("BEGIN");
      await client.query(text);
      await client.query(
        `INSERT INTO schema_migrations (filename, checksum) VALUES ($1, $2)`,
        [f, sum(text)]
      );
      await client.query("COMMIT");
      console.log("ok");
    } catch (e) {
      await client.query("ROLLBACK").catch(() => {});
      console.log("FAILED");
      console.error(`\n${f} failed and was rolled back:\n  ${e.message}\n`);
      console.error("Nothing after it was attempted. Fix the cause and run 'up' again.");
      process.exitCode = 1;
      return;
    }
  }
  console.log("\nAll pending migrations applied.");
}

(async () => {
  const args = process.argv.slice(2).filter((a) => !a.startsWith("--postgres"));
  const cmd = args[0] || "status";
  const client = await pool.connect();
  try {
    const { rows } = await client.query("SELECT current_database() AS db");
    console.log(`Database: ${rows[0].db}\n`);

    if (cmd === "status") await cmdStatus(client);
    else if (cmd === "detect") await cmdDetect(client);
    else if (cmd === "baseline") await cmdBaseline(client, args[1]);
    else if (cmd === "up") await cmdUp(client, args.includes("--dry-run"));
    else {
      console.error(`Unknown command '${cmd}'. Use status, detect, baseline or up.`);
      process.exitCode = 1;
    }
  } catch (e) {
    console.error("Failed:", e.message);
    process.exitCode = 1;
  } finally {
    client.release();
    await pool.end();
  }
})();
