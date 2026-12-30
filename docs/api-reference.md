# REST API v2

All routes sit under:

```
/v2/apps/{app}
```

`{app}` is a slug matching `^[a-z0-9][a-z0-9-]{0,62}$`. Each tenant has its own installation, which may run on its own domain (for example `https://acme.com/v2/apps/store/...`), so the tenant is never part of the path. `v2` separates this API from the prototype's `/v1`.

Until authentication exists, the acting user comes from the `X-User` header (default `"system"`).

`{kind}` is `catalogs` or `documents` for data routes. For metadata routes it is one of `catalog`, `document`, `register`, `journal` or `form`.

> This is the outline from the design. The design does not specify request and response bodies, HTTP status codes, paging or query parameters beyond what is listed here.

## Metadata

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/metadata/{kind}/{name}` | Read a definition |
| `PUT` | `/metadata/{kind}/{name}` | Create or replace a definition. The body includes `expectedVersion` (absent on create). |
| `DELETE` | `/metadata/{kind}/{name}` | Delete a definition |

Each definition has a `version`: the server's Unix time in milliseconds at save, strictly increasing per definition. A save whose `expectedVersion` doesn't match fails with `revision_conflict`. The MVP keeps only the latest version.

## Catalogs and documents

| Method | Path | Purpose |
|---|---|---|
| `POST` | `/{kind}/{type}` | Create a record (revision 1). The body may include a client-supplied `id` (a UUIDv7). |
| `PUT` | `/{kind}/{type}/{id}` | Save. The body includes `expectedRevision`. |
| `GET` | `/{kind}/{type}/{id}` | Read the current (latest) revision |
| `GET` | `/{kind}/{type}` | List records (the latest revision of each) |
| `GET` | `/{kind}/{type}/{id}/history` | List all revisions in order |

A save on a posted document fails with `document_posted`. A save whose `expectedRevision` is out of date fails with `revision_conflict`. A create with an `id` that already exists fails with `already_exists`. Create, save, post and unpost on a document dated before the lock date fail with `period_closed`.

## Posting

| Method | Path | Purpose |
|---|---|---|
| `POST` | `/documents/{type}/{id}/post` | Post the current revision |
| `POST` | `/documents/{type}/{id}/unpost` | Unpost |
| `POST` | `/documents/{type}/{id}/dry-run` | Run the movement script and return movements without writing anything |

See [Document lifecycle](document-lifecycle.md) and [Posting engine](posting-engine.md).

## Registers

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/registers/{name}/balance?at=` | Balance at a time (`balance` registers) |
| `GET` | `/registers/{name}/state?at=` | State at a time (`state` registers) |
| `GET` | `/registers/{name}/turnover?from=&to=` | Turnover over a period (`accumulator` registers) |
| `GET` | `/registers/{name}/movements?...` | Raw movements, filtered |

Only committed postings are included. See [Stored totals](posting-engine.md#stored-totals) for how the values are calculated.

## Journals

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/journals/{name}` | List the documents in the journal, with its shared columns |

## Settings

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/settings/lock-date` | Read the app's lock date |
| `PUT` | `/settings/lock-date` | Set the lock date. It only moves forward. Each change is recorded as `{ lockDate, at, by }`, with `by` from `X-User`. |

The request and response bodies are not specified yet.

## Errors

Every error uses the same body:

```json
{ "code": "...", "message": "...", "details": { ... } }
```

| Code | When |
|---|---|
| `revision_conflict` | `expectedRevision` is not the latest revision, or a metadata `expectedVersion` doesn't match. Reload and retry. |
| `document_posted` | Trying to save a posted document. Unpost it first. |
| `post_failed` | Posting was rejected, for example by `ctx.fail` |
| `script_error` | The movement script threw an error or could not run |
| `validation_error` | Input or produced movements don't match the metadata |
| `period_closed` | The document date is before the lock date |
| `already_exists` | Create with an `id` that already exists |
| `forbidden` | Reserved for permissions, such as who may unpost. The API should support it from the start. |
