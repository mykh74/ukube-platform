# Storage adapters

Core code depends only on interfaces. Each storage backend implements them as an **adapter**. No database is hardcoded.

## Minimum capabilities

Adapters are **not** required to support multi-record transactions. The [posting engine](posting-engine.md) provides atomicity itself. An adapter must provide:

| # | Capability | Used for |
|---|---|---|
| 1 | **Atomic single-record write**: a record is written completely or not at all | Revisions, posting status changes (the commit point), stored totals |
| 2 | **Conditional create**: insert only if the key is absent | Revision N+1 (optimistic concurrency), posting log records, number records |
| 3 | **Delete by key and by tag** | Deleting all movements with a given `postingId` |
| 4 | **Filtered queries** | Documents by type and fields; movements by register, dimension filters and time range |

Any document database, SQL database, key-value store or plain JSON files can satisfy these.

Each tenant has its own stores, so no key contains the tenant. Every store key starts with `app` ([ADR 0002](adr/0002-mvp-scope-tenancy-ids-numbering-period-lock.md) §3). **Every store call takes an explicit `Scope{App}`**, inside its ref or query (`DocRef`, `DocQuery`, `MovementQuery`) or as a parameter. Adapters never read the scope from `context.Context`; `ctx` carries it only from the HTTP layer to the services ([ADR 0003](adr/0003-repo-layout-isolation-document-date-metadata-version.md)). Each app is isolated from every other app.

Document numbers are allocated with the same conditional create: read the highest number record for the type and year, create `max + 1`, and retry on conflict. No new adapter capability is needed.

## Interfaces

These are a sketch from the design and may change.

```go
type DocumentStore interface {
    AppendRevision(ctx context.Context, rev Revision, expectedRevision int) error // conditional create
    Latest(ctx context.Context, ref DocRef) (Revision, error)
    Revision(ctx context.Context, ref DocRef, n int) (Revision, error)
    History(ctx context.Context, ref DocRef) ([]Revision, error)
    List(ctx context.Context, q DocQuery) ([]Revision, error) // latest revisions
}

type RegisterStore interface {
    WriteMovements(ctx context.Context, sc Scope, register string, postingID string, rows []Movement) error
    DeleteMovements(ctx context.Context, sc Scope, register string, postingID string) error
    QueryMovements(ctx context.Context, q MovementQuery) ([]Movement, error) // q carries the scope
    PutTotal(ctx context.Context, sc Scope, register string, t Total) error  // atomic write of one total row
    QueryTotals(ctx context.Context, q TotalQuery) ([]Total, error)          // q carries the scope
}

type PostingLog interface {
    Create(ctx context.Context, p Posting) error              // conditional create; p carries the scope
    SetStatus(ctx context.Context, sc Scope, id string, s PostingStatus, reason string) error
    Unfinished(ctx context.Context, sc Scope) ([]Posting, error)  // for crash recovery
    InvisibleIDs(ctx context.Context, sc Scope) ([]string, error) // postings whose movements must not be read
}

type MetadataStore interface { /* CRUD for app metadata, forms and scripts, per Scope; versioned (see Configurator and runtime) */ }
```

### Notes for implementers

- **`AppendRevision`** must fail if revision `expectedRevision + 1` already exists. That failure surfaces to the API as `revision_conflict`.
- **`List`** returns the *latest* revision of each matching document.
- **`DeleteMovements`** must be idempotent, because crash recovery may call it again.
- **`PutTotal`** creates or replaces one total row, including its `lastOp`, in a single atomic write.
- **Timestamps** must keep microseconds.
- **`SetStatus`** is the commit point of a posting, so it must be a single atomic write.
- **`InvisibleIDs`** returns postings in `pending`, `failed` or `retiring`. Register reads exclude their movements. See [Visibility rule](posting-engine.md#visibility-rule).

## Aggregation

The engine maintains the [stored totals](posting-engine.md#stored-totals) **in Go**, using `PutTotal` and `QueryTotals`, so every adapter supports them automatically. They can be rebuilt from `QueryMovements`.

An adapter may also implement an optional **`Aggregator`** interface that sums movements natively (for example SQL `SUM`) for speed. The generic Go path stays the reference behavior.

## Choosing adapters

One adapter can serve all stores, or each store (documents, registers, posting log, metadata) can use a different adapter. This is set in `config/app.yaml`. The file's schema has not been defined yet.

## Planned adapters

| Order | Adapter | Notes |
|---|---|---|
| 1 | **In-memory** | For tests, and the reference implementation |
| 2 | **SQLite** | First persistent adapter. Documents go in a JSON column; each register gets its own table, created at deploy time. |
| 3 | **Postgres**, then others | Later |

## Conformance test suite

A shared suite runs the same tests against every adapter:

- save,
- post,
- failed post,
- unpost,
- crash recovery,
- balance at time T,
- stored totals equal to totals computed from movements.

**An adapter is done when it passes the suite.** To add a backend: implement the interfaces, wire it into the conformance suite, and make it pass. Optionally add an `Aggregator`.
