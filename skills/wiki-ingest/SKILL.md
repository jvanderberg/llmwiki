---
name: wiki-ingest
description: File knowledge into the personal wiki (the llmwiki repo) — research takeaways, technical decisions, project status changes, or a new source. Use after a meaningful outcome worth remembering next session, or when the user says "remember this", "log this", "note that", or drops a source to process.
---

# wiki-ingest

Write durable knowledge into the shared wiki. The DB is append-only — every ingest
is a new revision, nothing is lost. Always go through the `wiki` CLI, never raw SQL.

## Identify what you're filing

- A **source** (article/paper/datasheet/transcript) → `--type source`, with
  `--source-url` and `--source-type` meta. Store the key extracted content in the body.
- A **topic** (reusable technique, concept, research thread) → `--type topic`.
- A **project** (status, decisions, open threads) → `--type project`, with
  `--meta status=active|idle|archived|done|blocked|idea` and, when known,
  `--meta last_active=YYYY-MM-DD`.
- A **note** (a useful answer/analysis worth keeping) → `--type note`.

## Steps for a substantial ingest (touch several pages)

1. **Recall first** so you update existing pages instead of duplicating
   (`wiki recall "<topic>"`).
2. **Write/update the primary page**:
   ```
   wiki ingest --type topic --slug <kebab-slug> --title "Title" \
     --summary "one-line synthesis" --agent <your-model-id> --reason "..." \
     --body-file /tmp/body.md  --meta tag=... --meta project=<proj>
   ```
   For an update to an existing slug, pass only what changed — other fields,
   meta, and links carry forward automatically.
3. **Cross-reference**: write `[[slug]]` in the body for plain `related` links —
   they become edges automatically. Use `wiki link <from> <kind> <to>` for typed
   edges (`part_of`, `cites`, `supersedes`, `contradicts`). If new info conflicts
   with an existing claim, add a `contradicts` edge rather than overwriting.
4. **Update status**: if a project's state changed,
   `wiki ingest --slug <project> --meta status=<...> --reason "..."`.
5. **Update `now`** if the active focus shifted:
   `wiki ingest --slug now --body-file /tmp/now.md --reason "..."`.

## Discipline

- Always set `--agent <your model id>` and a short `--reason` — that's what makes
  reverts precise.
- Bodies are markdown. Keep them synthesized and current, not raw dumps (except
  `source` docs, which preserve the original material).
- Don't `wiki export` on every ingest; export is a snapshot you run when you want
  a markdown tree or a committable diff.
- **Batch ingest** (many sources at once): write one JSON object per item
  (`slug`, `type`, `title`, `body`, `summary`, `tags[]`, `links[]`, `meta{}`) to a
  directory, then `wiki ingest-json <dir>`. Each record is isolated.
