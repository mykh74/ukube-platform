# 0003. Repo layout, app isolation, document date and timestamp, metadata version

- Status: accepted
- Date: 2026-12-06 (revised 2026-12-27 after review: tenant removed from scope and URLs; movements use the document timestamp)
- Resolves: open question #1 in design.md §12 (repository layout); clarifies ADR 0002 §3, §5 and §6 before milestone 1
- Related: [ADR 0002](0002-mvp-scope-tenancy-ids-numbering-period-lock.md)

## Context

Before milestone 1 (core and in-memory adapter) a few points were open or underspecified:

- design.md §12 #1: where the new code lives.
- ADR 0002 puts `app` in every key, but the store sketch in design.md §5.2 (`WriteMovements(register, postingID)`, `PostingLog.SetStatus(id, …)`) carries no scope, and CLAUDE.md invariant 8 says the app is request-scoped context. It was unclear whether adapters read the scope from `ctx` or take it explicitly.
- The lock date (§4.2), the number's year (§4.1) and movement times (§6.7) all depend on "the document date", but no field or timezone was fixed. §6.7 said metadata names the date attribute.
- ADR 0002 gives metadata definitions a `version` without saying what it is.
- The number allocator says "retry with the next seq" without saying where to start.
- Details for the lock-date audit entry, app name format, external numbers, and the API base path.

The product owner answered these on 2026-12-06 and revised them in review on 2026-12-27.

## Decision

### 1. Repository layout
The implementation lives in this repository: `backend/` (Go module) and `frontend/` (Next.js), as laid out in CLAUDE.md. The prototypes stay read-only references.

### 2. Strict isolation per app
- An installation belongs to one tenant (ADR 0002 §3), so the tenant is not part of the scope.
- Each app is isolated from every other app in the installation, in data and in transactions. Nothing reads or writes across apps; there is no cross-app posting or lock.
- **Every store call takes an explicit `Scope{App}`**, inside its ref or query (`DocRef`, `DocQuery`, `MovementQuery`) or as a parameter (`RegisterStore`, `PostingLog`, `MetadataStore`, number and lock-date records). Adapters never read the scope from `context.Context`.
- `ctx` carries the scope only from the HTTP layer to the services; services pass it explicitly to stores. This is still request-scoped (invariant 8): there are no globals.
- Locks (the document lock and the per-app posting mutex) are keyed by app, so two apps never contend.
- App names are slugs matching `^[a-z0-9][a-z0-9-]{0,62}$`, validated at the API and in the services (`validation_error`).
- Shared public data (ADR 0002 §3) stays post-MVP. It is the only planned exception to isolation.

### 3. Document date and internal timestamp
- **Every document type has a fixed, required top-level `date` attribute** (`dateTime`): the business date **and time** of the operation. Metadata no longer chooses the date attribute. The configurator shows `date` as a built-in attribute that cannot be removed.
- **Every revision has an internal timestamp, `at`**: the server time of the event (save, post, post_failed, unpost), UTC. It is set by the backend from an injectable clock and cannot be supplied or edited by clients.
- **All timestamps keep microseconds** (`2026-11-18T10:02:13.482615Z`). This is the finest precision that common databases such as PostgreSQL store without loss. Clients may send fewer digits. Two timestamps can still be equal, for example when two documents are entered with the same time, so the posting sequence stays as the tie-breaker.
- **Day and year are computed in UTC** in the MVP: for the lock-date check and for the number's year. A per-app timezone setting is post-MVP.
- **A movement has one time, `timestamp`, and it always equals the document's `date`** (date and time). The engine sets it; a script can't override it. The commit time isn't copied to movements, because the `posted` revision's `at` already records it.
- **Ordering** for state and balance: `timestamp`, then posting sequence, then line.

### 4. Document numbering: simplest auto-increment
- The number is a plain auto-increment per document type and year, as ADR 0002 §5 describes, with the simplest allocation that uses only the adapter capabilities: read the highest existing number record for the key, conditional-create `max + 1`, and on conflict retry (bounded, ≈10 attempts, then an error).
- Gaps are acceptable: if a number is reserved and the revision write then fails, that number is not reused. **Gapless numbering is post-MVP** (with "assign on post").
- When a save moves the date to another year, the same allocation runs for the new year (ADR 0002 §5).
- **External numbers** on imported documents are free-form non-empty strings. They are reserved as number records keyed by the string within the type and year, must be unique there (`already_exists`), and do not advance the counter. If an external number happens to equal a formatted internal number, the allocator skips it on conflict.

### 5. Metadata definition version
- A definition's `version` is assigned by the server on each save: **Unix time in milliseconds**, made strictly increasing per definition (if the clock gives a value ≤ the previous version, use previous + 1). It is an integer, so it sorts and compares simply.
- `PUT /metadata/{kind}/{name}` carries `expectedVersion`. A mismatch fails with `revision_conflict`. Create needs no expected version and fails with `already_exists` if the definition exists.
- The MVP stores only the latest version of each definition. Metadata history is post-MVP (with configuration packages).

### 6. Lock-date audit
- Lock-date changes are stored as an append-only history per app: `{ lockDate, at, by }`, written by conditional create. The current lock date is the latest entry.
- `by` comes from the `X-User` request header, or `"system"` when absent, until authentication exists.

### 7. API base path
`/v2/apps/{app}` everywhere (design.md §9). The tenant is not in the path (ADR 0002 §3).

## Consequences

**design.md:**
- §1 and §5: explicit scope on every store call, no cross-app operations.
- §2 and §4: the fixed `date` attribute and the `at` timestamp; UTC, microseconds.
- §4.1: allocation details, gaps allowed, external numbers.
- §5.2: the interface sketch takes a scope.
- §6.5: locks keyed by app.
- §6.7: a movement's `timestamp` is the document's `date`.
- §8 and §9: metadata `version`/`expectedVersion`; `X-User`.
- §12: #1 resolved.

**Code (milestone 1):**
- `Scope` type with slug validation, in every ref, query and store method;
- injectable clock (`at`, metadata version) alongside the injectable UUIDv7 generator;
- required `date` attribute in document type metadata and in document validation;
- number allocator with max + 1 and bounded retry; external number reservations;
- metadata store with `version` and `expectedVersion`;
- lock-date history store.

**Tests:**
- isolation: the same type and id in two apps never see each other's documents, movements, numbers, postings or lock dates (conformance suite);
- invalid app slugs are rejected;
- a document without `date` is rejected; the year boundary uses UTC;
- timestamps keep microseconds through every adapter; every movement's `timestamp` equals its document's `date`; equal timestamps are ordered by posting sequence;
- metadata version conflict, version strictly increasing with a frozen clock;
- external number conflict; external numbers don't advance the counter;
- lock-date history records `by` and `at`.

**What becomes harder:** a per-app timezone later changes which day and year a document falls in; it will need a migration note for existing numbers (a document near the year boundary could belong to a different year than its number shows).
