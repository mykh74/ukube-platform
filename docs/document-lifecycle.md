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

| Field | Meaning |
|---|---|
| `app`, `type`, `id` | Which document this is |
| `revision` | A sequence number: 1, 2, 3… |
| `event` | What created this revision (see below) |
| `state` | The document state after this event |
| `content` | The document data: header attributes and table parts |
| `postingId` | The posting this event belongs to (for `posted` and `unposted`) |
| `reason` | Why posting failed (`post_failed` only) |
| `at`, `by` | When the revision was written, and by whom. Used for audit. |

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

## Optimistic concurrency

Each write names the revision it expects to follow (`expectedRevision`). The storage adapter creates revision N+1 **only if it does not exist yet**. This uses a *conditional create*; see [Storage adapters](storage-adapters.md#minimum-capabilities).

If two users both open revision 4 and both save, the first one creates revision 5. The second save fails with `revision_conflict` instead of silently overwriting the first. The second user reloads and tries again.

In addition, a per-document lock serializes save, post and unpost on the same document. See [Locking](posting-engine.md#locking-and-concurrency).
