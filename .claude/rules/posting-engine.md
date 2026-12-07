---
paths:
  - "backend/internal/posting/**"
  - "backend/internal/lock/**"
  - "backend/internal/document/**"
---

# Posting engine rules (design.md §3, §6)

The step order is part of the contract. Do not reorder, merge or skip steps.

**Post:** lock doc, check `unposted` and date ≥ lock date → load latest revision, run script (memory only) → validate against register metadata → create posting `pending` with `registers[]` → write movements tagged `postingId` → **set `committed` (commit point)** → append revision `posted`.
On failure in steps 2–5: set `failed`+reason → delete movements by postingId in every listed register → set `rolledBack` → append `post_failed` revision with reason. Document stays `unposted`.

**Unpost:** lock doc, check `posted` and date ≥ lock date → **set active posting `retiring` (commit point)** → append `unposted` revision → delete movements → set `retired`.

**Recovery** (startup + periodic, over `PostingLog.Unfinished()`):
- `pending`/`failed` → delete movements, `rolledBack`, append `post_failed` reason `"interrupted"` if missing.
- `committed` without its `posted` revision → append it.
- `retiring` → append `unposted` if missing, delete movements, `retired`.

Must hold:
- Every step idempotent; recovery can run repeatedly and concurrently with a crashed previous run.
- Visibility: register reads exclude postings in `pending|failed|retiring`. Any new read path must apply this filter.
- Posting sequence is assigned per app **at commit**, not at start.
- One posting mutex per app (v1), behind `Locker`. Document lock serializes save/post/unpost per doc.
- No automatic repost. Saving a posted document returns `ErrDocumentPosted`.

Tests required for any change here: success, script failure, validation failure, write failure part-way (fault-injecting store wrapper), and a crash after **every** step for both post and unpost followed by recovery, asserting final state + visibility. Use the `test-engineer` agent; finish with the `design-reviewer` agent.
