# Roadmap and open questions

## Build order

| # | Milestone | Scope | Done when |
|---|---|---|---|
| 1 | **Core and in-memory adapter** | Typed metadata structs (replacing `map[string]any`); document store with revisions; register store with stored totals, balance, state and turnover; adapter conformance suite | The in-memory adapter passes the conformance suite |
| 2 | **Posting engine** | Posting log, post, unpost, visibility rule, crash recovery; goja script runner with sandbox limits | Tests pass for success, script failure, write failure part-way through, and a crash at every step |
| 3 | **SQLite adapter** | First persistent backend | Passes the conformance suite |
| 4 | **REST API v2** | The endpoints in [API](api-reference.md) | |
| 5 | **Frontend runtime** | Generic edit and list renderer, default forms, post and unpost, history view | |
| 6 | **Frontend configurator** | Metadata editors, script editor with dry run, form editor | |
| 7 | **Example app** | `Product` and `Warehouse` catalogs, `GoodsReceipt` document, `InventoryBalance` register, receipts journal (see [Walkthrough](walkthrough.md)) | The full slice works end to end |

Milestones 1–7 are the **MVP**: a single node, the simplest logic, open-source software only. Scale-out is post-MVP.

## Decisions

| ADR | Status | Summary |
|---|---|---|
| [0001](adr/0001-distributed-storage-and-period-archiving.md) | Proposed (post-MVP) | Distributed target: sharding inside one tenant's installation, flexible catalog placement, period archiving, distributed posting |
| [0002](adr/0002-mvp-scope-tenancy-ids-numbering-period-lock.md) | Accepted | MVP scope, one installation per tenant, UUIDv7 ids, document numbering, period lock date, stored totals, open source only |
| [0003](adr/0003-repo-layout-isolation-document-date-metadata-version.md) | Accepted | Repo layout, per-app isolation with explicit Scope, fixed document `date` (also the movement timestamp) and internal `at` timestamp, metadata `version` |

## Carried over from the prototype

**Kept**
- The domain vocabulary: catalog, document (previously "event"), register kinds, dimensions, facts, auxiliaries, granularity.
- Reference attributes with view columns, and table attributes.
- LLM-assisted data entry. It returns later as an optional feature, not a core dependency.

**Dropped**
- The global `AppName` variable. It is replaced by request-scoped context.
- `map[string]any` metadata with panics.
- Split storage technologies.
- Movement calculation in the frontend.
- The hardcoded API key.

## Open questions

| # | Question | Affects |
|---|---|---|
| 1 | ~~Does the new implementation live in this repository (for example as a `v2` module) or in a new one?~~ Resolved by [ADR 0003](adr/0003-repo-layout-isolation-document-date-metadata-version.md): `backend/` and `frontend/` in this repository. | Repo layout |
| 2 | Are catalogs posted or locked in any way, or only versioned? | [Concepts](concepts.md) |
| 3 | What happens to existing movements when a register's metadata changes, for example when a dimension is added? | Deploy, adapters |
| 4 | ~~Document numbering: is there a per-type sequence, and is it reset per period?~~ Resolved by [ADR 0002](adr/0002-mvp-scope-tenancy-ids-numbering-period-lock.md): sequential per type, restarting every year, assigned on first save. | [Document lifecycle](document-lifecycle.md#document-numbers) |
| 5 | ~~Closed periods: are posting and unposting blocked before a cutoff date?~~ Resolved by [ADR 0002](adr/0002-mvp-scope-tenancy-ids-numbering-period-lock.md): a single forward-only lock date. | [Posting engine](posting-engine.md#post) |
| 6 | Accounting registers: should unposting write reversal movements instead of deleting them, to keep an audit trail? | Posting engine |
| 7 | Permissions: which user categories may unpost? Deferred, but the API should already return `forbidden`. | API, runtime |
| 8 | When does the backend need to run as several instances? That decides when a distributed `Locker` is needed. Post-MVP; see [ADR 0001](adr/0001-distributed-storage-and-period-archiving.md) (proposed). | Locking |
| 9 | Shared data spaces: who publishes them (a tenant or a platform commons), how subscribers reference and optionally copy records, and how access is granted. | Concepts, API |
| 10 | Configuration packages: the package format, versioning, importing parts of a configuration, and updating a modified configuration from a newer package. | Configurator |

When a question is answered, update [design.md](design.md) first, then the affected pages.
