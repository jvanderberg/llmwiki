---
name: wiki-recall
description: Pull prior context, decisions, status, and research from the personal wiki (the llmwiki repo) before doing non-trivial work. Use at the start of any coding or research task, or when the user references past work, project status, or "what did we decide / what do we know about X".
---

# wiki-recall

The wiki (the repo containing the `wiki` CLI and `wiki.db`) is the shared
long-term memory for your LLM agents. Read from it before non-trivial work so you
don't rediscover known context.

## Steps

1. **Orient** (once per session on a project): `wiki get now` and, if a project is
   in play, `wiki get <project-slug>` for current status.
2. **Search**: `wiki recall "<key terms>"`. Narrow with `--type topic`,
   `--project <slug>`, or `--limit N`. It returns ranked pages with snippets.
3. **Read** the promising hits in full: `wiki get <slug>`. Follow `## Links`
   (especially `supersedes`/`contradicts`) to related pages.
4. **Use it**: ground your work in what you found, and cite slugs when you tell the
   user where something came from.

## Notes

- The DB is the source of truth; `wiki recall`/`get` always reflect current state.
- Ad-hoc structured queries are fine: `sqlite3 <llmwiki-repo>/wiki.db "SELECT slug FROM
  current c JOIN meta m ON m.revision_id=c.id WHERE m.key='status' AND m.value='blocked'"`.
- If recall turns up nothing and the topic matters, that's a signal to **ingest**
  what you learn during this task (see the `wiki-ingest` skill).
