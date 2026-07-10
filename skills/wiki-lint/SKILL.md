---
name: wiki-lint
description: Health-check the personal wiki (the llmwiki repo) for contradictions, orphans, stale status, and missing summaries, then fix what you can. Use periodically, when the user asks to "clean up / audit the wiki", or after a batch of ingests.
---

# wiki-lint

Keep the wiki healthy as it grows. Run the check, then act on the findings.

## Steps

1. **Run** `wiki lint`. It reports:
   - **Orphans** — non-system docs with no inbound links. Either link them from a
     relevant page (`wiki link`) or confirm they're intentionally standalone.
   - **Contradictions** — pages joined by a `contradicts` edge. Investigate, decide
     which claim holds, update the losing page, and add a `supersedes` edge if one
     replaces the other.
   - **Missing summary** — add a one-line `--summary` via `wiki ingest`.
   - **Stale active (>90d)** — projects marked `active` whose `last_active` date is
     old. Ask the user whether status should change to `idle`/`archived`/`done`, or
     update it.
2. **Suggest** new questions to investigate, sources to find, or concepts that are
   referenced but lack their own page. Offer to fill gaps with a web search.
3. Re-run `wiki lint` to confirm it's clean.

## Notes

- Fixing things means new revisions (append-only) — safe and reversible.
- This is a good moment to `wiki export` and commit the markdown tree if the user
  wants a human-readable diff of the wiki's evolution.
