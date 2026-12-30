# Configurator and runtime

One backend and one frontend serve two modes: the **configurator**, where an app is designed, and the **runtime**, where end users work in it.

## Configurator

### Metadata editors
Create, read, update and delete apps, catalogs, documents, registers, journals and forms.

### Script editor
- A Monaco editor for [movement scripts](movement-scripts.md).
- A **dry run** that runs the script on a saved document and shows the movements it would produce, without writing anything.

### Form editor

The form editor builds **form metadata**. There are two kinds of form.

**Edit forms**
- A layout tree of **groups**, **fields** and **table parts**.
- Field options: label, read-only, required, visibility.
- Commands: save, post, unpost.

**List forms**
- Columns, default sort, filters and commands.
- A list form can target:
  - a catalog,
  - a document type,
  - a journal (several document types with shared columns),
  - a register (its movements or its balances).

### Metadata versions
Each definition has a `version`: the server's Unix time in milliseconds at save, strictly increasing per definition. A save carries `expectedVersion`; a mismatch fails with `revision_conflict`. The MVP keeps only the latest version ([ADR 0003](adr/0003-repo-layout-isolation-document-date-metadata-version.md)).

### Deploy
Deploy applies metadata changes to storage. For example, it creates register tables in the SQLite adapter. This is the job of the existing `deployer`.

What happens to existing movements when register metadata changes (for example, a new dimension) is still open. See [Open questions](roadmap.md#open-questions).

## Runtime

- A **generic form renderer** draws any edit or list form from its metadata. There is no hand-written page per type.
- A type with no custom form gets a **default form** generated from its attributes.
- **Document pages** show:
  - the current state (posted or unposted),
  - the post and unpost commands,
  - the history, with revisions and failure reasons,
  - the movements of the active posting.

## Frontend

| | |
|---|---|
| App | One Next.js app |
| Routes | `/config/...` for the configurator, `/run/...` for the runtime |
| Stack | Next.js, React, MUI (including DataGrid and date pickers), TanStack Query, Monaco |
| Data access | [REST API v2](api-reference.md) |

`fe-nextjs-config` is **not** continued. Its reference picker, DataGrid list and Monaco editor can be reused as starting points.
