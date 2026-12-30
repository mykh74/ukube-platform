# Overview

## What the platform does

In most business software, every business object (customers, invoices, stock) needs its own code: tables, endpoints, pages. uKube removes that work. You describe the application **as metadata**, and generic machinery does the rest.

The platform has two modes, served by one backend and one frontend:

- **Configurator:** where an application is designed. You define catalogs, documents, registers, journals and forms, and write the movement scripts that say how a document affects registers.
- **Runtime:** where end users work. They create and edit records through forms that are rendered from the metadata, post documents, and view register balances.

```
   Configurator                      Runtime
 ┌──────────────┐  metadata   ┌──────────────────────┐
 │ catalogs     │ ──────────► │ generic forms         │
 │ documents    │             │ save / post / unpost  │
 │ registers    │             │ history, balances     │
 │ journals     │             └──────────┬───────────┘
 │ forms        │                        │
 │ scripts      │                        ▼
 └──────────────┘              ┌──────────────────────┐
                               │ Core + posting engine │
                               └──────────┬───────────┘
                                          │ interfaces
                       ┌──────────────────┼──────────────────┐
                       ▼                  ▼                  ▼
                   In-memory           SQLite         Postgres, JSON files…
```

## The four rules

Every part of the design follows from these four rules.

1. **Documents are flexible JSON-like structures. Registers are tabular.**
   A document such as an invoice has nested parts (header fields, line tables) and varies by type. A register is a flat table of movements that has to be summed and filtered quickly. The storage layer serves both shapes.

2. **Storage goes through adapters.**
   No database is hardcoded. Core code depends only on interfaces. Postgres, SQLite and plain JSON files are all adapter implementations. See [Storage adapters](storage-adapters.md).

3. **Saving and posting are separate operations.**
   *Saving* stores a new version of a document: one atomic write. *Posting* turns the document into register movements. A user can save a draft many times and post it only when it is ready. See [Document lifecycle](document-lifecycle.md).

4. **Posting is transactional at the application level, not in the database.**
   Posting either fully succeeds or leaves nothing visible except a recorded failure reason. The platform guarantees this itself, so it works on storage that has no multi-record transactions. See [Posting engine](posting-engine.md).

The MVP runs on a single node and uses only open-source software. A **tenant** is an organization with its own installation: its own database, configuration and API, optionally on its own domain. A tenant can run several apps, and all metadata and data are scoped by app. Each app is isolated from every other app in data and in transactions. See [ADR 0002](adr/0002-mvp-scope-tenancy-ids-numbering-period-lock.md) and [ADR 0003](adr/0003-repo-layout-isolation-document-date-metadata-version.md).

## Key design decisions

| Decision | Why |
|---|---|
| Every document change appends an immutable revision | A full audit trail, plus optimistic concurrency with no lost updates |
| Movements are the source of truth, and current totals are stored | Reading a balance is fast, and totals can always be rebuilt. Posting or unposting only adds or removes movements |
| A posted document is read-only. To correct it, unpost it, edit it, then post again | No hidden automatic reposting. Every change to registers is an explicit, recorded event |
| Movement scripts are JavaScript, run on the backend in a sandbox (goja) | Configurators can write logic without recompiling the platform, and scripts are deterministic and safe |
| One posting lock per app (first version) | Balance checks inside scripts, such as "stock must not go negative", are correct without extra work |
| One installation per tenant | Organizations are independent: their data, logic and configuration never mix, and keys and URLs stay simple |
| Every key and request carries the app, and every store call takes an explicit `Scope` | One tenant can run several isolated apps. This may be simplified later if one app is enough |
| Catalogs and documents use UUIDv7 ids, and documents also get a business number | Any node or source can generate ids. Users and auditors see the number, such as `GR-2026-000123` |
| One lock date per app blocks changes to old periods | It follows accounting practice: closed periods never reopen |
| Forms are metadata, rendered by one generic renderer | There is no hand-written page for each type |

## Tech stack (planned)

- **Backend:** Go, with goja for scripts.
- **Storage:** in-memory (tests and reference), then SQLite, then Postgres.
- **Frontend:** a single Next.js app with React, MUI core plus MUI X community editions only (DataGrid, date pickers), TanStack Query and Monaco.
- **Open source only** for the MVP. Scale-out (sharding, archiving) is post-MVP: see [ADR 0001](adr/0001-distributed-storage-and-period-archiving.md) (proposed).

Next: [Core concepts](concepts.md).
