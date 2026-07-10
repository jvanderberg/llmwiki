# llmwiki

A personal, LLM-maintained knowledge base: research notes, reusable technical
context, project status, and long-term memory in one queryable SQLite store,
driven by a single Python CLI (`wiki`). You curate sources and ask questions;
your agent (Claude Code, Codex, etc.) does the reading, summarizing,
cross-referencing, and filing.

The core ideas:

- **The DB is the source of truth**, and it is **append-only** — an "edit" is a
  new revision, so every change is auditable and reversible (`wiki revert`).
- Agents write only through the `wiki` CLI, which enforces the invariants.
- Markdown (`wiki export`) is a one-way derived view, never hand-edited.
- Three **skills** (recall / ingest / lint) teach the agent the habits that make
  the store actually get used: *recall before non-trivial work, ingest after
  meaningful outcomes, lint periodically*.

The full design rationale is in [SPEC.md](SPEC.md).

## What's in this repo

```
wiki        the CLI (Python 3 stdlib only, no dependencies)
schema.sql  the SQLite schema (append-only guards, FTS, current-state view)
wiki.db     a freshly seeded database (just the `home` and `now` pages)
CLAUDE.md   the agent contract — loaded automatically by Claude Code in this repo
AGENTS.md   symlink to CLAUDE.md, for Codex and other agents
skills/     the three agent skills: wiki-recall, wiki-ingest, wiki-lint
SPEC.md     the design specification
```

## Installation

The easiest way to install: clone this repo, open it in Claude Code (or another
coding agent), and say **"install this — follow the README"**. The steps below
are written for the agent to execute; a human can follow them too.

### Agent install procedure

You (the agent) are installing a personal knowledge base for your user. Work
from the clone of this repo; `$REPO` below means its absolute path. Every step
is idempotent — safe to re-run.

1. **Check prerequisites.** Python 3.9+ with SQLite FTS5:

   ```sh
   python3 -c "import sqlite3; sqlite3.connect(':memory:').execute('CREATE VIRTUAL TABLE t USING fts5(x)'); print('ok')"
   ```

   If this fails, stop and tell the user their Python lacks FTS5 (rare; stock
   macOS/Linux Python has it).

2. **Put the `wiki` CLI on PATH.** It locates `wiki.db` next to the real script,
   so a symlink is correct (`$WIKI_DB` overrides if ever needed):

   ```sh
   mkdir -p ~/.local/bin
   ln -sf "$REPO/wiki" ~/.local/bin/wiki
   ```

   Verify with `which wiki`. If `~/.local/bin` is not on the user's PATH, add it
   in their shell profile (e.g. `export PATH="$HOME/.local/bin:$PATH"` in
   `~/.zshrc`) and use the absolute path for the remaining steps.

3. **Verify the store works:** `wiki get now` should print the seeded "Now"
   page. If the user prefers a fresh, untracked DB instead of the seeded one:
   delete `wiki.db`, append `wiki.db` to `.gitignore`, and run `wiki init`.

4. **Install the skills** so they trigger from any project. For Claude Code,
   symlink each into the user skills directory:

   ```sh
   mkdir -p ~/.claude/skills
   ln -sfn "$REPO/skills/wiki-recall" ~/.claude/skills/wiki-recall
   ln -sfn "$REPO/skills/wiki-ingest" ~/.claude/skills/wiki-ingest
   ln -sfn "$REPO/skills/wiki-lint"   ~/.claude/skills/wiki-lint
   ```

   (For other agents, install `skills/*/SKILL.md` wherever that agent loads
   skills from, or fold their contents into its global instructions.)

5. **Register the wiki in the user's global agent instructions** so every
   session knows it exists. For Claude Code that file is `~/.claude/CLAUDE.md`
   (create it if missing; for Codex, `~/.codex/AGENTS.md` or equivalent). If it
   doesn't already contain a "Personal wiki" section, **append** — never
   overwrite — the following, replacing `$REPO` with the real path:

   ```markdown
   ## Personal wiki (long-term memory)

   A personal knowledge base lives at $REPO — research notes, reusable
   technical context, project status, and long-term memory in one SQLite-backed
   store, driven by the `wiki` CLI (on PATH).

   - **Recall before non-trivial work:** run `wiki recall "<topic>"` (and
     `wiki get now`) to pull prior context, decisions, and project status before
     starting a coding or research task.
   - **Ingest after meaningful outcomes:** run `wiki ingest ...` to file
     decisions, findings, status changes, and research takeaways worth
     remembering next session.
   - Full conventions: $REPO/CLAUDE.md. Workflows: skills `wiki-recall`,
     `wiki-ingest`, `wiki-lint`. The store is append-only and reversible
     (`wiki revert`).
   ```

6. **Verify the install end to end**, then report the results to the user:

   ```sh
   wiki get now          # prints the Now page
   wiki lint             # "wiki lint: clean."
   ls -l ~/.claude/skills/wiki-*   # three symlinks into $REPO/skills
   ```

   Finally, confirm the "Personal wiki" section is present in the global
   instructions file. Tell the user to start a new agent session so the skills
   and global instructions load.

## Quickstart

```sh
wiki get now                     # orient: current focus
wiki index                       # catalog of all pages
wiki recall "battery charging"   # full-text search
wiki get <slug>                  # read a page

# file something (agents do this for you, with their own --agent id)
wiki ingest --type topic --slug my-first-topic --title "My first topic" \
  --summary "one-line synthesis" --agent human --reason "trying it out" \
  --body "Write markdown here. Reference other pages with [[now]]."

wiki lint                        # health check: orphans, contradictions, stale status
wiki export                      # regenerate the markdown tree in export/
```

Then just work: at the start of a task your agent recalls, at the end it
ingests. If an agent ever makes a mess, `wiki revert --agent <id> --since <ISO>`
shows what it would undo; add `--apply` to do it.

## Requirements

Python 3.9+ (stdlib only) with SQLite compiled with FTS5 — true of the stock
Python on macOS and every mainstream Linux distro.
