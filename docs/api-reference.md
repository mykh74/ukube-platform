# REST API v2

All routes sit under:

```
/v2/apps/{app}
```

`{kind}` is `catalogs` or `documents` for data routes. For metadata routes it is one of `catalog`, `document`, `register`, `journal` or `form`.

> This is the outline from the design. The design does not specify request and response bodies, HTTP status codes, paging or query parameters beyond what is listed here.

## Metadata

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/metadata/{kind}/{name}` | Read a definition |
| `PUT` | `/metadata/{kind}/{name}` | Create or replace a definition |
| `DELETE` | `/metadata/{kind}/{name}` | Delete a definition |

## Catalogs and documents

| Method | Path | Purpose |
|---|---|---|
| `POST` | `/{kind}/{type}` | Create a record (revision 1) |
| `PUT` | `/{kind}/{type}/{id}` | Save. The body includes `expectedRevision`. |
| `GET` | `/{kind}/{type}/{id}` | Read the current (latest) revision |
| `GET` | `/{kind}/{type}` | List records (the latest revision of each) |
| `GET` | `/{kind}/{type}/{id}/history` | List all revisions in order |

A save on a posted document fails with `document_posted`. A save whose `expectedRevision` is out of date fails with `revision_conflict`.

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

Only movements from committed postings are returned.

## Journals

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/journals/{name}` | List the documents in the journal, with its shared columns |

## Errors

Every error uses the same body:

```json
{ "code": "...", "message": "...", "details": { ... } }
```

| Code | When |
|---|---|
| `revision_conflict` | `expectedRevision` is not the latest revision. Reload and retry. |
| `document_posted` | Trying to save a posted document. Unpost it first. |
| `post_failed` | Posting was rejected, for example by `ctx.fail` |
| `script_error` | The movement script threw an error or could not run |
| `validation_error` | Input or produced movements don't match the metadata |
| `forbidden` | Reserved for permissions, such as who may unpost. The API should support it from the start. |
