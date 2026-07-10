-- LLM Wiki schema: immutable, append-only knowledge store.
-- Source of truth is this DB. Markdown trees are a one-way derived export.
--
-- Invariants:
--   * docs.identity (id, type, slug, created) never changes.
--   * revisions are append-only; an "edit" is a NEW revision. Current state =
--     latest revision per doc (the `current` view, ordered by monotonic id).
--   * events are append-only.
--   * Guard triggers enforce the above against agents. The only path that
--     deletes is `wiki revert`, which lifts the guards deliberately.

PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS docs (
  id      INTEGER PRIMARY KEY,
  type    TEXT NOT NULL CHECK (type IN ('system','project','topic','source','note')),
  slug    TEXT NOT NULL UNIQUE,
  created TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS revisions (
  id      INTEGER PRIMARY KEY,                       -- monotonic; the ordering key
  doc_id  INTEGER NOT NULL REFERENCES docs(id) ON DELETE CASCADE,
  title   TEXT NOT NULL,
  body    TEXT NOT NULL,
  summary TEXT,
  created TEXT NOT NULL,                             -- ISO8601 UTC; data, not ordering
  agent   TEXT,                                      -- who wrote it (model id / "codex" / "human")
  reason  TEXT                                       -- why this revision exists
);
CREATE INDEX IF NOT EXISTS idx_rev_doc ON revisions(doc_id);

-- Versioned, arbitrary, searchable metadata. Multi-valued keys (e.g. tag) = multiple rows.
CREATE TABLE IF NOT EXISTS meta (
  revision_id INTEGER NOT NULL REFERENCES revisions(id) ON DELETE CASCADE,
  key   TEXT NOT NULL,
  value TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_meta_rev ON meta(revision_id);
CREATE INDEX IF NOT EXISTS idx_meta_kv  ON meta(key, value);

-- Versioned graph edges. `contradicts` makes "flag the contradiction" structural.
CREATE TABLE IF NOT EXISTS links (
  revision_id   INTEGER NOT NULL REFERENCES revisions(id) ON DELETE CASCADE,
  target_doc_id INTEGER NOT NULL REFERENCES docs(id) ON DELETE CASCADE,
  kind  TEXT NOT NULL CHECK (kind IN ('related','part_of','supersedes','cites','contradicts'))
);
CREATE INDEX IF NOT EXISTS idx_links_rev    ON links(revision_id);
CREATE INDEX IF NOT EXISTS idx_links_target ON links(target_doc_id);

-- Append-only timeline. doc_id is a plain int (no FK) so doc deletion never
-- needs to touch the immutable event log.
CREATE TABLE IF NOT EXISTS events (
  id      INTEGER PRIMARY KEY,
  kind    TEXT NOT NULL,                             -- ingest | query | lint | revert | init
  doc_id  INTEGER,
  created TEXT NOT NULL,
  detail  TEXT
);

-- Current state = latest revision per doc, by monotonic id.
CREATE VIEW IF NOT EXISTS current AS
SELECT r.*, d.type AS type, d.slug AS slug
FROM revisions r
JOIN docs d ON d.id = r.doc_id
JOIN (SELECT doc_id, MAX(id) AS mx FROM revisions GROUP BY doc_id) m
  ON r.id = m.mx;

-- Full-text search over CURRENT revisions only. Maintained by the CLI on ingest/revert.
CREATE VIRTUAL TABLE IF NOT EXISTS fts USING fts5(slug UNINDEXED, title, body, summary);

-- Append-only / immutability guards (lifted only by `wiki revert`).
CREATE TRIGGER IF NOT EXISTS guard_rev_update BEFORE UPDATE ON revisions
BEGIN SELECT RAISE(ABORT, 'revisions are immutable (append a new revision)'); END;
CREATE TRIGGER IF NOT EXISTS guard_rev_delete BEFORE DELETE ON revisions
BEGIN SELECT RAISE(ABORT, 'revisions are immutable (use: wiki revert)'); END;
CREATE TRIGGER IF NOT EXISTS guard_docs_update BEFORE UPDATE ON docs
BEGIN SELECT RAISE(ABORT, 'doc identity is immutable'); END;
CREATE TRIGGER IF NOT EXISTS guard_events_update BEFORE UPDATE ON events
BEGIN SELECT RAISE(ABORT, 'events are append-only'); END;
CREATE TRIGGER IF NOT EXISTS guard_events_delete BEFORE DELETE ON events
BEGIN SELECT RAISE(ABORT, 'events are append-only'); END;
