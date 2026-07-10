# An LLM-maintained knowledge base — design specification

This document specifies a **personal knowledge base designed to be maintained by an
LLM agent** rather than by a human. It is meant to be a buildable blueprint: it
describes *what* to build and *why*, the data model, the behaviors each command must
have, and — importantly — how to write the agent-facing instructions ("skills") that
make an agent actually use it well. It deliberately stays at the level of design and
behavior rather than prescribing an implementation, so you can build it in whatever
language and storage engine you prefer.

The reference implementation is a single command-line program backed by one embedded
SQL database, with no server and no network dependencies. That is a good target, but
nothing here requires it.

---

## 1. What it is and why it exists

The knowledge base is **research notes, reusable technical context, project status,
and long-term memory in one queryable store.** A human curates sources and asks
questions; the agent does all the reading, summarizing, cross-referencing, filing,
and bookkeeping.

It exists to solve a specific problem: an agent that helps across many sessions keeps
rediscovering things it already worked out, and loses decisions, findings, and status
the moment a conversation ends. Chat history is not a queryable memory. This store is
the durable, shared memory that survives between sessions and can be read by more than
one agent (for example, two different coding assistants sharing the same project
context).

### The design commitments

Five commitments should drive every decision in a reimplementation:

1. **The database is the single source of truth.** Any human-readable export
   (markdown, HTML, etc.) is a *one-way derived view*. You regenerate it from the
   database; you never hand-edit the export and expect changes to survive.

2. **Append-only and immutable.** An "edit" is never an in-place mutation — it is a
   *new revision*. The current state of any document is simply its most recent
   revision. Nothing is ever overwritten or lost, so every change is auditable and
   fully reversible. This should be enforced by the storage layer, not left to
   convention.

3. **One controlled write path.** Agents write only through the tool's commands, never
   by poking the storage directly. The command layer is what enforces the invariants:
   append-only history, search-index sync, event logging, and link integrity.
   Read-only ad-hoc queries against the store for exploration are fine and should be
   encouraged.

4. **Two habits make it valuable.** *Recall before non-trivial work* — search the
   store before starting so you don't redo known work. *Ingest after meaningful
   outcomes* — after a real decision, finding, status change, or research takeaway,
   write it back. If it's worth remembering next session, it belongs here.

5. **Auditable and reversible by author and time.** Every revision records *who* wrote
   it and *why*. A bad run by one agent can be undone precisely by removing that
   agent's revisions within a time window, leaving every earlier good revision intact;
   the current state simply falls back to the last good revision.

---

## 2. The data model

Everything else follows from getting this right.

### Documents

A document has a stable, permanent **identity** consisting of a *type* and a *slug*
(a short, lowercase, hyphenated handle). The slug is unique across the whole store and
never changes once assigned. There are five document types, each with a distinct role:

- **System** — orientation pages that help an agent get its bearings. There are two
  canonical ones: a *home* page (a static "what is this / how do I browse it" entry
  point) and a *now* page (a rolling snapshot of current focus and active threads —
  the first thing an agent should read at the start of a session). System pages are
  exempt from "orphan" warnings because nothing is expected to link to them.

- **Project** — one per real, ongoing effort. Carries lifecycle status and a
  last-activity date.

- **Topic** — a research thread, reusable technique, or concept. The bulk of durable
  knowledge lives here.

- **Source** — ingested raw material (an article, paper, datasheet, transcript) kept
  for provenance. Unlike other types, a source's body preserves the *original*
  material rather than a synthesis.

- **Note** — a filed answer to a question: a useful analysis worth keeping that isn't
  quite a reusable topic.

### Revisions

Every write appends a **full snapshot** revision — not a diff. A revision holds the
document's title, body (markdown), and an optional one-line summary, plus three pieces
of bookkeeping: a creation timestamp, the *agent* that wrote it (a model identifier,
or a name like the human's), and a short *reason* the revision exists.

A crucial subtlety: order revisions by a **monotonic counter**, not by timestamp.
"Latest revision" means the highest counter value for that document. Timestamps are
data you display; they should never be the tiebreaker, because two revisions can land
in the same second and clocks can skew.

### Metadata

Metadata is a set of **versioned key/value pairs attached to a revision** (not to the
document), so it travels with history like everything else. Keys are arbitrary and
searchable, and a key may repeat (multiple values for the same key). Establish a small
set of *standard* keys by convention while allowing new ones freely:

- **status** — a project's lifecycle: *active* (touched recently), *idle* (touched
  within the last year), *archived* (older), plus *done*, *blocked*, and *idea*.
- **tag** — a repeatable free-form label.
- **project** — ties a topic, note, or source to a project's slug. Drives
  project-scoped search and export grouping.
- **last_active** — a date marking real activity, used by the health check to find
  projects that claim to be active but have gone quiet.
- **provenance keys** — for sources: where it came from and what kind of thing it is.
- **qualifiers** — things like priority or confidence.

### Links

Links are **versioned, typed, directed edges** between documents, also attached to a
revision. Define a small vocabulary of edge kinds, each with a clear meaning:

- **related** — a generic association (the default).
- **part_of** — hierarchical containment.
- **supersedes** — this document replaces the target.
- **cites** — this document references the target as a source.
- **contradicts** — this document's claim conflicts with the target's. This is the
  important one: making contradiction a first-class, *structural* edge means the
  health check can surface conflicts instead of letting them rot silently.

A link's target must already exist — linking to a non-existent slug is an error.

### The event log

Maintain a separate **append-only timeline** recording every meaningful action: store
creation, each ingest, each search, each health check, each revert. This is the audit
trail and the "what happened lately" view. Keep it decoupled from documents (don't
hard-link events to document rows) so that deleting a document during a revert never
has to disturb the immutable log.

---

## 3. Storage and invariants

Use embedded, transactional storage (an in-process SQL database is the natural fit).
The schema should express:

- A **documents** table holding immutable identity (type, slug, creation time), with a
  uniqueness constraint on slug and a constraint restricting type to the allowed set.
- A **revisions** table keyed by a monotonic counter, referencing its document, with
  the snapshot fields and bookkeeping. Deleting a document should cascade to its
  revisions.
- **Metadata** and **links** tables, each keyed to a revision and cascading on delete.
  Constrain link kind to the allowed vocabulary.
- An **events** table, append-only.
- A defined notion of **"current state"** — the latest revision per document — that all
  reads go through. In a relational store this is naturally a view selecting the
  max-counter revision per document.
- A **full-text search index** covering only the *current* revision of each document
  (title, body, summary). It is maintained by the command layer, not by the storage
  engine's own triggers, because it must reflect only the latest revision of each
  document — which the append-only revision history can't express on its own.

**Enforce immutability in the storage layer.** Install guards that abort any attempt to
update or delete a revision, update a document's identity, or update or delete an
event. The *only* code permitted to delete is the revert command, which lifts the
relevant guard inside a single transaction, does its work, and restores the guard
before committing. This makes the append-only promise structural rather than a thing
the agent has to remember.

**Configuration:** the store should live at a sensible default location with an
environment-variable override, so a test or a second instance can point elsewhere
without code changes. Don't bake a personal directory layout into the design.

---

## 4. The one write path

Every command that changes state — creating a document, updating one, adding a link,
seeding the initial pages — should funnel through a single internal "append a revision"
routine. Getting this routine's behavior right is the core of the whole system. It must:

1. **Decide create vs. update by whether the slug already exists.** A brand-new slug
   requires a type and a title (and a body); an existing slug ignores type and title
   unless the caller tries to *change* the type, which is an error — type is part of
   immutable identity.

2. **Carry forward unspecified fields.** On an update, any field the caller didn't
   provide inherits its value from the previous revision. This is what lets a small
   change — say, flipping a project's status — be expressed by passing only the thing
   that changed. Distinguish "not provided" from "provided but empty"; only the former
   inherits.

3. **Treat metadata and links as additive by default.** New metadata and links are
   *appended* to whatever carried forward. Offer explicit "replace" switches that start
   from an empty set instead of carrying forward, for when the caller wants a clean
   slate. De-duplicate links while preserving order.

4. **Auto-link from the body.** Scan the body for a wiki-style reference syntax (a slug
   wrapped in double brackets). Each reference whose target document *exists* becomes a
   *related* edge automatically — unless it's a self-reference or already linked. A
   reference to a slug that doesn't exist yet is silently ignored: it's a useful marker
   for "a page worth writing later," not an error. Provide a switch to disable
   auto-linking. (Explicit links, by contrast, *do* error on a missing target — the
   asymmetry is intentional.)

5. **Validate explicit link targets** and reject links to non-existent documents.

6. **Refresh the search index** for the affected document so search always reflects the
   new current revision.

The command layer wraps this routine, records an event, and commits. Keep the routine
itself free of transaction and event concerns so all write commands share identical
core semantics.

---

## 5. The commands and what each must do

Describe the tool as a small set of verbs. Each verb's *behavior* matters more than its
exact flag names.

- **Initialize** — create the store (idempotently, so re-running it also serves as a
  schema upgrade) and seed the two system pages (*home* and *now*). Refuse every other
  command if the store doesn't exist yet, pointing the user at initialize.

- **Ingest** (the primary write verb) — create or update a document. Accept the slug,
  optionally type/title/summary, a body (from a literal, a file, or standard input),
  the author and reason, and any metadata and links to add (with replace switches). For
  a new slug, type/title/body are required; for an existing one, pass only what changed
  and let the rest carry forward.

- **Batch ingest** — accept a structured file (or a directory of them) describing many
  documents at once, one record per document. Each record runs *in isolation* (its own
  savepoint) so a single malformed record fails alone while the rest succeed; report
  per-record failures. This is how you bulk-import a stack of sources.

- **Link** — add one typed edge between two existing documents. Because it goes through
  the append-a-revision routine, adding an edge is itself a versioned, revertible
  change.

- **Get** — read one document. Offer three renderings: a human-readable page (front
  matter + body + a links section), the raw body only, and a structured/machine form
  for programmatic use.

- **Recall** (search) — full-text search returning ranked hits with highlighted
  snippets. Tokenize the query into words and OR them together so partial matches
  surface; rank by a relevance measure that favors documents matching more and rarer
  terms. Quote terms so the user's words can't be misread as search-operator syntax.
  Allow narrowing by type and by project, and limiting the count. Log the search as an
  event.

- **Index** (catalog) — list all current documents grouped by type, annotated with
  status where present.

- **Log** — show the recent event timeline.

- **History** — list every revision of one document (counter, time, author, reason) so
  you can see how a page evolved.

- **Lint** (health check) — report and total up problems: documents that nothing links
  to (orphans, excluding system pages); pairs joined by a *contradicts* edge that need
  resolving; current documents missing a summary; and projects marked active whose
  last-activity date has gone stale past a threshold. Log it as an event. This verb is
  what keeps the store from quietly rotting as it grows.

- **Export** — regenerate the human-readable tree from the database: one file per
  current document, organized by type (and nested under their project where one is set),
  plus a generated index and a log dump. Strictly one-way and disposable.

- **Revert** (the only delete path, run by the human) — select revisions by author
  within a time window. Default to a *dry run* that lists what would be removed; require
  an explicit confirm flag to act. When acting, within one transaction: lift the delete
  guard, remove the matching revisions (their metadata and links cascade away), drop any
  document left with zero revisions, rebuild the search index from scratch, restore the
  guard, and log the revert. Each affected document's current state falls back to its
  last surviving revision.

Across all write verbs, default the author to an environment variable (then to
"unknown") so an agent can set its identity once. Treat author and reason as a discipline
the agent always supplies — they are what make revert precise.

---

## 6. Writing the agent-facing skills

A knowledge base only earns its keep if the agent reliably *uses* it. That reliability
comes from **skills** — short, declarative instruction documents the agent loads on
demand. Treat the skills as a first-class deliverable, not an afterthought. This is the
part most worth getting right, because it's the difference between a tool that exists
and a tool that gets used.

### What a skill is

A skill is a small document with two parts:

- **A trigger description** — one or two sentences stating *when* this skill applies,
  written so the agent can match it against the situation it's in. Lead with concrete
  triggers: the kinds of tasks, and the literal phrases a user might say ("remember
  this," "what did we decide about X," "clean up the knowledge base"). The description is
  doing retrieval work — it's how the agent decides to reach for the skill at all — so
  make it specific and situational, not abstract.

- **A procedure body** — the steps to follow once triggered, in imperative voice, short
  enough to act on without re-reading. Show the exact commands. Call out the easy
  mistakes. End with the discipline that's easy to skip.

Write three skills, one per core habit. Each should be independently loadable and should
cross-reference the others by name.

### Skill 1 — Recall (read before working)

*Trigger on:* the start of any non-trivial task, and any time the user references past
work, a prior decision, project status, or "what do we know about X."

*Procedure to encode:*

1. Orient first, once per session — read the *now* page, and the relevant project's page
   if a project is in play.
2. Search with the recall verb; narrow by type or project when the topic is broad.
3. Read the promising hits in full, and follow their links — especially *supersedes* and
   *contradicts* edges, which tell you which version of a claim currently holds.
4. Ground the actual work in what was found, and cite the slugs when telling the user
   where something came from.
5. Note that read-only ad-hoc queries against the store are fair game for structured
   questions the search verb doesn't cover.
6. Make explicit the feedback loop: if recall turns up *nothing* and the topic matters,
   that's the signal to ingest what you learn during this task.

### Skill 2 — Ingest (write after meaningful outcomes)

*Trigger on:* finishing something worth remembering — a decision, a finding, a status
change, a research takeaway — or the user saying "remember this," "log that," "note
this," or handing over a source to process.

*Procedure to encode:*

1. **Recall first**, so you update an existing page instead of creating a duplicate.
2. **Identify what you're filing** and pick the type accordingly: a source (preserve the
   original material, record where it came from), a topic (a synthesized, reusable
   write-up), a project (status and open threads), or a note (a kept answer).
3. **Write or update the primary page** with a one-line summary, the author and reason,
   the body, and relevant metadata. Stress that on an update you pass *only what
   changed*.
4. **Cross-reference deliberately** — use the in-body reference syntax for plain related
   links, and explicit typed links for the rest. Spell out the key rule: when new
   information *conflicts* with an existing claim, add a *contradicts* edge rather than
   silently overwriting the old claim.
5. **Update project status** when it changed, and **update the *now* page** when the
   active focus shifted.
6. State the discipline plainly: always set author and reason (they make reverts
   precise); keep bodies synthesized and current rather than raw dumps (sources
   excepted); don't regenerate the export on every write — that's an occasional
   snapshot; and reach for batch ingest when filing many sources at once.

A good ingest of a substantial source usually **touches several pages** — the source or
topic page, the affected project's status, the links between them, and possibly the *now*
page. Say so explicitly in the skill, or the agent will file one page and stop.

### Skill 3 — Lint (keep it healthy)

*Trigger on:* periodic upkeep, the user asking to clean up or audit the store, or having
just finished a batch of ingests.

*Procedure to encode:*

1. Run the health check and act on each category it reports: link the orphans (or
   confirm they're intentionally standalone); resolve contradictions by deciding which
   claim holds, updating the losing page, and adding a *supersedes* edge where one
   replaces the other; add the missing summaries; and reconcile stale-active projects
   with the user (idle? archived? done?).
2. Go beyond the mechanical check: suggest questions worth investigating, sources worth
   finding, and concepts that are referenced but lack their own page — and offer to fill
   those gaps.
3. Re-run until clean. Note that every fix is just another revision, so it's all safe and
   reversible — and that this is a natural moment to regenerate and commit the export if
   the user wants a human-readable diff of how the store evolved.

### Skill-writing principles

- **Front-load the triggers.** The description is retrieval bait; if it's vague, the
  skill never fires when it should.
- **Encode the non-obvious discipline, not the obvious mechanics.** "Always set author
  and reason," "add a contradicts edge instead of overwriting," "an ingest touches
  several pages" — these are the things an agent skips without prompting.
- **Make the skills reference each other.** Recall ends by pointing at ingest; lint is a
  natural follow-on to a batch of ingests. The habits reinforce as a loop.
- **Keep them short and imperative.** A skill is read mid-task; it must be scannable.
- **Pair the skills with a single contract document** at the root of the project that
  states the mental model and the two rules once, authoritatively, for an agent
  encountering the store for the first time.

---

## 7. How an agent uses it, end to end

The intended loop, which the skills exist to make automatic:

1. **Start of a task →** orient on the *now* page, recall the relevant topics and
   project, read the hits and follow their links. Don't rediscover known context.
2. **During the task →** ground decisions in what was recalled; cite slugs back to the
   user.
3. **After a meaningful outcome →** ingest it: write or update the primary page, update
   project status, cross-reference (including contradictions), and refresh *now* if the
   focus moved.
4. **Periodically →** lint, fix what it finds, and optionally export and commit a
   human-readable snapshot.
5. **If a run goes wrong →** the human reverts that agent's revisions in the bad window;
   earlier good state is untouched.

---

## 8. Build checklist and invariants to preserve

To stand one up:

1. Define the schema: documents (immutable identity), append-only revisions ordered by a
   monotonic counter, versioned metadata and links, an append-only event log, a
   current-state view, a current-only search index, and storage-level guards against
   mutation.
2. Build the single append-a-revision routine with create-vs-update, carry-forward,
   additive metadata/links, auto-linking, target validation, and search-index refresh.
3. Build the command surface on top of it: initialize, ingest, batch ingest, link, get,
   recall, index, log, history, lint, export, revert.
4. Seed the *home* and *now* system pages on initialize.
5. Write the contract document and the three skills (recall, ingest, lint), with
   front-loaded triggers and the non-obvious discipline spelled out.
6. Keep the database out of version control; commit the program, schema, contract,
   skills, and optionally the regenerated export tree.

**Invariants any faithful reimplementation must keep:**

- The database is the only source of truth; exports are one-way and disposable.
- Writes only ever append revisions; current state is the latest revision per document,
  ordered by a monotonic counter rather than by timestamp.
- All writes flow through one routine with identical create/update, carry-forward,
  additive-metadata, auto-link, and search-sync semantics.
- Storage-level guards block mutation of revisions, document identity, and events; only
  the revert path lifts a guard, transactionally, and restores it.
- Every revision records its author and reason; revert is keyed on author plus a time
  window, which is why those fields are non-negotiable discipline.
- The search index covers only current revisions and is maintained by the command layer.
- Search ORs the query terms and ranks by relevance, favoring more and rarer matches.
- The skills are part of the deliverable: without them the agent won't form the
  recall-before / ingest-after habits the whole design depends on.
