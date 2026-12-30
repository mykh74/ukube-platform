# Document lifecycle and history

## States

A document is always in one of two states: **unposted** or **posted**.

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

## Operations

### Period lock
Create, save, post and unpost are rejected with `period_closed` when the document date is before the app's [lock date](#lock-date), or when a save would move the date to before it.

### Save
- Allowed **only while the document is unposted**. Saving a posted document returns `document_posted`.
- Each save is one atomic write that appends a new revision.
- The caller must send the revision number it expects to follow (`expectedRevision`). See [Concurrency](#optimistic-concurrency).

### Post
- Runs the document type's [movement script](movement-scripts.md) on the **current revision**, writes the movements it produces, and marks the document posted.
- If anything fails, every movement from this attempt is removed, the document stays unposted, and the **failure reason is recorded in the document history** as a `post_failed` revision.
- For the step-by-step algorithm, see [Posting engine → Post](posting-engine.md#post).

### Unpost
- An explicit operation. It removes the document's movements, returns the document to unposted, and is recorded in history.
- It will be restricted to certain user categories once permissions exist. The API should already be able to return `forbidden`.

### No automatic repost
A posted document is read-only. To correct one:

1. **Unpost** it.
2. **Edit and save** it, as many times as needed.
3. **Post** it again.

If that last post fails, the document stays unposted with the reason in its history. It is never left half-posted.

## Revisions

Every change to a document **appends an immutable revision**. Nothing is overwritten.

```json
{
  "app": "store",
  "type": "GoodsReceipt",
  "id": "0193a1f2-7c4e-7b2a-9d0e-5f6a7b8c9d01",
  "number": "GR-2026-000123",
  "revision": 7,
  "event": "saved | posted | post_failed | unposted",
  "state": "unposted | posted",
  "content": { "date": "2026-11-18T10:00:00.000000Z", "warehouse": {...}, "lines": [...] },
  "postingId": "p-91c...",
  "reason": null,
  "at": "2026-11-18T10:02:13.482615Z",
  "by": "user-id"
}
```

| Field | Meaning |
|---|---|
| `app`, `type`, `id` | Which document this is. The `id` is a UUIDv7. A client may supply it on create; if it exists, the request fails with `already_exists`. |
| `number` | The business number, assigned on first save, and again if the date moves to another year (see [Document numbers](#document-numbers)) |
| `revision` | A sequence number: 1, 2, 3… |
| `event` | What created this revision (see below) |
| `state` | The document state after this event |
| `content` | The document data: header attributes and table parts. It always has the required `date` attribute (the business date and time). |
| `postingId` | The posting this event belongs to (for `posted` and `unposted`) |
| `reason` | Why posting failed (`post_failed` only) |
| `at` | The internal timestamp: the server time of the event, UTC, microsecond precision. The backend sets it from an injectable clock; clients can't supply or edit it. |
| `by` | Who wrote the revision. Used for audit. |

### Events

| Event | Created by | `state` after |
|---|---|---|
| `saved` | Save | `unposted` |
| `posted` | Successful post | `posted` |
| `post_failed` | Failed post, with `reason` set | `unposted` |
| `unposted` | Unpost | `unposted` |

- **History** is the ordered list of revisions. It shows both content changes and lifecycle events.
- **The current document** is the latest revision.
- **Catalogs** use the same storage, but they only ever have `saved` events.

### Example history

| rev | event | state | notes |
|---|---|---|---|
| 1 | saved | unposted | Draft created |
| 2 | saved | unposted | Lines added |
| 3 | post_failed | unposted | reason: "Insufficient stock for Bolt" |
| 4 | saved | unposted | Quantity corrected |
| 5 | posted | posted | postingId p-1 |
| 6 | unposted | unposted | postingId p-1 |
| 7 | saved | unposted | Warehouse changed |
| 8 | posted | posted | postingId p-2 |

## Document numbers

- The business number is separate from the internal id. It is sequential per document type and restarts every year. It is formatted `{prefix}-{year}-{seq}`, with seq zero-padded to 6 digits. The prefix comes from the type's metadata.
- It is assigned on first save and never reused. Documents are never deleted.
- If a save moves the date to another year, the document gets the next number of that year. For example, `GR-2026-000123` re-dated to 2027 becomes `GR-2027-000004`. The old number stays in the earlier revisions. Only unposted documents can be saved, so no movements carry the old number.
- The year is the UTC year of the document's `date`.
- Allocation is the simplest auto-increment: read the highest number record for the type and year, conditional-create `max + 1`, and retry on conflict (bounded, then an error). Gaps are allowed: a number reserved by a failed write is not reused. Gapless numbering is post-MVP ([ADR 0003](adr/0003-repo-layout-isolation-document-date-metadata-version.md)).
- Imported documents may keep an external number: a free-form non-empty string, unique within its type and year (`already_exists` otherwise). It is reserved as a number record and doesn't advance the counter. It is kept when the date moves to another year, but must be unique there too.
- Number series per organization, an "assign on post" option and non-calendar fiscal years are not specified yet (post-MVP).

## Lock date

- There is one lock date per app. Documents dated before it cannot change. Corrections are adjusting documents in an open period.
- It starts empty (nothing locked). It only moves forward, so closed periods never reopen. Every change is appended to a history as `{ lockDate, at, by }`; the current lock date is the latest entry. Until authentication exists, `by` comes from the `X-User` header, or `"system"`.
- The day of a document date is compared in UTC.
- Recommended practice, not enforced: set it to the start of a year that will certainly never reopen, such as 1 January of the previous year.
- Catalogs are not period-locked.
- It is set through `PUT /settings/lock-date`. See [REST API](api-reference.md#settings).

## Optimistic concurrency

Each write names the revision it expects to follow (`expectedRevision`). The storage adapter creates revision N+1 **only if it does not exist yet**. This uses a *conditional create*; see [Storage adapters](storage-adapters.md#minimum-capabilities).

If two users both open revision 4 and both save, the first one creates revision 5. The second save fails with `revision_conflict` instead of silently overwriting the first. The second user reloads and tries again.

In addition, a per-document lock serializes save, post and unpost on the same document. See [Locking](posting-engine.md#locking-and-concurrency).
