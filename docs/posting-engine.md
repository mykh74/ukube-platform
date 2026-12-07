# Posting engine

Posting writes movements to one or more registers. Storage adapters are **not** required to support multi-record transactions, so the engine builds its own all-or-nothing guarantee from three pieces:

1. A **posting log**: one record per post or unpost attempt.
2. A **visibility rule**: register reads skip movements from postings that aren't committed.
3. **Crash recovery**: unfinished postings are always brought to a final state.

## Posting log

A posting record exists for every post or unpost attempt. It is internal and isn't shown to users. Users see the outcome in the [document history](document-lifecycle.md#revisions).

```
Posting { id, tenant, app, docRef, revision, op: post|unpost, status, registers[], reason, startedAt }
```

Every store call carries an explicit `Scope{Tenant, App}`; a posting never touches another app.

`registers[]` lists every register the posting touches, so cleanup knows where to delete movements.

### Status transitions

```
post succeeded:   pending ──► committed
post failed:      pending ──► failed ──► rolledBack
unpost:           committed ──► retiring ──► retired
```

| Status | Movements visible? | Final? |
|---|---|---|
| `pending` | No | No |
| `committed` | **Yes** | Yes, until the document is unposted |
| `failed` | No | No (cleanup pending) |
| `rolledBack` | No (deleted) | Yes |
| `retiring` | No | No (cleanup pending) |
| `retired` | No (deleted) | Yes |

## Visibility rule

> Register reads ignore movements from any posting whose status is `pending`, `failed` or `retiring`.

That set is small, because it only holds postings that are in flight or not yet cleaned up. `PostingLog.InvisibleIDs()` returns it.

As a result, **the status change on the posting record is the single commit point**. One atomic write to one record makes all of a posting's movements, across all registers, visible or invisible at once.

## Post

1. Take the [document lock](#locking-and-concurrency) and check that the state is `unposted` and the document date is not before the [lock date](document-lifecycle.md#lock-date). Otherwise the request fails with `period_closed`.
2. Load the latest revision and run the [movement script](movement-scripts.md). This produces movements **in memory** and writes nothing yet.
3. Validate the movements against register metadata: dimension, fact and type checks.
4. Create the posting record with status `pending`, listing the registers it will touch.
5. Write the movements to each register, tagged with `postingId`. They aren't visible yet.
6. **Commit point:** set the posting to `committed`. The movements are now visible.
7. Append a document revision with `event: posted` and `state: posted`.

**If step 2, 3, 4 or 5 fails:**

- Set the posting to `failed` with the reason. Delete the movements by `postingId` in every listed register, then set the posting to `rolledBack`.
- Append a revision with `event: post_failed` and the `reason`. The document stays `unposted`.

Failures in steps 2 and 3 happen before anything is written, so cleanup has nothing to delete there.

If the process stops between steps 6 and 7, the posting is committed but the `posted` revision is missing. [Crash recovery](#crash-recovery) adds it.

## Unpost

1. Take the document lock and check that the state is `posted` and the document date is not before the [lock date](document-lifecycle.md#lock-date). Otherwise the request fails with `period_closed`.
2. **Commit point:** set the document's active posting to `retiring`. Its movements become invisible immediately.
3. Append a revision with `event: unposted` and `state: unposted`.
4. Delete the movements by `postingId` and set the posting to `retired`.

Unpost never has to restore movements. After step 2 they are invisible whether or not the deletion has finished, and recovery completes any deletion that was left halfway.

## Locking and concurrency

| Lock | Scope | Purpose |
|---|---|---|
| **Document lock** | One document (keyed by `(tenant, app)`, so apps never contend) | Serializes save, post and unpost on the same document |
| **Posting lock** | One app (first version) | One posting at a time per app. Balance checks inside scripts, such as "stock must not go negative", are correct with no extra work. |

- Every lock is keyed by `(tenant, app)`, so two apps never contend.
- Finer-grained locks, per register and dimension key, come later if contention shows up.
- Locks sit behind a `Locker` interface. The first implementation is **in-process**, which assumes a single backend instance. A **storage-backed lease** implementation will allow several instances later.

## Crash recovery

At startup, and periodically, the engine reads `PostingLog.Unfinished()` and brings each posting to a final state:

| Found | Action |
|---|---|
| `pending` or `failed` | Delete its movements, set `rolledBack`, and append `post_failed` (reason: `"interrupted"`) if it's missing |
| `committed`, but the document has no `posted` revision for it | Append the `posted` revision |
| `retiring` | Append the `unposted` revision if it's missing, delete movements, set `retired` |

Every step is **idempotent**, so recovery can run any number of times, including concurrently with a previous run that was interrupted.

## Ordering and time

- Each movement carries a **`date`** (the business date) and a **`timestamp`**. `date` defaults to the document's fixed `date` attribute; a script may override it per movement. `timestamp` is the `at` of the posting's commit ([ADR 0003](adr/0003-repo-layout-isolation-document-date-metadata-version.md)).
- Movements are ordered for state and balance calculations by:
  1. `date`,
  2. posting sequence (a counter assigned per app **at commit**),
  3. line number.
- System times (posting `startedAt`, revision `at`) are kept for audit only. They don't affect calculations.

## Testing requirements

The posting engine must have tests for:

- a successful post,
- a script failure,
- a write failure part-way through,
- a crash at **every** step of post and unpost, followed by recovery.
