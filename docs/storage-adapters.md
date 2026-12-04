# Storage adapters

Core code depends only on interfaces. Each storage backend implements them as an **adapter**. No database is hardcoded.

## Minimum capabilities

Adapters are **not** required to support multi-record transactions. The [posting engine](posting-engine.md) provides atomicity itself. An adapter must provide:

| # | Capability | Used for |
|---|---|---|
| 1 | **Atomic single-record write**: a record is written completely or not at all | Revisions, posting status changes (the commit point) |
| 2 | **Conditional create**: insert only if the key is absent | Revision N+1 (optimistic concurrency), posting log records |
| 3 | **Delete by key and by tag** | Deleting all movements with a given `postingId` |
| 4 | **Filtered queries** | Documents by type and fields; movements by register, dimension filters and time range |

Any document database, SQL database, key-value store or plain JSON files can satisfy these.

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
    WriteMovements(ctx context.Context, register string, postingID string, rows []Movement) error
    DeleteMovements(ctx context.Context, register string, postingID string) error
    QueryMovements(ctx context.Context, q MovementQuery) ([]Movement, error)
}

type PostingLog interface {
    Create(ctx context.Context, p Posting) error              // conditional create
    SetStatus(ctx context.Context, id string, s PostingStatus, reason string) error
    Unfinished(ctx context.Context) ([]Posting, error)        // for crash recovery
    InvisibleIDs(ctx context.Context) ([]string, error)       // postings whose movements must not be read
}

type MetadataStore interface { /* CRUD for app metadata, forms and scripts */ }
```

### Notes for implementers

- **`AppendRevision`** must fail if revision `expectedRevision + 1` already exists. That failure surfaces to the API as `revision_conflict`.
- **`List`** returns the *latest* revision of each matching document.
- **`DeleteMovements`** must be idempotent, because crash recovery may call it again.
- **`SetStatus`** is the commit point of a posting, so it must be a single atomic write.
- **`InvisibleIDs`** returns postings in `pending`, `failed` or `retiring`. Register reads exclude their movements. See [Visibility rule](posting-engine.md#visibility-rule).

## Aggregation

Balances, states and turnovers are computed **in Go** from `QueryMovements`, so every adapter supports them automatically.

An adapter may also implement an optional **`Aggregator`** interface that does the calculation natively (for example SQL `SUM`) for speed. The generic Go path stays the reference behavior.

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
- balance at time T.

**An adapter is done when it passes the suite.** To add a backend: implement the interfaces, wire it into the conformance suite, and make it pass. Optionally add an `Aggregator`.
