-- Boards, part 2: the pieces ITSF-IMS's board UI needs that 018 didn't have.
--
-- 018 built the data model; this adds what the ported interface actually
-- reads and writes:
--   * threaded comments, reactions and soft-delete — the comment thread
--     in ITSF-IMS's CardDialog is a conversation, not a flat list;
--   * per-person weekly capacity, so the Workload view can answer "is
--     anyone over their week?" rather than only "who has the most cards";
--   * show_on_front on a custom field, so a board's own vocabulary can
--     appear on the card front;
--   * card_watcher already existed in 018 but nothing wrote to it — the
--     Watch button in the card sidebar does now.

-- ─────────────────────────────────────────────────────────────────────
-- 1. Comments: replies, reactions, soft delete
-- ─────────────────────────────────────────────────────────────────────

-- A reply points at the comment it answers. One level only — the UI
-- indents replies under their parent and offers no "reply to a reply",
-- which keeps a thread readable on a phone.
ALTER TABLE card_comment
  ADD COLUMN IF NOT EXISTS parent_id INTEGER REFERENCES card_comment(id) ON DELETE CASCADE;

-- Deleted rather than removed: a thread with holes in it reads as if
-- people are talking past each other. The row stays so the UI can say
-- "this comment was deleted by X".
ALTER TABLE card_comment
  ADD COLUMN IF NOT EXISTS is_deleted BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE card_comment
  ADD COLUMN IF NOT EXISTS deleted_by INTEGER REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE card_comment
  ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMP WITHOUT TIME ZONE;

CREATE INDEX IF NOT EXISTS idx_card_comment_parent
  ON card_comment(parent_id) WHERE parent_id IS NOT NULL;

-- One row per person per emoji per comment: clicking the same emoji
-- twice removes your own reaction rather than stacking a second one.
CREATE TABLE IF NOT EXISTS card_comment_reaction (
  comment_id INTEGER NOT NULL REFERENCES card_comment(id) ON DELETE CASCADE,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  emoji TEXT NOT NULL,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  PRIMARY KEY (comment_id, user_id, emoji)
);

-- ─────────────────────────────────────────────────────────────────────
-- 2. Workload capacity
-- ─────────────────────────────────────────────────────────────────────

-- Weekly hours a person is expected to carry on this board. Absent means
-- "use the board default" (40), so a board only needs rows for the
-- people who differ from it.
CREATE TABLE IF NOT EXISTS board_capacity (
  board_id INTEGER NOT NULL REFERENCES board(id) ON DELETE CASCADE,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  hours NUMERIC(6,2) NOT NULL CHECK (hours > 0),
  PRIMARY KEY (board_id, user_id)
);

-- ─────────────────────────────────────────────────────────────────────
-- 3. Custom fields on the card front
-- ─────────────────────────────────────────────────────────────────────

ALTER TABLE board_custom_field
  ADD COLUMN IF NOT EXISTS show_on_front BOOLEAN NOT NULL DEFAULT false;
