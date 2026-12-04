# Platform Design

Status: draft, 2026-11-18. This document replaces the earlier docs: the 1C-inspired architecture doc, the posting engine deep dive, and the first vertical slice doc.

## 1. What we are building

A metadata-driven platform for business applications, inspired by 1C:Enterprise. You don't write code for each business object. A **configurator** describes the application as metadata: catalogs, documents, registers, journals, forms, and the scripts that generate movements. The **runtime** lets end users work with data through forms rendered from that metadata.

Four rules shape everything below:

1. **Documents are flexible JSON-like structures. Registers are tabular.** The storage layer serves both shapes.
2. **Storage goes through adapters.** No database is hardcoded. Postgres, SQLite, JSON files and others are adapter implementations.
3. **Saving and posting are separate operations.** Saving is a single atomic, versioned write of a document. Posting writes register movements.
4. **Posting is transactional at the application level, not in the database.** It either fully succeeds or leaves no visible trace except a recorded failure reason.

## 2. Core concepts

| Concept | Shape | Purpose |
|---|---|---|
| **App** | Container | One configured application. All metadata and data are scoped to an app. |
| **Catalog** | JSON-like record | Reference data: customers, products, warehouses. Saved and versioned. Never posted. |
| **Document** | JSON-like record | A business event: receipt, invoice, transfer. Saved and versioned. It can be **posted** to registers. |
| **Register** | Table | Rows of movements: dimensions, facts and auxiliaries, plus a timestamp. Its state is always derived from these movements. |
| **Movement** | Table row | One row written into a register by posting a document. It is tagged with the posting that created it. |
| **Movement script** | Code stored in document metadata | Turns a document revision into movements. Runs on the backend in a sandbox. |
| **Journal** | List definition | A list form that covers one or more document types and shows a shared set of columns. |
| **Form** | Layout metadata | Edit and list forms for catalogs, documents, journals and registers. Built in the configurator, rendered by the runtime. |

### 2.1 Attribute types
Attributes can be `integer`, `number`, `string`, `dateTime`, `boolean`, `reference` or `table`:
- `reference` points to a catalog or document and names the view columns that are copied for display.
- `table` is a nested list of rows with its own attributes. This is the "table part" of a document, such as invoice lines.

### 2.2 Register kinds
These are carried over from the current prototype.

| Kind | Value at time T | Typical use |
|---|---|---|
| `state` | The latest movement at or before T for each dimension set | Prices, statuses, assignments |
| `balance` | The sum of facts over all movements at or before T for each dimension set | Stock on hand, receivables |
| `accumulator` | The sum of facts within a period, grouped by `granularity` | Sales turnover, hours worked |

Each register defines:
- `dimensions`: the key, such as item and warehouse.
- `facts`: numeric values, such as quantity and amount.
- `auxiliaries`: descriptive values that are not aggregated.
- `granularity`: one of minute, hour, day, week, biweek, month, quarter, year or current.

## 3. Document lifecycle

```
              save                         (read-only)
             ┌─────┐
             ▼     │
  create ─► UNPOSTED ────── post ──────►  POSTED
             ▲  │                            │
             │  └─ post fails: stays         │
             │     UNPOSTED, reason recorded │
             └────────────── unpost ─────────┘
```

- **Save**: allowed only while the document is unposted. Each save is one atomic write and appends a new revision.
- **Post**: runs the movement script on the current revision, writes the movements and marks the document posted. If anything fails, all movements from this attempt are removed, the document stays unposted, and the failure reason is recorded in the document history.
- **Unpost**: an explicit operation. It removes the document's movements, returns the document to unposted, and is recorded in history. It will be restricted to certain user categories once permissions exist.
- **No automatic repost.** A posted document is read-only. To correct one, a user unposts it, edits and saves it, and posts it again. If that final post fails, the document stays unposted.

## 4. Document storage and history

Every change to a document **appends an immutable revision**. Nothing is overwritten.

```json
{
  "app": "store",
  "type": "GoodsReceipt",
  "id": "a3f1...",
  "revision": 7,
  "event": "saved | posted | post_failed | unposted",
  "state": "unposted | posted",
  "content": { "date": "2026-11-18T10:00:00Z", "warehouse": {...}, "lines": [...] },
  "postingId": "p-91c...",
  "reason": null,
  "at": "2026-11-18T10:02:13Z",
  "by": "user-id"
}
```

- **History** is the ordered list of revisions. It shows content changes (`saved`) and lifecycle events (`posted`, `post_failed` with a `reason`, `unposted`).
- **The current document** is the latest revision.
- **Optimistic concurrency.** A write must name the revision it expects to follow (`expectedRevision`). The adapter creates revision N+1 only if it doesn't exist yet, so concurrent saves can't silently overwrite each other.
- Catalogs use the same storage but have only `saved` events.

## 5. Storage adapters

The core code depends only on interfaces. Each backend implements them.

### 5.1 Minimum capabilities required from an adapter

Adapters are **not** required to support multi-record transactions. They must provide:

1. **Atomic single-record write**: a record is written completely or not at all.
2. **Conditional create**: insert only if the key is absent. This is used for revisions and the posting log.
3. **Delete by key and by tag**: for example, delete all movements with a given `postingId`.
4. **Filtered queries**: documents by type and fields; movements by register, dimension filters and time range.

Any document database, SQL database, key-value store or plain JSON files can satisfy these.

### 5.2 Interfaces (sketch)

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

- Balances, states and turnovers are computed in Go from `QueryMovements`, so every adapter supports them automatically.
- An adapter may also implement an optional `Aggregator` interface that does the calculation natively, such as with SQL `SUM`, for speed.
- One adapter can serve all stores, or each store can use a different adapter. This is chosen in `config/app.yaml`.

### 5.3 Planned adapters
1. **In-memory**: for tests, and the reference implementation.
2. **SQLite**: the first persistent adapter. Documents go in a JSON column and each register gets its own table.
3. **Postgres**, and others later.

A shared **conformance test suite** runs the same tests against every adapter: save, post, failed post, unpost, crash recovery and balance at time T. An adapter is done when it passes the suite.

## 6. Application-level posting transaction

### 6.1 Posting log
A posting record exists for every post or unpost attempt. It is internal plumbing and isn't shown to users. Users see the outcome in the document history.

```
Posting { id, app, docRef, revision, op: post|unpost, status, registers[], reason, startedAt }
status: pending → committed            (post succeeded)
        pending → failed → rolledBack  (post failed, cleanup done)
        committed → retiring → retired (unpost)
```

### 6.2 Visibility rule
Register reads ignore movements from any posting whose status is `pending`, `failed` or `retiring`. That set is small because it only holds postings that are in flight or not yet cleaned up. So **the status change on the posting record is the single commit point**: one atomic write makes all of a posting's movements visible or invisible at once.

### 6.3 Post
1. Take the document lock (section 6.5) and check that the state is `unposted`.
2. Load the latest revision and run the movement script. This produces movements in memory and writes nothing yet.
3. Validate the movements against register metadata: dimension, fact and type checks.
4. Create the posting record with status `pending`, listing the registers it will touch.
5. Write the movements to each register, tagged with `postingId`. They aren't visible yet.
6. **Commit point:** set the posting to `committed`. The movements are now visible.
7. Append a document revision with `event: posted` and `state: posted`.

If step 2, 3, 4 or 5 fails:
- Set the posting to `failed` with the reason. Delete the movements by `postingId` in every listed register, then set the posting to `rolledBack`.
- Append a revision with `event: post_failed` and the `reason`. The document stays `unposted`.

### 6.4 Unpost
1. Take the document lock and check that the state is `posted`.
2. **Commit point:** set the document's active posting to `retiring`. Its movements become invisible immediately.
3. Append a revision with `event: unposted` and `state: unposted`.
4. Delete the movements by `postingId` and set the posting to `retired`.

Unpost never needs to restore movements. After step 2 they're invisible whether or not deletion has finished, and recovery completes any deletion that was left halfway.

### 6.5 Locking and concurrency
- **Document lock:** save, post and unpost on the same document are serialized.
- **Posting lock:** in the first version, each app has one posting mutex. That makes balance checks inside scripts, such as "stock must not go negative", correct with no extra work. Finer-grained locks per register and dimension key come later, if contention shows up.
- Locks sit behind a `Locker` interface. The first implementation is in-process, which assumes a single backend instance. A storage-backed lease implementation will allow several instances later.

### 6.6 Crash recovery
At startup, and periodically, the engine reads `PostingLog.Unfinished()` and brings each one to a final state:

| Found | Action |
|---|---|
| `pending` or `failed` | Delete its movements, set `rolledBack`, append `post_failed` (reason: "interrupted") if it's missing |
| `committed` but the document has no `posted` revision for it | Append the `posted` revision |
| `retiring` | Append the `unposted` revision if it's missing, delete movements, set `retired` |

Every step is idempotent, so recovery can run any number of times.

### 6.7 Ordering and time
- Each movement has a **business timestamp**. By default this is the document's date attribute, and the metadata says which attribute that is. A script may override it per movement.
- The order for state and balance calculation is: business timestamp, then posting sequence (a counter assigned per app at commit), then line number.
- System times (`startedAt`, revision `at`) are kept for audit.

## 7. Movement scripts

- Stored in the document type's metadata, in the existing `processor` field, and edited in the configurator.
- Written in **JavaScript** and executed on the backend with **goja**, an embedded JS engine for Go. Scripts are never executed in the frontend.
- **Contract:**

```js
// doc: the document revision content, with references already resolved.
// ctx: read-only helpers.
function post(doc, ctx) {
  const rows = doc.lines.map((l, i) => ({
    register: "InventoryBalance",
    dimensions: { item: l.item, warehouse: doc.warehouse },
    facts: { quantity: l.quantity, amount: l.amount },
    line: i + 1,
  }));
  for (const r of rows) {
    const bal = ctx.balance("InventoryBalance", r.dimensions, doc.date);
    if (bal.quantity + r.facts.quantity < 0) ctx.fail(`Insufficient stock for ${r.dimensions.item}`);
  }
  return rows;
}
```

- **`ctx` provides:**
  - `ctx.balance`, `ctx.state` and `ctx.turnover`, which see only committed movements.
  - `ctx.catalog(type, id)`.
  - `ctx.fail(reason)`, which ends the posting with that reason.
- **Sandbox:**
  - No file, network or environment access.
  - A time limit and a memory limit.
  - No wall clock and no randomness, so the same revision always produces the same movements.
- Script errors, `ctx.fail` and validation errors all become the `reason` in the `post_failed` revision.

## 8. Configurator and runtime

These are one backend and one frontend, with two modes.

### 8.1 Configurator
- CRUD for apps, catalogs, documents, registers, journals and forms.
- A script editor (Monaco) for movement scripts, with a "dry run" that runs the script on a saved document and shows the movements it would produce without writing anything.
- **Form editor.** It builds form metadata:
  - **Edit forms:** a layout tree of groups, fields and table parts; field options (label, read-only, required, visibility); and commands (save, post, unpost).
  - **List forms:** columns, default sort, filters and commands. A list form can target a catalog, a document type, a journal, or a register (movements or balances).
- **Deploy** applies metadata changes to storage, for example creating register tables in the SQLite adapter. This is the job of the current `deployer`.

### 8.2 Runtime
- A **generic form renderer** draws any edit or list form from its metadata. There is no hand-written page per type.
- A type with no custom form gets a **default form** generated from its attributes.
- Document pages show the current state, the post and unpost commands, the history (revisions and failure reasons), and the movements of the active posting.

### 8.3 Frontend
- One Next.js app with two route groups: `/config/...` and `/run/...`.
- Stack: Next.js, React, MUI (including DataGrid and date pickers), TanStack Query, and Monaco.
- `fe-nextjs-config` is not continued. Its reference picker, DataGrid list and Monaco editor can be reused as starting points.

## 9. API outline

The routes all sit under `/v2/apps/{app}`.

| Area | Endpoint |
|---|---|
| Metadata | `GET/PUT/DELETE /metadata/{kind}/{name}` where kind is catalog, document, register, journal or form |
| Catalogs and documents | `POST /{kind}/{type}` creates · `PUT /{kind}/{type}/{id}` saves (body includes `expectedRevision`) · `GET /{kind}/{type}/{id}` · `GET /{kind}/{type}` lists |
| History | `GET /{kind}/{type}/{id}/history` |
| Posting | `POST /documents/{type}/{id}/post` · `POST /documents/{type}/{id}/unpost` · `POST /documents/{type}/{id}/dry-run` |
| Registers | `GET /registers/{name}/balance?at=` · `/state?at=` · `/turnover?from=&to=` · `/movements?...` |
| Journals | `GET /journals/{name}` |

The error body is `{ "code": "...", "message": "...", "details": { ... } }`, for example:
- `revision_conflict`
- `document_posted` (when trying to save a posted document)
- `post_failed`
- `script_error`
- `validation_error`

## 10. Build order

1. **Core and in-memory adapter.**
   - Metadata model with typed structs, replacing `map[string]any`.
   - Document store with revisions.
   - Register store and balance, state and turnover calculations.
   - The adapter conformance test suite.
2. **Posting engine.**
   - Posting log, post, unpost, visibility rule and crash recovery.
   - goja script runner with sandbox limits.
   - Tests for success, script failure, write failure part-way through, and crash at every step.
3. **SQLite adapter**, passing the conformance suite.
4. **REST API v2** for the endpoints in section 9.
5. **Frontend runtime:** generic edit and list renderer, default forms, post and unpost, history view.
6. **Frontend configurator:** metadata editors, script editor with dry run, form editor.
7. **Example app** to prove the slice: `Product` and `Warehouse` catalogs, a `GoodsReceipt` document, an `InventoryBalance` register, and a journal listing receipts.

## 11. Carried over from the current prototype

**Kept:**
- The domain vocabulary: catalog, event (renamed to document), register kinds, dimensions, facts, auxiliaries and granularity.
- Reference attributes with view columns, and table attributes.
- The idea of LLM-assisted data entry. It returns later as an optional feature, not a core dependency.

**Dropped:**
- The global `AppName` variable, which is replaced by request-scoped context.
- `map[string]any` metadata with panics.
- Split storage technologies.
- Movement calculation in the frontend.
- The hardcoded API key.

## 12. Open questions

1. Does the new implementation live in this repository (for example as a `v2` module) or in a new one?
2. Are catalogs posted or locked in any way, or are they only versioned?
3. What happens to existing movements when a register's metadata changes, for example when a dimension is added?
4. Document numbering: is there a per-type sequence, and is it reset per period?
5. Closed periods: are posting and unposting blocked before a cutoff date?
6. Accounting registers: should unposting write reversal movements instead of deleting them, to keep an audit trail?
7. Permissions: which user categories may unpost? This is deferred, but the API should already return `forbidden`.
8. When does the backend need to run as several instances? That decides when a distributed `Locker` is needed.
