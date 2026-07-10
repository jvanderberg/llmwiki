# The Wiki — agent contract

This repo is a personal, LLM-maintained knowledge base shared by your coding
agents (Claude Code, Codex, etc.). It is research notes, reusable technical
context, project status, and long-term memory in one queryable store.

You (the agent) own this store. The human curates sources and asks questions; you
do all the reading, summarizing, cross-referencing, filing, and bookkeeping.

## Mental model

- **The SQLite DB (`wiki.db`) is the single source of truth.** Not the markdown.
- It is **append-only and immutable**: an "edit" is a *new revision*. Current state
  is the latest revision per doc. Nothing is ever overwritten or lost, so every
  change is auditable and reversible (`wiki revert`).
- **Markdown is a one-way derived export** (`wiki export`). Never hand-edit the
  export and expect it to persist — it is regenerated from the DB.
- You interact through the **`wiki` CLI**, never raw SQL writes. The CLI enforces
  the invariants (append-only, FTS sync, event logging, link integrity). Ad-hoc
  read-only `sqlite3 wiki.db "SELECT ..."` is fine for exploration.

## The two rules that make this useful

1. **Recall before non-trivial work.** Before starting a coding or research
   task, run `wiki recall "<topic>"` (and `wiki get now`) to pull prior context,
   decisions, and status. Don't rediscover what's already known.
2. **Ingest after meaningful outcomes.** After a real decision, finding, status
   change, or research takeaway, `wiki ingest` it. If it's worth remembering next
   session, it belongs in the wiki — not just in chat history.

## Model

- **docs**: identity = `type` + `slug` (stable, immutable). `slug` is kebab-case.
- **types**: `system` (orientation: `home`, `now`), `project` (one per real project),
  `topic` (research / reusable technique / concept), `source` (immutable ingested
  raw material, for provenance), `note` (a filed answer to a query).
- **metadata** (versioned, arbitrary, searchable): standard keys —
  `status` (projects: `active` = touched this year, `idle` = last year,
  `archived` = older, plus `done` / `blocked` / `idea`), `tag` (repeatable),
  `project` (ties a topic/note/source to a project slug), `last_active`
  (`YYYY-MM-DD` of real activity; used by lint), `repo_path`, `remote`,
  `source_url`, `source_type`, `priority`, `confidence`. Add new keys freely.
- **links** (versioned graph edges), kinds: `related`, `part_of`, `supersedes`,
  `cites`, `contradicts`. Use `contradicts` when a new source conflicts with an
  existing claim — it makes the conflict queryable by `wiki lint`.

## CLI reference

```
wiki recall "<query>" [--type T --project P --limit N]   # search current docs
wiki get <slug> [--raw|--json]                           # read a page
wiki index [--type T]                                     # catalog
wiki log [--limit N]                                      # timeline
wiki history <slug>                                       # revisions of a doc

wiki ingest --slug S [--type T --title "..."] \          # create OR update (new revision)
    [--body "..." | --body-file F | -] [--summary "..."] \
    [--agent <your-model-id>] [--reason "..."] \
    [--meta key=value ...] [--clear-meta] \
    [--link kind:slug ...] [--clear-links] [--no-autolink]
wiki ingest-json <file|dir>                              # batch ingest JSON records
wiki link <from-slug> <kind> <to-slug>                   # add one edge

wiki lint                                                 # health check
wiki export [dir]                                         # regenerate markdown (default: export/)
wiki revert --agent A [--since ISO --before ISO] [--apply]  # human-run undo
```

### Ingest semantics (important)

- New slug → creates the doc; `--type` and `--title` required, body required.
- Existing slug → appends a **new revision**. Omitted fields (`--body`, `--title`,
  `--summary`, meta, links) are **carried forward** from the current revision.
  `--meta`/`--link` are *added* to the carried set; `--clear-meta`/`--clear-links`
  start fresh. So a small update only needs the fields that changed.
- **Autolink:** any `[[slug]]` in the body that names an existing doc becomes a
  `related` edge automatically (disable with `--no-autolink`). Write links in prose
  naturally; the graph stays in sync. Use explicit `--link` for typed edges
  (`supersedes`/`contradicts`/`cites`/`part_of`).
- **Batch:** `wiki ingest-json <file|dir>` ingests JSON records (keys: `slug`,
  `type`, `title`, `body`, `summary`, `tags[]`, `links[]`, `meta{}`, plus standard
  keys). Each record is isolated, so one bad record fails alone.
- Always pass `--agent <your model id>` (e.g. `claude-opus-4-8`, `codex`) and a
  short `--reason`. This is the audit trail that makes `wiki revert` precise.

### Reverting a bad run

If an agent corrupts the wiki, undo by author + time window — earlier good
revisions are untouched, so current state just falls back:

```
wiki revert --agent <bad-agent-id> --since 2026-01-01T00:00:00Z          # dry run
wiki revert --agent <bad-agent-id> --since 2026-01-01T00:00:00Z --apply  # do it
```

## Workflow detail

See the skills `wiki-recall`, `wiki-ingest`, `wiki-lint` for step-by-step
procedures. A single ingest of a substantial source should touch several
pages: write/update the source or topic page, update the relevant project's
status, add links (including `contradicts` where relevant), and update `now` if
the active focus changed.
