-- Boards — the work-tracking module.
--
-- Adapted from ITSF-IMS's board suite (kanban + table + calendar + Gantt +
-- workload + time-tracking + intake forms + saved views + tags), with three
-- deliberate simplifications for what hbakery actually has:
--
--   * Visibility is PRIVATE or ALL only — ITSF-IMS also has an ORG_UNIT tier
--     scoped to a department hierarchy hbakery has no equivalent of (staff
--     have a flat `position` text field, not an org chart). A board is
--     either just its named members, or everyone.
--   * Attachments are LINKS (a pasted URL — Drive, WhatsApp share, etc.),
--     not uploaded files. hbakery has no file storage or static-serving
--     route for uploads today, and building one was out of scope for this
--     feature; a link covers the same practical need without it.
--   * No notifications. hbakery has no email/SMS/notification-template
--     infrastructure (ITSF-IMS's is a large, separate system). Assignment,
--     due-soon, comment and mention events are recorded (so the activity
--     feed and "my work" views still work) but nothing is pushed out.
--   * Recurrence is checked on demand (when a board's cards are read),
--     not by a cron sweeper — hbakery's server has no job scheduler, and a
--     low-traffic internal tool doesn't need one for this.
--
-- Card-to-requisition linking and department-scoped boards are dropped
-- outright: hbakery has neither requisitions nor org_units tables.

-- ─────────────────────────────────────────────────────────────────────
-- 1. Boards, membership, lists, labels, statuses
-- ─────────────────────────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS board (
  id SERIAL PRIMARY KEY,
  name TEXT NOT NULL,
  description TEXT,
  visibility TEXT NOT NULL DEFAULT 'PRIVATE' CHECK (visibility IN ('PRIVATE', 'ALL')),
  is_template BOOLEAN NOT NULL DEFAULT false,
  is_archived BOOLEAN NOT NULL DEFAULT false,
  -- Set when this board was spawned to work a specific card raised
  -- elsewhere, so either side can navigate to the other.
  linked_card_id INTEGER,
  created_by INTEGER,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_board_visibility ON board(visibility) WHERE NOT is_archived;

CREATE TABLE IF NOT EXISTS board_member (
  board_id INTEGER NOT NULL REFERENCES board(id) ON DELETE CASCADE,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role TEXT NOT NULL DEFAULT 'MEMBER' CHECK (role IN ('OWNER', 'MEMBER', 'OBSERVER')),
  added_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  PRIMARY KEY (board_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_board_member_user ON board_member(user_id);

-- `position` is a float, not a sequence: dropping a card between two
-- neighbours writes their midpoint, so a drag is one UPDATE rather than a
-- renumber of the whole list. rebalance() in modules/board.js reclaims
-- precision once repeated midpoints close the gap.
CREATE TABLE IF NOT EXISTS board_list (
  id SERIAL PRIMARY KEY,
  board_id INTEGER NOT NULL REFERENCES board(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  color TEXT,
  "position" DOUBLE PRECISION NOT NULL,
  is_archived BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_board_list_board ON board_list(board_id, "position");

CREATE TABLE IF NOT EXISTS board_label (
  id SERIAL PRIMARY KEY,
  board_id INTEGER NOT NULL REFERENCES board(id) ON DELETE CASCADE,
  name TEXT NOT NULL DEFAULT '',
  color TEXT NOT NULL,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_board_label_board ON board_label(board_id);

-- Status is separate from list, so "where a card sits" (list/column) and
-- "how far along it is" (status) can be tracked as two different facts —
-- e.g. a card can be in the "This week" list with status "Blocked".
CREATE TABLE IF NOT EXISTS board_status (
  id SERIAL PRIMARY KEY,
  board_id INTEGER NOT NULL REFERENCES board(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  color TEXT NOT NULL DEFAULT '#78909C',
  category TEXT NOT NULL DEFAULT 'TODO' CHECK (category IN ('TODO', 'IN_PROGRESS', 'DONE')),
  "position" DOUBLE PRECISION NOT NULL,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_board_status_board ON board_status(board_id, "position");

CREATE TABLE IF NOT EXISTS board_custom_field (
  id SERIAL PRIMARY KEY,
  board_id INTEGER NOT NULL REFERENCES board(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  type TEXT NOT NULL DEFAULT 'TEXT' CHECK (type IN ('TEXT', 'NUMBER', 'DATE', 'CHECKBOX', 'DROPDOWN')),
  options JSONB NOT NULL DEFAULT '[]'::jsonb,
  "position" DOUBLE PRECISION NOT NULL,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_board_custom_field_board ON board_custom_field(board_id, "position");

-- Named, optionally shared filter combinations — a saved slice of a board
-- ("What's overdue for me") rather than rebuilding it every visit.
CREATE TABLE IF NOT EXISTS board_view (
  id SERIAL PRIMARY KEY,
  board_id INTEGER NOT NULL REFERENCES board(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  view_type TEXT NOT NULL DEFAULT 'kanban',
  filters JSONB NOT NULL DEFAULT '{}'::jsonb,
  group_by TEXT,
  is_shared BOOLEAN NOT NULL DEFAULT false,
  created_by INTEGER,
  "position" DOUBLE PRECISION NOT NULL DEFAULT 1000,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_board_view_board ON board_view(board_id, "position");

-- ─────────────────────────────────────────────────────────────────────
-- 2. Cards
-- ─────────────────────────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS board_card (
  id SERIAL PRIMARY KEY,
  board_id INTEGER NOT NULL REFERENCES board(id) ON DELETE CASCADE,
  list_id INTEGER NOT NULL REFERENCES board_list(id) ON DELETE CASCADE,
  status_id INTEGER REFERENCES board_status(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  description TEXT,
  "position" DOUBLE PRECISION NOT NULL,
  priority TEXT CHECK (priority IN ('URGENT', 'HIGH', 'NORMAL', 'LOW')),
  is_milestone BOOLEAN NOT NULL DEFAULT false,
  start_at TIMESTAMP WITHOUT TIME ZONE,
  due_at TIMESTAMP WITHOUT TIME ZONE,
  due_complete BOOLEAN NOT NULL DEFAULT false,
  estimate_minutes INTEGER,
  cover_color TEXT,
  -- A subtask is an ordinary card with a parent — it carries its own
  -- status/owner/deadline rather than being checklist text. Nesting is
  -- capped at one level in modules/board.js, not by the schema.
  parent_card_id INTEGER REFERENCES board_card(id) ON DELETE CASCADE,
  is_template BOOLEAN NOT NULL DEFAULT false,
  is_archived BOOLEAN NOT NULL DEFAULT false,
  -- Set when a form (see board_form below) raised this card — the
  -- requester is not a system user, so their details are recorded
  -- directly rather than as a user_id.
  form_id INTEGER,
  submitted_by_name TEXT,
  submitted_by_email TEXT,
  created_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  -- Backs cross-board search without a second index to keep in sync.
  search_vector tsvector GENERATED ALWAYS AS (
    setweight(to_tsvector('english', coalesce(title, '')), 'A') ||
    setweight(to_tsvector('english', coalesce(description, '')), 'B')
  ) STORED
);

CREATE INDEX IF NOT EXISTS idx_board_card_list ON board_card(list_id, "position") WHERE NOT is_archived;
CREATE INDEX IF NOT EXISTS idx_board_card_board ON board_card(board_id) WHERE NOT is_archived;
CREATE INDEX IF NOT EXISTS idx_board_card_due
  ON board_card(due_at) WHERE due_at IS NOT NULL AND NOT due_complete AND NOT is_archived;
CREATE INDEX IF NOT EXISTS idx_board_card_parent
  ON board_card(parent_card_id) WHERE parent_card_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_board_card_status ON board_card(status_id);
CREATE INDEX IF NOT EXISTS idx_board_card_search ON board_card USING GIN (search_vector);

ALTER TABLE board
  ADD CONSTRAINT board_linked_card_fk FOREIGN KEY (linked_card_id)
  REFERENCES board_card(id) ON DELETE SET NULL;

-- Global, unlike board_label: "every card about the delivery van" is a
-- question that spans boards, which a per-board label can't answer.
-- Created here (ahead of card_tag, which references it) rather than
-- alongside board_form below, purely for declaration order.
CREATE TABLE IF NOT EXISTS tag (
  id SERIAL PRIMARY KEY,
  name TEXT UNIQUE NOT NULL,
  color TEXT NOT NULL DEFAULT '#78909C',
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE TABLE IF NOT EXISTS card_label (
  card_id INTEGER NOT NULL REFERENCES board_card(id) ON DELETE CASCADE,
  label_id INTEGER NOT NULL REFERENCES board_label(id) ON DELETE CASCADE,
  PRIMARY KEY (card_id, label_id)
);

CREATE TABLE IF NOT EXISTS card_member (
  card_id INTEGER NOT NULL REFERENCES board_card(id) ON DELETE CASCADE,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  assigned_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  PRIMARY KEY (card_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_card_member_user ON card_member(user_id);

CREATE TABLE IF NOT EXISTS card_watcher (
  card_id INTEGER NOT NULL REFERENCES board_card(id) ON DELETE CASCADE,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  watched_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  PRIMARY KEY (card_id, user_id)
);

CREATE TABLE IF NOT EXISTS card_tag (
  card_id INTEGER NOT NULL REFERENCES board_card(id) ON DELETE CASCADE,
  tag_id INTEGER NOT NULL REFERENCES tag(id) ON DELETE CASCADE,
  PRIMARY KEY (card_id, tag_id)
);

CREATE TABLE IF NOT EXISTS card_custom_value (
  card_id INTEGER NOT NULL REFERENCES board_card(id) ON DELETE CASCADE,
  field_id INTEGER NOT NULL REFERENCES board_custom_field(id) ON DELETE CASCADE,
  value JSONB,
  PRIMARY KEY (card_id, field_id)
);

-- The card's own timeline. Deliberately separate from audit_log, which
-- exists for financial accountability — a card being dragged between
-- lists is interesting on the card and noise in that trail.
CREATE TABLE IF NOT EXISTS card_activity (
  id SERIAL PRIMARY KEY,
  card_id INTEGER NOT NULL REFERENCES board_card(id) ON DELETE CASCADE,
  board_id INTEGER NOT NULL REFERENCES board(id) ON DELETE CASCADE,
  user_id INTEGER REFERENCES users(id) ON DELETE SET NULL,
  action TEXT NOT NULL,
  summary TEXT NOT NULL,
  meta JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_card_activity_card ON card_activity(card_id, created_at DESC);

CREATE TABLE IF NOT EXISTS card_dependency (
  blocker_card_id INTEGER NOT NULL REFERENCES board_card(id) ON DELETE CASCADE,
  blocked_card_id INTEGER NOT NULL REFERENCES board_card(id) ON DELETE CASCADE,
  created_by INTEGER,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  PRIMARY KEY (blocker_card_id, blocked_card_id),
  CONSTRAINT card_dependency_not_self CHECK (blocker_card_id <> blocked_card_id)
);

CREATE INDEX IF NOT EXISTS idx_card_dependency_blocked ON card_dependency(blocked_card_id);

-- ─────────────────────────────────────────────────────────────────────
-- 3. Checklists, comments, links (this module's stand-in for attachments)
-- ─────────────────────────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS card_checklist (
  id SERIAL PRIMARY KEY,
  card_id INTEGER NOT NULL REFERENCES board_card(id) ON DELETE CASCADE,
  name TEXT NOT NULL DEFAULT 'Checklist',
  "position" DOUBLE PRECISION NOT NULL,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_card_checklist_card ON card_checklist(card_id, "position");

-- Unlike a plain to-do line, an item can carry its own owner and deadline
-- — the difference between a note and something someone is accountable for.
CREATE TABLE IF NOT EXISTS card_checklist_item (
  id SERIAL PRIMARY KEY,
  checklist_id INTEGER NOT NULL REFERENCES card_checklist(id) ON DELETE CASCADE,
  content TEXT NOT NULL,
  is_done BOOLEAN NOT NULL DEFAULT false,
  due_at TIMESTAMP WITHOUT TIME ZONE,
  assignee_id INTEGER REFERENCES users(id) ON DELETE SET NULL,
  done_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
  done_at TIMESTAMP WITHOUT TIME ZONE,
  "position" DOUBLE PRECISION NOT NULL,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_card_checklist_item_list ON card_checklist_item(checklist_id, "position");
CREATE INDEX IF NOT EXISTS idx_card_checklist_item_assignee
  ON card_checklist_item(assignee_id) WHERE assignee_id IS NOT NULL AND NOT is_done;

CREATE TABLE IF NOT EXISTS card_comment (
  id SERIAL PRIMARY KEY,
  card_id INTEGER NOT NULL REFERENCES board_card(id) ON DELETE CASCADE,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  body TEXT NOT NULL,
  -- An assigned comment is an action item: a request in the thread that
  -- someone has to answer, resolvable once they have.
  assigned_to INTEGER REFERENCES users(id) ON DELETE SET NULL,
  resolved_at TIMESTAMP WITHOUT TIME ZONE,
  resolved_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  updated_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_card_comment_card ON card_comment(card_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_card_comment_assigned
  ON card_comment(assigned_to) WHERE assigned_to IS NOT NULL AND resolved_at IS NULL;

CREATE TABLE IF NOT EXISTS card_comment_mention (
  comment_id INTEGER NOT NULL REFERENCES card_comment(id) ON DELETE CASCADE,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  PRIMARY KEY (comment_id, user_id)
);

-- hbakery's stand-in for file attachments: a pasted link plus a label,
-- not an uploaded file — see the note at the top of this migration.
CREATE TABLE IF NOT EXISTS card_link (
  id SERIAL PRIMARY KEY,
  card_id INTEGER NOT NULL REFERENCES board_card(id) ON DELETE CASCADE,
  url TEXT NOT NULL,
  label TEXT,
  added_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
  added_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_card_link_card ON card_link(card_id);

-- ─────────────────────────────────────────────────────────────────────
-- 4. Time tracking and recurrence
-- ─────────────────────────────────────────────────────────────────────

-- An entry with no ended_at is a timer still running. minutes is stored
-- rather than derived so a correction can be typed in by hand.
CREATE TABLE IF NOT EXISTS card_time_entry (
  id SERIAL PRIMARY KEY,
  card_id INTEGER NOT NULL REFERENCES board_card(id) ON DELETE CASCADE,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  started_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  ended_at TIMESTAMP WITHOUT TIME ZONE,
  minutes INTEGER,
  note TEXT,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  CONSTRAINT card_time_entry_order CHECK (ended_at IS NULL OR ended_at >= started_at)
);

CREATE INDEX IF NOT EXISTS idx_card_time_entry_card ON card_time_entry(card_id, started_at DESC);
CREATE INDEX IF NOT EXISTS idx_card_time_entry_user ON card_time_entry(user_id, started_at DESC);
-- One running timer per person, enforced by the database rather than by
-- hoping the UI never allows two.
CREATE UNIQUE INDEX IF NOT EXISTS idx_card_time_entry_one_running
  ON card_time_entry(user_id) WHERE ended_at IS NULL;

CREATE TABLE IF NOT EXISTS card_recurrence (
  card_id INTEGER PRIMARY KEY REFERENCES board_card(id) ON DELETE CASCADE,
  freq TEXT NOT NULL CHECK (freq IN ('DAILY', 'WEEKLY', 'MONTHLY', 'QUARTERLY', 'YEARLY')),
  "interval" INTEGER NOT NULL DEFAULT 1 CHECK ("interval" > 0),
  -- WEEKLY only: ISO weekdays (1 = Monday). MONTHLY only: day_of_month.
  weekdays INTEGER[],
  day_of_month INTEGER CHECK (day_of_month BETWEEN 1 AND 31),
  next_run_at TIMESTAMP WITHOUT TIME ZONE NOT NULL,
  ends_at TIMESTAMP WITHOUT TIME ZONE,
  last_spawned_card_id INTEGER REFERENCES board_card(id) ON DELETE SET NULL,
  created_by INTEGER,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_card_recurrence_due ON card_recurrence(next_run_at);

-- ─────────────────────────────────────────────────────────────────────
-- 5. Intake forms
-- ─────────────────────────────────────────────────────────────────────

-- Turns a request from outside the board ("the mixer is making a noise")
-- into a card on it, without giving the requester board access or even
-- a login.
CREATE TABLE IF NOT EXISTS board_form (
  id SERIAL PRIMARY KEY,
  board_id INTEGER NOT NULL REFERENCES board(id) ON DELETE CASCADE,
  list_id INTEGER NOT NULL REFERENCES board_list(id) ON DELETE CASCADE,
  slug TEXT UNIQUE NOT NULL,
  title TEXT NOT NULL,
  description TEXT,
  -- [{ key, label, type: TEXT|TEXTAREA|SELECT|EMAIL, required, options[] }]
  -- Answers land in the card description, so no staging table is needed.
  fields JSONB NOT NULL DEFAULT '[]'::jsonb,
  is_public BOOLEAN NOT NULL DEFAULT false,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_by INTEGER,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_board_form_board ON board_form(board_id);
CREATE INDEX IF NOT EXISTS idx_board_form_slug ON board_form(slug) WHERE is_active;

ALTER TABLE board_card
  ADD CONSTRAINT board_card_form_fk FOREIGN KEY (form_id)
  REFERENCES board_form(id) ON DELETE SET NULL;

-- ─────────────────────────────────────────────────────────────────────
-- 6. Permissions
-- ─────────────────────────────────────────────────────────────────────

-- Tracking work is not treated as a privilege — every signed-in user
-- gets it, matching hbakery's existing "everyone gets a basic view"
-- pattern (e.g. can_see_customers on the Sales page). Only the
-- see-everything override is restricted, since it defeats a PRIVATE
-- board's whole point.
INSERT INTO tasks (code, display, category) VALUES
  ('can_use_boards', 'Can use boards', 'Boards'),
  ('can_manage_all_boards', 'Can see and administer every board', 'Boards')
ON CONFLICT (code) DO NOTHING;

INSERT INTO role_tasks (role_id, task_id)
SELECT r.id, t.id FROM roles r CROSS JOIN tasks t
WHERE t.code = 'can_use_boards'
ON CONFLICT DO NOTHING;

INSERT INTO role_tasks (role_id, task_id)
SELECT r.id, t.id FROM roles r CROSS JOIN tasks t
WHERE r.name = 'admin' AND t.code = 'can_manage_all_boards'
ON CONFLICT DO NOTHING;
