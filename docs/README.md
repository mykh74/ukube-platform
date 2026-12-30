# uKube Platform Documentation

uKube is a metadata-driven platform for business applications, inspired by 1C:Enterprise. You describe an application as metadata (catalogs, documents, registers, journals, forms and movement scripts). The platform stores the data, posts documents to registers, and renders the user interface from that metadata.

> **Status:** these pages describe the **target design** from [design.md](design.md) (draft, 2026-11-18; updated 2026-12-27). The design has not been implemented yet. If a page here disagrees with `design.md`, `design.md` is correct; please fix the page.

## Where to start

| If you want to… | Read |
|---|---|
| Understand what the platform is and the rules behind it | [Overview](overview.md) |
| Learn the vocabulary: catalog, document, register, movement… | [Core concepts](concepts.md) |
| Know what happens when a user saves, posts or unposts | [Document lifecycle and history](document-lifecycle.md) |
| Write the script that turns a document into movements | [Movement scripts](movement-scripts.md) |
| Understand how posting stays consistent without DB transactions | [Posting engine](posting-engine.md) |
| Add a new database backend | [Storage adapters](storage-adapters.md) |
| Build forms, or work on the frontend | [Configurator and runtime](configurator-and-runtime.md) |
| Call the backend over HTTP | [REST API v2](api-reference.md) |
| See the build plan and unresolved decisions | [Roadmap and open questions](roadmap.md) |
| Follow one example from start to finish | [Walkthrough: goods receipt](walkthrough.md) |

## Decisions

- [ADR 0003](adr/0003-repo-layout-isolation-document-date-metadata-version.md) (accepted): repo layout, per-app isolation, document date and timestamp, metadata version.
- [ADR 0002](adr/0002-mvp-scope-tenancy-ids-numbering-period-lock.md) (accepted): MVP scope, tenancy, ids, numbering, period lock, stored totals.
- [ADR 0001](adr/0001-distributed-storage-and-period-archiving.md) (proposed, post-MVP): distributed storage and period archiving.

## Suggested reading order

1. [Overview](overview.md)
2. [Core concepts](concepts.md)
3. [Document lifecycle](document-lifecycle.md)
4. [Walkthrough](walkthrough.md)
5. Then the page for your role:
   - **App configurators:** [Movement scripts](movement-scripts.md), [Configurator and runtime](configurator-and-runtime.md).
   - **Backend engineers:** [Posting engine](posting-engine.md), [Storage adapters](storage-adapters.md), [API](api-reference.md).
   - **Frontend engineers:** [Configurator and runtime](configurator-and-runtime.md), [API](api-reference.md).
