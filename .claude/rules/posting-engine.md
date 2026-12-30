---
paths:
  - "backend/internal/posting/**"
  - "backend/internal/lock/**"
  - "backend/internal/document/**"
---

# Posting engine rules (design.md §3, §6)

The step order is part of the contract. Do not reorder, merge or skip steps.

**Post:** lock doc, check `unposted` and date ≥ lock date → load latest revision, run script (memory only) → validate against register metadata → create posting `pending` with `registers[]` → write movements tagged `postingId` → **set `committed` (commit point)** → update stored totals → append revision `posted`.
On failure in steps 2–5: set `failed`+reason → delete movements by postingId in every listed register → set `rolledBack` → append `post_failed` revision with reason. Document stays `unposted`.

**Unpost:** lock doc, check `posted` and date ≥ lock date → **set active posting `retiring` (commit point)** → update stored totals → append `unposted` revision → delete movements → set `retired`.

**Recovery** (startup + periodic, over `PostingLog.Unfinished()`):
- `pending`/`failed` → delete movements, `rolledBack`, append `post_failed` reason `"interrupted"` if missing.
- `committed` without its `posted` revision → update totals, append it.
- `retiring` → if `unposted` is missing, update totals and append it; delete movements, `retired`.

Must hold:
- Every step idempotent; recovery can run repeatedly and concurrently with a crashed previous run.
- Visibility: register reads exclude postings in `pending|failed|retiring`. Any new read path must apply this filter.
- Totals (design.md §6.8): one atomic write per row with `lastOp`; skip rows already carrying the same `lastOp`; never update totals once the `posted`/`unposted` revision exists. Finish any unfinished posting of the app before starting a new one.
- Movement `timestamp` = the document's `date`; scripts can't override it.
- Posting sequence is assigned per app **at commit**, not at start.
- One posting mutex per app (v1), behind `Locker`. Document lock serializes save/post/unpost per doc.
- No automatic repost. Saving a posted document returns `ErrDocumentPosted`.

Tests required for any change here: success, script failure, validation failure, write failure part-way (fault-injecting store wrapper), and a crash after **every** step for both post and unpost followed by recovery, asserting final state + visibility + totals equal to totals computed from movements. Use the `test-engineer` agent; finish with the `design-reviewer` agent.
