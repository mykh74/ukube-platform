# 0001. Distributed storage, tenant sharding and period archiving

- Status: **proposed**
- Date: 2026-12-03
- Affects: design.md §2, §4, §5, §6; open questions #3, #4, #5, #8

## Context

Requirements from the product owner:

1. **Many tenants.** Each tenant runs one or more apps.
2. **One tenant may outgrow a node** (case B). Its data must be sharded horizontally across nodes.
3. **Two kinds of growth:**
   - **Catalogs** grow in size; a large catalog may not fit on one node. Catalogs are not time-bound.
   - **Documents and registers** grow over time. Old periods are snapshotted, closed in the operational databases, and archived to OLAP, where they remain queryable.
4. **Many small databases** (one or more per node), tied together by our own infrastructure. To users and to the engine it behaves as one giant database that serves *the part needed for this use case in this period*.
5. Distributed transactions are needed (or our posting protocol across nodes), along with finer-grained locks and a distributed lock service.

The current design assumes one logical store per app, one posting lock per app, balances computed by scanning all movements, and an in-process `Locker`. None of these scale to the requirements above.

## Decision (proposed)

Build a **federated storage layer** that routes requests over many small Postgres databases ("cells"). Each cell is accessed through the existing Postgres adapter. A **control plane** owns placement and locks. **Time** is a first-class partition: open periods are operational, closed periods go to OLAP.

The federation layer is itself a storage adapter: `distributed`, implementing `DocumentStore`, `RegisterStore`, `PostingLog` and `MetadataStore` by routing to cell adapters. So the core engine stays unaware of distribution, and the **conformance suite runs against it** using N in-memory cells.

### Architecture

```
                ┌──────────────────────── Control plane ───────────────────────┐
                │ Directory (shard map, versioned)   Lock service (etcd leases │
                │ tenants, buckets→cells, periods    + fencing tokens)          │
                │ Number allocator (doc numbering)   Period manager (close/arch)│
                └───────────────▲──────────────────────────────▲───────────────┘
                                │ cached map + epoch            │
 API / posting engine ──► Router (distributed adapter) ─────────┘
                           │        │         │                 │
                     ┌─────▼──┐ ┌───▼────┐ ┌──▼─────┐     ┌─────▼──────────────────┐
                     │ cell 1 │ │ cell 2 │ │ cell N │     │ OLAP: Parquet/Iceberg   │
                     │Postgres│ │Postgres│ │Postgres│ ──► │ on object storage +     │
                     │ open   │ │ open   │ │ open   │ CDC │ ClickHouse              │
                     │periods │ │periods │ │periods │     │ closed periods, history │
                     └────────┘ └────────┘ └────────┘     └─────────────────────────┘
```

### 1. Placement: tenant → buckets → cells

- Every key starts with `tenant` (then `app`).
- Each tenant's data is split into a **fixed number of virtual buckets**, for example 256. Buckets map to cells. A small tenant has all its buckets on one cell; a large one spreads them out. Growing means **moving buckets**, never re-hashing rows.
- The **directory** stores `(tenant, bucket) → cell` with a version (epoch). Routers cache it. Cells reject requests carrying a stale epoch, which makes bucket moves safe: copy, catch up via logical replication, briefly freeze writes to the bucket, flip the map, then clean up.

### 2. What goes into which bucket

The goal is that **most postings touch exactly one cell**. Then the cross-node protocol is the rare path, not the common one.

| Data | Bucket key | Why |
|---|---|---|
| Register movements and totals | Register **partition key** declared in metadata, e.g. `shardBy: [warehouse]`; default: hash of all dimensions | Balance for one dimension set lives on one cell; locks are local |
| Documents and their revisions | The document's partition attribute, e.g. `shardBy: warehouse` or `organization`; default: hash(id) | A document and the movements it produces usually land in the same bucket |
| Posting log record | Same bucket as the document | The commit point sits next to the document |
| Small catalogs | **Replicated** to every cell of the tenant (reference tables) | Local `ctx.catalog` and joins |
| Large catalogs | hash(id) → bucket; marked `sharded` in metadata | Size; catalogs aren't time-bound, so archiving doesn't help them |

Ids encode their bucket (e.g. `<bucket>-<ulid>`), so routing a lookup needs no directory search.

### 3. Time: open periods, closing, snapshots, archive

- Every tenant has a **period calendar** (e.g. monthly) and a **cutoff date**: periods before the cutoff are closed. This resolves open question #5.
- Inside a cell, documents, revisions and movements are **partitioned by period** (Postgres native partitioning). Archiving a period is a partition detach, not a mass delete.
- **Period close** (per tenant, run by the period manager):
  1. Take the period lock. Wait until no posting with a date in the period is in flight; block new posts and unposts dated before the cutoff.
  2. Compute **snapshots** at the cutoff, per bucket:
     - `balance` registers: balance per dimension set.
     - `state` registers: latest state per dimension set.
     - `accumulator` registers: no carry-over needed.
  3. Write snapshots as opening rows of the next period, tagged as snapshots rather than postings.
  4. Export the closed period (revisions, movements, posting log, snapshots) to OLAP as Parquet/Iceberg.
  5. **Verify:** OLAP totals per register and dimension equal the snapshot (checksums).
  6. Detach and drop the operational partitions. Record the period as `archived` in the directory.
- **Reads become time-routed:**
  - `balance(T)` with T in the open window = snapshot at the last cutoff before T + movements in (cutoff, T]. Operational.
  - T before the operational window → OLAP (read-only, slower).
  - Document and history reads of archived periods → OLAP.
  - Movement scripts can only post into open periods, so `ctx.*` never needs OLAP.
- **Corrections to closed periods** are adjustment documents in the open period (accounting practice). **Reopening** is an explicit admin operation that re-hydrates a period from the archive. It is rare and audited.

### 4. Posting across cells (the rare path)

Keep the application-level protocol from design.md §6 and extend it Percolator-style:

- The posting record lives in the document's bucket. It lists **participants**: (register, bucket) pairs instead of `registers[]`.
- Movements are written to each participant cell tagged with `postingId`, invisible until commit. The commit point stays **one conditional write** of the posting status on its home cell.
- **Visibility across cells:**
  - Each cell keeps a local `posting_status` cache table.
  - A reader that meets a movement whose posting isn't known locally as committed resolves it against the home cell, then caches the result.
  - After commit, an async **finalize** step marks the posting committed on each participant cell, so normal reads never go remote.
  - Recovery finalizes or rolls back anything left unfinished.
- **Ordering:** a hybrid logical clock (HLC) timestamp assigned at commit replaces the per-app posting counter. Ordering only has to be strict within one dimension set, and that set lives on a single cell.

### 5. Locks: fine-grained, distributed, fenced

- **Lock service:** etcd leases. A lease grant yields a **fencing token** (etcd revision). This resolves open question #8.
- **Lock keys:**
  - `(tenant, app, register, partitionKey)` for movements;
  - `(tenant, app, docRef)` for documents;
  - `(tenant, period)` for closing.
  - Acquired in sorted order to avoid deadlocks.
- **Fencing:** the commit-point write is conditional on `status = pending AND fence >= token`. A holder that was paused (GC, network) after its lease expired cannot commit.
- **The script-runs-before-keys-are-known problem:** the engine only learns which keys a posting touches after the script runs. Use **optimistic concurrency with read-set validation**:
  1. Run the script without locks, recording every `ctx.balance/state/turnover` read with the version of each dimension set (its latest commit HLC).
  2. Lock the union of written and read keys, in sorted order.
  3. Re-check the versions. If any changed, release, re-run and retry with a bounded number of attempts.
  4. Write, then commit.

  Determinism of scripts (no clock, no randomness) makes the re-run safe.

### 6. Catalogs

- **Small** (the default): replicated to all of a tenant's cells. Each write fans out through the async apply path, with the revision as version. Reads are local and may lag slightly. `ctx.catalog` reads the latest version available locally, so for strict reads it checks the revision on the home bucket.
- **Large** (`sharded: true` in metadata): hash(id) to buckets. Lookup by id is single-cell. Search and pickers go to a **search index** (OpenSearch or Meilisearch, fed by CDC), not scatter-gather.
- **Uniqueness** (e.g. product code): a uniqueness-key record is a conditional create in the bucket of hash(code).
- Catalogs are never period-archived. Inactive or deleted items can be moved to an `archived` state later.

### 7. Cross-cell reads

| Read | Strategy |
|---|---|
| By id / by dimension set | Single cell |
| Register report over many dimensions | Scatter-gather; each cell aggregates locally, the router merges |
| Journals and lists sorted by date | Scatter-gather with k-way merge and keyset (cursor) pagination; arbitrary sorts or filters on big tenants → search index or OLAP |
| History before the open window | OLAP |

### 8. Document numbering

A **number allocator** in the control plane hands out ranges per `(tenant, type, period)` to routers. Numbering is gap-tolerant unless strict sequences are required (to be decided). Resolves open question #4.

## Alternatives considered

| Option | Pros | Cons |
|---|---|---|
| **A. Own federation over small Postgres cells** (this proposal) | Per-tenant isolation and placement control; cheap small DBs; time-partitioning fits naturally; reuses the Postgres adapter; domain-aware sharding keeps most postings on one cell | We own cross-node correctness, rebalancing, consistent backups. The biggest engineering risk in the project |
| **B. YugabyteDB / CockroachDB** for operational data + our own period archiving | Distributed transactions, rebalancing, HA for free; much less code | Less control over placement (tablespaces and geo-partitioning help); cost; one large cluster instead of many small DBs; generic transactions are slower than domain-aware single-cell postings |
| **C. Citus** (schema- or row-based sharding) + our period archiving | Postgres extension; tenant sharding built in; reference tables | Case B inside one tenant is weaker; cross-shard transactions use 2PC with coordinator limits; AGPL |

**Recommendation:** go with **A**, but stage it so the risky parts come last. Keep the `distributed` adapter's interface such that **B can be swapped in** if federation proves too costly: the conformance suite is the referee.

## Consequences

**Changes to the design, made before milestone 1, so they are cheap:**
- `tenant` in every key; `DocRef` and `MovementQuery` carry tenant.
- Register and document metadata get `shardBy`; catalog metadata gets `sharded`.
- Registers get **snapshots and totals**; balance = snapshot + delta.
- Period calendar and cutoff; closed-period checks in post and unpost.
- `Locker` gets lock keys, leases and **fencing tokens**; the per-app mutex becomes the in-memory implementation of fine-grained locks.
- The posting record lists participants `(register, bucket)` and carries a fence.
- Posting order uses an HLC timestamp instead of a per-app counter.
- The script context records the read set (keys + versions).
- Ids embed the bucket.

**New components:** directory, router (distributed adapter), lock service client, period manager, archiver + OLAP schema, number allocator, search index sync, bucket mover.

**Testing:**
- The conformance suite runs against the `distributed` adapter with N in-memory cells.
- A simulated network adds latency, partitions and node crashes (deterministic simulation, Jepsen-style).
- Crash-at-every-step tests extend to finalize, period close and bucket move.

**Harder after this:**
- Consistent backups across cells: use the HLC as a cut point.
- Schema evolution of archived data: Iceberg schema evolution; links to open question #3.
- Cross-tenant queries are intentionally unsupported.

## Implementation plan

Each phase ends with the conformance suite green and the design-reviewer agent run.

| Phase | Scope | Exit criteria |
|---|---|---|
| **0. Distribution-ready core** (merged into milestones 1–2) | Tenant keys, `shardBy`, periods + cutoff, snapshots + totals, HLC ordering, fenced fine-grained `Locker` (in-memory), OCC read-set validation, participants in the posting record, bucket-encoded ids | Single-node in-memory engine passes all posting and crash tests with the new model |
| **1. Postgres cell adapter** (replaces SQLite as first persistent adapter, or follows it) | Period-partitioned tables, totals, `posting_status`, conditional writes with fence | Conformance suite on one Postgres |
| **2. Period close + archive** | Period manager, snapshot computation, Parquet/Iceberg export, checksum verification, partition detach, time-routed reads, OLAP reads in ClickHouse | Close and reopen a period with zero diff between operational and OLAP totals; crash at every close step |
| **3. Federation** | Directory + epochs, router, scatter-gather + k-way merge, cross-cell posting with remote status resolution + finalize, etcd locks with fencing | Conformance + fault simulation on 3–5 cells; cross-cell post survives crash or partition at every step |
| **4. Large catalogs + search** | Sharded catalogs, replicated small catalogs, uniqueness records, CDC to search index | Picker search on a 10M-item catalog under target latency |
| **5. Elasticity + operations** | Bucket move (copy, catch-up, freeze, flip), rebalancer, HLC-consistent backup and restore, observability (per-cell metrics, posting traces) | Move a hot bucket under load with no lost or duplicated movements |

## Open points for the product owner

1. Period granularity: monthly by default? Is it per tenant, or can it differ per register?
2. Operational window: how many closed periods stay hot before archiving (e.g. current + 2)?
3. May a closed period be reopened (re-hydrate from the archive), or are corrections always adjustment documents?
4. Must document numbers be strictly gapless?
5. Is per-tenant data residency or region pinning needed? It affects placement.
6. Target scale for sizing phase 3: tenants, movements per day for the largest tenant, catalog size.
7. Build (A) vs buy (B): what is the team size and timeline for phase 3?
