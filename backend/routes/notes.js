const express = require("express");
const router = express.Router();
const pool = require("../db");

/**
 * Personal notes. Every query is limited to the signed-in user, so nobody,
 * admins included, can read someone else's through the app. No task is
 * needed: anyone who can sign in may keep their own.
 */

const COLORS = ["yellow", "green", "blue", "purple", "pink", "orange", "grey"];
const CONTENT = ["title", "body", "tags", "color", "note_date"];

// note_date goes out as plain text: as a Date it would pick up a timezone
// and could show as the day before.
const FIELDS = `id, title, body, color, tags, pinned, archived, created_at, updated_at,
  TO_CHAR(note_date, 'YYYY-MM-DD') AS note_date`;

function problem(status, message) {
  return Object.assign(new Error(message), { status });
}

/** Wraps a handler so refusals keep their message and real faults do not leak. */
const handle = (fn) => async (req, res) => {
  try {
    await fn(req, res);
  } catch (err) {
    if (err.status) return res.status(err.status).json({ error: err.message });
    console.error("❌ Notes error:", err);
    res.status(500).json({ error: "Something went wrong with your notes" });
  }
};

function noteId(value) {
  const id = Number(value);
  if (!Number.isInteger(id) || id < 1 || id > 2147483647) throw problem(404, "Note not found");
  return id;
}

function realDate(value) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const d = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().startsWith(value);
}

/** Keeps only known fields, checked. */
function clean(body = {}) {
  const out = {};
  for (const k of ["title", "body"]) {
    if (body[k] !== undefined) out[k] = String(body[k] ?? "").trim();
  }
  if (body.color !== undefined) {
    if (body.color && !COLORS.includes(body.color)) throw problem(400, "Unknown colour");
    out.color = body.color || null;
  }
  if (body.tags !== undefined) {
    if (!Array.isArray(body.tags)) throw problem(400, "Tags must be a list");
    out.tags = [
      ...new Set(body.tags.map((t) => String(t).trim().toLowerCase()).filter(Boolean)),
    ].slice(0, 20);
  }
  if (body.note_date !== undefined) {
    if (body.note_date && !realDate(String(body.note_date))) {
      throw problem(400, "That date is not valid");
    }
    out.note_date = body.note_date || null;
  }
  for (const k of ["pinned", "archived"]) {
    if (body[k] !== undefined) out[k] = Boolean(body[k]);
  }
  return out;
}

router.get("/", handle(async (req, res) => {
  const { q, tag, archived, view } = req.query;
  const params = [req.user.id, archived === "1"];
  const where = ["user_id = $1", "archived = $2"];
  if (q) {
    // Typed text is searched for literally, so 50% does not match everything.
    params.push(`%${String(q).replace(/[\\%_]/g, "\\$&")}%`);
    const p = `$${params.length}`;
    where.push(`(title ILIKE ${p} OR body ILIKE ${p} OR array_to_string(tags, ' ') ILIKE ${p})`);
  }
  if (tag) {
    params.push(String(tag));
    where.push(`$${params.length} = ANY(tags)`);
  }
  // By date: what is coming up, soonest first, then what has passed.
  let order = "pinned DESC, updated_at DESC, id DESC";
  if (view === "dated") {
    where.push("note_date IS NOT NULL");
    order = `notes.note_date < CURRENT_DATE,
             CASE WHEN notes.note_date >= CURRENT_DATE THEN notes.note_date END,
             notes.note_date DESC, id DESC`;
  }
  const { rows } = await pool.query(
    `SELECT ${FIELDS} FROM notes WHERE ${where.join(" AND ")} ORDER BY ${order}`,
    params
  );
  res.json(rows);
}));

router.get("/tags", handle(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT t AS tag, COUNT(*)::int AS n FROM notes, unnest(tags) t
      WHERE user_id = $1 AND NOT archived GROUP BY t ORDER BY n DESC, t`,
    [req.user.id]
  );
  res.json(rows);
}));

router.post("/", handle(async (req, res) => {
  const data = clean(req.body);
  if (!data.title && !data.body) throw problem(400, "Write a title or some text");
  const cols = ["user_id", ...Object.keys(data)];
  const { rows } = await pool.query(
    `INSERT INTO notes (${cols.join(", ")})
     VALUES (${cols.map((_, i) => `$${i + 1}`).join(", ")}) RETURNING ${FIELDS}`,
    [req.user.id, ...Object.values(data)]
  );
  res.status(201).json(rows[0]);
}));

router.put("/:id", handle(async (req, res) => {
  const id = noteId(req.params.id);
  const data = clean(req.body);
  const cols = Object.keys(data);
  if (!cols.length) throw problem(400, "Nothing to update");
  // Pinning or archiving alone should not move a note to the top.
  const edited = cols.some((c) => CONTENT.includes(c));
  try {
    const { rows } = await pool.query(
      `UPDATE notes SET ${cols.map((c, i) => `${c} = $${i + 1}`).join(", ")}
              ${edited ? ", updated_at = now()" : ""}
        WHERE id = $${cols.length + 1} AND user_id = $${cols.length + 2}
        RETURNING ${FIELDS}`,
      [...Object.values(data), id, req.user.id]
    );
    if (!rows.length) throw problem(404, "Note not found");
    res.json(rows[0]);
  } catch (err) {
    if (err.constraint === "notes_not_empty") throw problem(400, "Write a title or some text");
    throw err;
  }
}));

router.delete("/:id", handle(async (req, res) => {
  const { rowCount } = await pool.query(
    `DELETE FROM notes WHERE id = $1 AND user_id = $2`,
    [noteId(req.params.id), req.user.id]
  );
  if (!rowCount) throw problem(404, "Note not found");
  res.json({ success: true });
}));

module.exports = router;
