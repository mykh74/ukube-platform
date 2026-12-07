# 0002. MVP scope: tenancy, identifiers, numbering, period lock, open source only

- Status: accepted
- Date: 2026-12-03
- Resolves: open questions #4 (numbering) and #5 (closed periods) in design.md §12
- Related: [ADR 0001](0001-distributed-storage-and-period-archiving.md) (distributed target architecture, post-MVP)

## Context

[ADR 0001](0001-distributed-storage-and-period-archiving.md) describes where the platform must go at scale: sharded tenants, period archiving, distributed posting. The product owner decided:

- **Build the MVP first** and keep its logic as simple as possible.
- **Open source only.** No paid products.
- **Tenants own their apps.** Every tenant has its own configuration. Later, tenants must be able to use **shared public data** (shared product, customer and supplier repositories) and to **share or exchange configuration**: whole configurations, parts of structures, algorithms.
- **UUIDs** identify catalogs and documents, because data arrives from many sources and nodes.
- **Period granularity is dynamic.** It depends on the register, its data volume and use case, following accounting practice. For example, inventory is tracked per day: the stock left at the end of each day.
- **Old periods (years) never reopen.** Recent periods (for example within a quarter) stay editable, following accounting practice.
- **Numbering follows accounting practice.**

The MVP must include the few things that are expensive to retrofit (keys, identifiers, data formats) and nothing else.

## Decision

### 1. MVP scope rule
The MVP is design.md milestones 1–7 on a **single node** (in-memory and SQLite adapters). Everything in ADR 0001 is post-MVP. The MVP includes only these "seams", because adding them later would mean migrating data or breaking APIs:

- the tenant in every key,
- UUIDv7 identifiers,
- a reference format that can point outside the tenant,
- self-contained metadata definitions,
- document numbers,
- the period lock date.

### 2. Open source only
- **MVP stack:** Go, goja, SQLite, Next.js, React, MUI core + **MUI X community editions only** (DataGrid and date pickers; no Pro or Premium features), TanStack Query, Monaco.
- **Allowed post-MVP candidates:** PostgreSQL, etcd, ClickHouse, Apache Parquet/Iceberg, OpenSearch, YugabyteDB, Citus. Check the license before adding anything.
- **Excluded:** products whose required features are not under an OSI-approved license (e.g. CockroachDB).

### 3. Tenancy
- **The tenant owns apps.** Metadata and data are scoped by `(tenant, app)`. Every store key starts with `tenant, app`. Request context carries both; nothing global.
- **API base path:** `/v2/tenants/{tenant}/apps/{app}`. When authentication exists, the tenant in the path must match the caller's identity.
- **Forecast, not built in the MVP**, but the formats must allow it:
  - **Shared data spaces.**
    - A publisher (a tenant or a platform "commons" space) exposes catalogs, such as products, customers or suppliers.
    - Subscriber tenants reference those records read-only.
    - Because reference attributes copy view columns, documents stay readable without live access.
    - A local copy or override may come later.
  - **Configuration packages.**
    - Versioned bundles of metadata definitions, forms and movement scripts.
    - They can be exported from one tenant's app and imported into another, as a whole configuration or as parts.
    - Updates happen by diffing package versions (similar to 1C configuration supply and extensions).
- **MVP seams for that forecast:**
  - **References** are stored as `{ "type": "...", "id": "<uuid>" }`, plus an optional `"space": { "tenant": "...", "app": "..." }`. If `space` is absent, the reference is local. The MVP rejects non-local references (`validation_error`).
  - **Metadata definitions** are self-contained units, one per `(kind, name)`. Each carries its own `version`, and references to other definitions are by name, so a definition can be exported without hidden dependencies.

### 4. Identifiers
- Catalogs, documents and postings use **UUIDv7** (RFC 9562): time-ordered, so database indexes stay compact, and generatable by any node or external source without coordination.
- **The client may supply the id on create.** That enables imports from other systems and safe retries. Create is a conditional create: if the id already exists, the request fails with `already_exists`.
- Movements need no id of their own; they are identified by `postingId` + register + line.

### 5. Document numbering
Accounting practice separates the **internal id** (the UUID) from the **business number** that users, partners and auditors see.

- Each document type defines a number `prefix` in metadata.
- The number is **sequential per `(tenant, app, document type, year of the document date)`** and formatted `{prefix}-{year}-{seq}`, with seq zero-padded to 6 digits. Example: `GR-2026-000123`.
- It is **assigned on first save** (create) and stored in the revision.
- **Numbers are never reused.** Documents are never deleted (there is no delete operation), so deletions create no gaps.
- If the document date later moves to another year, the number stays. The year in a number is the year it was issued in.
- **Allocation:** a conditional create of a number record `(tenant, app, type, year, seq)`. On a conflict, retry with the next seq. This uses only the existing adapter capabilities.
- **Documents imported** from other systems may keep their external number, if it is unique within `(tenant, app, type, year)`. External numbers don't advance the counter.
- **Post-MVP:**
  - number series per organization (legal entity);
  - an "assign on post" option for legally gapless documents such as VAT invoices;
  - fiscal years that differ from the calendar year.

### 6. Period lock (closed periods)
Accounting practice uses a **lock date** (also called the period closing date). Data dated before it cannot change; corrections go into an open period as adjusting documents.

- **One lock date per `(tenant, app)`.** In the MVP it is empty, meaning nothing is locked.
- **Rejected with `period_closed`:**
  - creating, saving, posting or unposting a document whose date is before the lock date;
  - a save that moves a document's date to before the lock date.
- **The lock date only moves forward.** Closed periods never reopen. Each change is recorded with who changed it and when.
- **Recommended practice** (documented, not enforced): keep the lock date at the start of the current quarter, so the current quarter stays editable. Move it to the next year's start once the year-end close is done.
- **Catalogs** are not period-locked.
- **Post-MVP:**
  - a soft lock date (editable only by an accountant role) once permissions exist;
  - lock dates per organization;
  - a year-end close procedure;
  - archiving of hard-closed periods (ADR 0001).

### 7. Register granularity (dynamic)
- The existing register `granularity` field (`minute` … `year`, `current`) is set **per register** for its use case. For example: inventory `day` (stock at the end of each day), sales turnover `day` or `month`, prices (a `state` register) `current`.
- **MVP:** granularity groups `accumulator` turnover results. Balances and states are computed from movements. **No totals or snapshots are stored.**
- **Post-MVP:** granularity becomes the bucket size of the stored **totals**: turnover per dimension set per bucket, maintained at commit.
  - balance(T) = sum of the buckets before T's bucket + the movements inside T's bucket up to T.
  - A back-dated posting updates one bucket and nothing cascades.
  - Opening-balance snapshots are only needed at the archive cutoff.
  - Changing granularity means rebuilding the totals from movements, which remain the source of truth.

## Consequences

**design.md:**
- §1: the tenancy rule.
- §2: tenant, ids, numbers, the reference format, granularity.
- §3 and §6: period-lock checks.
- §4: the revision record gets `tenant` and `number`.
- §5: keys and number records.
- §9: base path, client-supplied id, lock-date endpoint, the `period_closed` and `already_exists` codes.
- §10: MVP note.
- §12: #4 and #5 resolved, new questions on shared spaces and packages.

**Code (milestone 1):**
- `tenant` in `DocRef`, queries and context;
- a UUIDv7 generator (injectable);
- the reference type with an optional `space`;
- a `version` on metadata definitions;
- the number allocator;
- lock-date storage and checks.

**Tests:**
- id conflicts;
- number allocation under concurrency (no duplicates), the per-year reset, external numbers;
- every lock-date rejection path, including a save that moves the date across the lock;
- the lock date cannot move backwards.

**Simplicity:** no totals, snapshots, archive, sharding or distributed locks in the MVP.
