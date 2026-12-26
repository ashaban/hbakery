-- Personal notes, private to the user who wrote them.

CREATE TABLE IF NOT EXISTS notes (
  id         SERIAL PRIMARY KEY,
  user_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  title      TEXT NOT NULL DEFAULT '',
  body       TEXT NOT NULL DEFAULT '',
  color      TEXT,
  tags       TEXT[] NOT NULL DEFAULT '{}',
  -- Optional: a deadline, an appointment, or the day something happened.
  note_date  DATE,
  pinned     BOOLEAN NOT NULL DEFAULT FALSE,
  archived   BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT notes_not_empty CHECK (title <> '' OR body <> '')
);

CREATE INDEX IF NOT EXISTS notes_user_idx
  ON notes (user_id, archived, pinned DESC, updated_at DESC);
CREATE INDEX IF NOT EXISTS notes_date_idx
  ON notes (user_id, note_date) WHERE note_date IS NOT NULL AND NOT archived;
