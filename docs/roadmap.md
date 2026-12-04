# Roadmap and open questions

## Build order

| # | Milestone | Scope | Done when |
|---|---|---|---|
| 1 | **Core and in-memory adapter** | Typed metadata structs (replacing `map[string]any`); document store with revisions; register store with balance, state and turnover; adapter conformance suite | The in-memory adapter passes the conformance suite |
| 2 | **Posting engine** | Posting log, post, unpost, visibility rule, crash recovery; goja script runner with sandbox limits | Tests pass for success, script failure, write failure part-way through, and a crash at every step |
| 3 | **SQLite adapter** | First persistent backend | Passes the conformance suite |
| 4 | **REST API v2** | The endpoints in [API](api-reference.md) | |
| 5 | **Frontend runtime** | Generic edit and list renderer, default forms, post and unpost, history view | |
| 6 | **Frontend configurator** | Metadata editors, script editor with dry run, form editor | |
| 7 | **Example app** | `Product` and `Warehouse` catalogs, `GoodsReceipt` document, `InventoryBalance` register, receipts journal (see [Walkthrough](walkthrough.md)) | The full slice works end to end |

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
| 1 | Does the new implementation live in this repository (for example as a `v2` module) or in a new one? | Repo layout |
| 2 | Are catalogs posted or locked in any way, or only versioned? | [Concepts](concepts.md) |
| 3 | What happens to existing movements when a register's metadata changes, for example when a dimension is added? | Deploy, adapters |
| 4 | Document numbering: is there a per-type sequence, and is it reset per period? | Document storage |
| 5 | Closed periods: are posting and unposting blocked before a cutoff date? | Posting engine |
| 6 | Accounting registers: should unposting write reversal movements instead of deleting them, to keep an audit trail? | Posting engine |
| 7 | Permissions: which user categories may unpost? Deferred, but the API should already return `forbidden`. | API, runtime |
| 8 | When does the backend need to run as several instances? That decides when a distributed `Locker` is needed. | Locking |

When a question is answered, update [design.md](design.md) first, then the affected pages.
