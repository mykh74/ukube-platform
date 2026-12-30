# 0002. MVP scope: tenancy, identifiers, numbering, period lock, open source only

- Status: accepted
- Date: 2026-12-03 (revised 2026-12-27 after review: one installation per tenant, no tenant in keys or URLs; renumbering; stored totals)
- Resolves: open questions #4 (numbering) and #5 (closed periods) in design.md §12
- Related: [ADR 0001](0001-distributed-storage-and-period-archiving.md) (distributed target architecture, post-MVP)

## Context

[ADR 0001](0001-distributed-storage-and-period-archiving.md) describes where the platform must go at scale: sharded data, period archiving, distributed posting. The product owner decided:

- **Build the MVP first** and keep its logic as simple as possible.
- **Open source only.** No paid products.
- **A tenant is an organization, and tenants are independent.** Each one owns its database, configuration, apps and API. One organization's data, logic and configuration never mix with another's. Later, tenants must be able to use **shared public data** (shared product, customer and supplier repositories) and to **share or exchange configuration**: whole configurations, parts of structures, algorithms.
- **UUIDs** identify catalogs and documents, because data arrives from many sources and nodes.
- **Period granularity is dynamic.** It depends on the register, its data volume and use case, following accounting practice. For example, inventory is tracked per day: the stock left at the end of each day.
- **Old periods (years) never reopen.** Recent periods (for example within a quarter) stay editable, following accounting practice.
- **Numbering follows accounting practice.**

The MVP must include the few things that are expensive to retrofit (keys, identifiers, data formats) and nothing else.

## Decision

### 1. MVP scope rule
The MVP is design.md milestones 1–7 on a **single node** (in-memory and SQLite adapters). Everything in ADR 0001 is post-MVP. The MVP includes only these "seams", because adding them later would mean migrating data or breaking APIs:

- the app in every key,
- UUIDv7 identifiers,
- a reference format that can point to a shared data space,
- self-contained metadata definitions,
- document numbers,
- the period lock date,
- stored register totals.

### 2. Open source only
- **MVP stack:** Go, goja, SQLite, Next.js, React, MUI core + **MUI X community editions only** (DataGrid and date pickers; no Pro or Premium features), TanStack Query, Monaco.
- **Allowed post-MVP candidates:** PostgreSQL, etcd, ClickHouse, Apache Parquet/Iceberg, OpenSearch, YugabyteDB, Citus. Check the license before adding anything.
- **Excluded:** products whose required features are not under an OSI-approved license (e.g. CockroachDB).

### 3. Tenancy
- **One installation per tenant.** A new organization gets its own installation: its own database, configuration and API. An installation never holds two tenants.
- **The tenant is a configuration constant**, set once in `config/app.yaml` when the installation is created. It is not part of store keys, records, `Scope`, API paths or requests.
- **A tenant may have its own domain**, for example `https://acme.com/v2/apps/store/...`. The domain belongs to hosting; the application doesn't parse it.
- **A tenant can run several apps.** Metadata and data are scoped by `app`, and every store key starts with `app`. This is kept as an experiment: if one app per tenant proves to be enough, `app` can be removed later.
- **API base path:** `/v2/apps/{app}`.

**Hosting options.** All of them keep one database per tenant, and the application code is the same:

| Option | How it works | Good for | Cost |
|---|---|---|---|
| **A. Tenant hosts it** | The organization runs the binary and database on its own server and domain | Organizations that must keep data in-house | The tenant handles upgrades and backups |
| **B. We host one process and one database per tenant** (recommended default) | One container per tenant, routed by domain | Most customers; full isolation with simple operations | A small fixed overhead per tenant |
| **C. We host one shared process with a database per tenant** | The process picks the database from the domain | Very many small tenants | The process must know about tenants, so a bug could cross organizations. Not planned. |

For development, run one local process with a SQLite file, which is option A on a laptop.

**Forecast, not built in the MVP.** Two later features need the data formats to leave room for them:

- **Shared data spaces.** A publisher offers catalogs that several organizations can read.
  - *Example:* a public product repository, `public-products`, holds "Bolt M8". Acme selects it on a goods receipt instead of creating its own product. The receipt stores the reference and a copy of the name, so it stays readable when the repository is offline.
  - *What the MVP does for it:* a reference has an optional `space` naming the shared space. The MVP accepts only local references and rejects the rest with `validation_error`.

```json
{ "type": "Product", "id": "0193a1f2-..." }
{ "type": "Product", "id": "0193b7c4-...", "space": "public-products" }
```

  The first reference is local (the MVP case). The second points to a shared space (later).

- **Configuration packages.** One organization reuses another's configuration, in whole or in part.
  - *Example:* Acme builds a good "warehouse" configuration: the `GoodsReceipt` document, the `InventoryBalance` register, a form and a movement script. It exports them as package `warehouse 1.0`, and Beta imports the package into its own installation. Only configuration moves, never Acme's receipts or stock.
  - *What the MVP does for it:* each metadata definition is a self-contained unit, one per `(kind, name)`, with its own `version`. It refers to other definitions by name: `GoodsReceipt` says "`warehouse` refers to catalog `Warehouse`", not to an internal database id. An export can therefore list exactly what else it needs.

### 4. Identifiers
- Catalogs, documents and postings use **UUIDv7** (RFC 9562): time-ordered, so database indexes stay compact, and generatable by any node or external source without coordination.
- **The client may supply the id on create.** That enables imports from other systems and safe retries. Create is a conditional create: if the id already exists, the request fails with `already_exists`.
- **Movements are identified by their document:** `documentId` + register + line. A document has at most one active posting, so this is unique among visible movements.
- **Movements carry a copy of the document's identifying fields:** document type, number and timestamp. Reference values in dimensions and auxiliaries keep their view columns, such as the product name. A register report can then be shown without requests to the node that holds the document or the product.
- **`postingId` stays as an internal tag.** It can't be replaced by `documentId`, because a document can be posted, unposted and posted again. *Example:* receipt `GR-2026-000123` is posted (`p-1`), unposted, corrected and posted again (`p-2`). If the server crashed before all `p-1` rows were deleted, recovery must delete the `p-1` rows and keep the `p-2` rows. Both have the same `documentId`; only `postingId` tells them apart. Users never see it.

### 5. Document numbering
Accounting practice separates the **internal id** (the UUID) from the **business number** that users, partners and auditors see.

- Each document type defines a number `prefix` in metadata.
- The number is **sequential per document type and restarts every year** (the year of the document date). It is unique within its type and year. It is formatted `{prefix}-{year}-{seq}`, with seq zero-padded to 6 digits. Example: `GR-2026-000123`.
- It is **assigned on first save** (create) and stored in the revision.
- **Numbers are never reused.** Documents are never deleted (there is no delete operation), so deletions create no gaps.
- **If a save moves the document date to another year, the document is renumbered**: it gets the next number of the new year, so the number always shows the year the document belongs to. The old number stays in the earlier revisions and is not reused.
  - *Example:* `GR-2026-000123` is re-dated to 2027 and becomes `GR-2027-000004`.
  - Only unposted documents can be saved, so a renumbered document has no movements. Posting it again writes movements with the new number and timestamp.
- **Allocation:** a conditional create of a number record `(type, year, seq)`, stored under the app like every other record. On a conflict, retry with the next seq. This uses only the existing adapter capabilities.
- **Documents imported** from other systems may keep their external number, if it is unique within its type and year. External numbers don't advance the counter. They are kept when the date moves to another year, but must be unique there too.
- **Post-MVP:**
  - number series per organization (legal entity);
  - an "assign on post" option for legally gapless documents such as VAT invoices;
  - fiscal years that differ from the calendar year.

### 6. Period lock (closed periods)
Accounting practice uses a **lock date** (also called the period closing date). Data dated before it cannot change; corrections go into an open period as adjusting documents.

- **One lock date per app.** In the MVP it is empty, meaning nothing is locked.
- **Rejected with `period_closed`:**
  - creating, saving, posting or unposting a document whose date is before the lock date;
  - a save that moves a document's date to before the lock date.
- **The lock date only moves forward.** Closed periods never reopen. Each change is recorded with who changed it and when.
- **Recommended practice** (documented, not enforced): set the lock date to the start of a year, such as 1 January of the previous year or the year before. Everything before it is a period that will certainly never reopen. *Example:* in December 2026, a lock date of 2025-01-01 closes 2024 and earlier. Move it forward a year at a time, once a year-end close is final.
- **Catalogs** are not period-locked.
- **Post-MVP:**
  - a soft lock date (editable only by an accountant role) once permissions exist;
  - lock dates per organization;
  - a year-end close procedure;
  - archiving of hard-closed periods (ADR 0001).

### 7. Register totals and granularity
Computing every balance from all movements gets slower as the register grows. So **totals are stored**, and movements remain the source of truth from which totals can be rebuilt.

**What is stored in the MVP:**

| Register kind | Stored total |
|---|---|
| `balance` | One row per dimension set: the current balance (the sum of all visible movements) |
| `state` | One row per dimension set: the current state (the latest visible movement) |
| `accumulator` | One row per dimension set **per granularity bucket**: the turnover in that bucket |

"Current" covers all visible movements, including any dated in the future.

**How totals are updated.** The engine updates totals right after the commit point of a post or unpost, while it still holds the app's posting lock:
1. Group the posting's movements by total row (dimension set, plus bucket for accumulators).
2. For `balance` and `accumulator`, add the sum of the facts to the row (subtract on unpost). For `state`, look up the latest visible movement for the dimension set and store it.
3. Write each row as one atomic write. The row also stores `lastOp`, the posting and operation (`p-1/post`) that last changed it.
4. Append the `posted` or `unposted` revision. That revision marks the totals as done.

**Crash safety.** If the server stops part-way, the revision is missing, so recovery repeats the update. It skips rows whose `lastOp` is already this operation, so nothing is counted twice. Before starting a new operation, the engine finishes any unfinished one in the app, so `lastOp` can't be overwritten in between.

**How totals are read:**
- Current balance or state: read one row.
- Balance at T: the current balance minus the movements dated after T.
- State at T: the latest visible movement at or before T.
- Turnover for a period: the sum of the full buckets, plus the movements in partly covered buckets at the edges.
- Reads wait while totals are being updated. If an unfinished operation is still waiting for recovery, reads compute from movements instead.

*Example* (`balance` register, Bolt in Main):

| Event | Movements | Stored balance | `lastOp` |
|---|---|---|---|
| Receipt posted (`p-1`), 5 Nov | +100 | 100 | `p-1/post` |
| Issue posted (`p-2`), 9 Nov | −30 | 70 | `p-2/post` |
| Balance at 6 Nov | | 70 − (−30) = 100 | |
| Issue unposted | | 100 | `p-2/unpost` |

**Granularity** is set per register for its use case, for example `day` or `month` for sales turnover. In the MVP it is the bucket size of accumulator totals. Changing it means rebuilding the totals.

**Post-MVP:** balance and state snapshots per granularity bucket, such as stock at the end of each day. They make balances at old dates fast, and give period close its opening balances.

If the MVP needs to be smaller, `accumulator` is the kind to postpone: the example app doesn't use it.

## Consequences

**design.md:**
- §1: one installation per tenant, scope by app.
- §2: tenant, ids, numbers, the reference format, granularity.
- §3 and §6: period-lock checks; the totals step in post, unpost and recovery.
- §4: the revision record gets `number`; numbering and renumbering.
- §5: keys, number records and stored totals.
- §9: base path, client-supplied id, lock-date endpoint, the `period_closed` and `already_exists` codes.
- §10: MVP note.
- §12: #4 and #5 resolved, new questions on shared spaces and packages.

**Code (milestone 1):**
- `app` in `DocRef`, queries and context; `tenant` only in the configuration;
- a UUIDv7 generator (injectable);
- the reference type with an optional `space`;
- a `version` on metadata definitions;
- the number allocator, with renumbering when the year changes;
- movements with `documentId` and the copied document fields;
- stored totals in the register store, with a rebuild from movements;
- lock-date storage and checks.

**Tests:**
- id conflicts;
- number allocation under concurrency (no duplicates), the per-year reset, renumbering when the date changes year, external numbers;
- every lock-date rejection path, including a save that moves the date across the lock;
- the lock date cannot move backwards;
- totals always equal the result computed from movements, including after a crash at every totals write and after repeated recovery.

**What becomes harder:** post and unpost have one more step, and it needs its own crash tests.

**Simplicity:** no per-bucket balance snapshots, archive, sharding or distributed locks in the MVP.
