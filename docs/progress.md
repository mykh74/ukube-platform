# Progress

Updated by the `milestone` skill. One row per build-order milestone from [roadmap.md](roadmap.md).

| # | Milestone | Status | Notes |
|---|---|---|---|
| 1 | Core and in-memory adapter | not started | |
| 2 | Posting engine | not started | |
| 3 | SQLite adapter | not started | |
| 4 | REST API v2 | not started | |
| 5 | Frontend runtime | not started | |
| 6 | Frontend configurator | not started | |
| 7 | Example app | not started | |

## Milestone 1 tasks from ADR 0002

These come from [ADR 0002](adr/0002-mvp-scope-tenancy-ids-numbering-period-lock.md) and are to be refined by the `milestone` skill:

- [ ] `app` in request context and every store key (`DocRef`, `DocQuery`, `MovementQuery`); `tenant` only as a constant in `config/app.yaml`
- [ ] Injectable UUIDv7 generator; create with client-supplied id → conditional create, `ErrAlreadyExists`
- [ ] Reference value type `{type, id, space?}`; reject non-local `space` with `ErrValidation`
- [ ] Metadata definitions carry `version`; cross-definition references by name only
- [ ] Document type metadata: number `prefix`
- [ ] Number allocator: conditional create of `(type, year, seq)` within the app, retry on conflict, assigned on first save; new number when a save moves the date to another year; external numbers checked for uniqueness
- [ ] Movements carry `documentId` and a copy of the document's type, number and timestamp; `postingId` stays internal
- [ ] Stored totals: `PutTotal`/`QueryTotals`, current balance and state, accumulator buckets, `lastOp`, rebuild from movements (the update step in post and unpost is milestone 2)
- [ ] Lock date per app: forward-only setter with an audit entry; `ErrPeriodClosed` on create, save, post, unpost, and on a save that moves the date before the lock
- [ ] Tests: id conflict; concurrent number allocation (no duplicates, run with `-race`); per-year sequences; renumbering when the year changes; external numbers; every lock-date rejection path; lock date cannot move back
- [ ] Conformance suite: number records, lock date and stored totals (equal to totals computed from movements) covered for every adapter

## Milestone 1 tasks from ADR 0003

- [ ] Scaffold `backend/` Go module (and `frontend/` later, milestone 5)
- [ ] `Scope{App}` type with slug validation (`^[a-z0-9][a-z0-9-]{0,62}$`); explicit in every ref, query and store method; never read by adapters from `ctx`
- [ ] Injectable clock: revision `at` (UTC, microseconds), metadata `version`
- [ ] Built-in required `date` attribute on every document type; validation rejects documents without it; day/year in UTC
- [ ] Number allocator: max + 1 with bounded retry; gaps allowed; external numbers as free strings reserved per type and year, not advancing the counter
- [ ] Metadata store: `version` = ms timestamp strictly increasing per definition; `expectedVersion` on save → `revision_conflict`; create → `already_exists`; latest only
- [ ] Lock-date history `{lockDate, at, by}` via conditional create; current = latest
- [ ] Movement `timestamp` always equals the document's `date`, with microseconds; no per-movement override
- [ ] Tests: cross-app isolation in the conformance suite (documents, movements, numbers, postings, lock dates); invalid slugs; missing `date`; UTC year boundary; metadata version conflict and monotonic version with a frozen clock; external number conflict and counter unaffected; lock-date history records `by` and `at`

## Decisions log

- [ADR 0001](adr/0001-distributed-storage-and-period-archiving.md): distributed storage and period archiving (proposed, post-MVP)
- [ADR 0002](adr/0002-mvp-scope-tenancy-ids-numbering-period-lock.md): MVP scope, tenancy, ids, numbering, period lock, stored totals (accepted)
- [ADR 0003](adr/0003-repo-layout-isolation-document-date-metadata-version.md): repo layout, per-app isolation, document date and timestamp, numbering, metadata version (accepted)
