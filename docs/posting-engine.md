# Posting engine

Posting writes movements to one or more registers. Storage adapters are **not** required to support multi-record transactions, so the engine builds its own all-or-nothing guarantee from three pieces:

1. A **posting log**: one record per post or unpost attempt.
2. A **visibility rule**: register reads skip movements from postings that aren't committed.
3. **Crash recovery**: unfinished postings are always brought to a final state.

## Posting log

A posting record exists for every post or unpost attempt. It is internal and isn't shown to users. Users see the outcome in the [document history](document-lifecycle.md#revisions).

```
Posting { id, app, docRef, revision, op: post|unpost, status, registers[], reason, startedAt }
```

Every store call carries an explicit `Scope{App}`; a posting never touches another app.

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
7. Update the stored totals of the touched registers (see [Stored totals](#stored-totals)).
8. Append a document revision with `event: posted` and `state: posted`.

**If step 2, 3, 4 or 5 fails:**

- Set the posting to `failed` with the reason. Delete the movements by `postingId` in every listed register, then set the posting to `rolledBack`.
- Append a revision with `event: post_failed` and the `reason`. The document stays `unposted`.

Failures in steps 2 and 3 happen before anything is written, so cleanup has nothing to delete there.

If the process stops after step 6 and before step 8 is done, the posting is committed but the `posted` revision is missing. [Crash recovery](#crash-recovery) finishes the totals and adds it.

## Unpost

1. Take the document lock and check that the state is `posted` and the document date is not before the [lock date](document-lifecycle.md#lock-date). Otherwise the request fails with `period_closed`.
2. **Commit point:** set the document's active posting to `retiring`. Its movements become invisible immediately.
3. Update the stored totals of the touched registers.
4. Append a revision with `event: unposted` and `state: unposted`.
5. Delete the movements by `postingId` and set the posting to `retired`.

Unpost never has to restore movements. After step 2 they are invisible whether or not the deletion has finished, and recovery completes any deletion that was left halfway.

## Stored totals

Totals are stored so that reads don't sum all movements. Movements remain the source of truth, and totals can be rebuilt from them.

| Register kind | Stored total |
|---|---|
| `balance` | The current balance, one row per dimension set |
| `state` | The current state, one row per dimension set |
| `accumulator` | The turnover, one row per dimension set and granularity bucket |

**Update**, after the commit point and under the posting lock:

1. Group the posting's movements by total row.
2. For `balance` and `accumulator`, add the facts (subtract on unpost). For `state`, store the latest visible movement.
3. Write each row atomically, together with `lastOp`: the posting and operation that last changed it, such as `p-1/post`.

If the update is repeated after a crash, rows that already carry the same `lastOp` are skipped, so nothing is counted twice. The `posted` or `unposted` revision marks the update as complete.

**Reads:**

| Value | How it is calculated |
|---|---|
| Current balance or state | Read one row |
| Balance at T | Current balance minus the movements after T |
| State at T | The latest visible movement at or before T |
| Turnover for a period | Full buckets, plus the movements in partly covered buckets |

Reads wait while an update is running. If an unfinished posting is waiting for recovery, reads compute from movements instead.

For a worked example, see [ADR 0002 §7](adr/0002-mvp-scope-tenancy-ids-numbering-period-lock.md). Balance and state snapshots per granularity bucket are post-MVP.

## Locking and concurrency

| Lock | Scope | Purpose |
|---|---|---|
| **Document lock** | One document of one app | Serializes save, post and unpost on the same document |
| **Posting lock** | One app (first version) | One posting at a time per app. Balance checks inside scripts, such as "stock must not go negative", are correct with no extra work. |

- Every lock is keyed by app, so two apps never contend.
- The posting lock is held until the totals are updated and the revision is appended. Before starting, a post or unpost first finishes any unfinished posting of the app.
- Finer-grained locks, per register and dimension key, come later if contention shows up.
- Locks sit behind a `Locker` interface. The first implementation is **in-process**, which assumes a single backend instance. A **storage-backed lease** implementation will allow several instances later.

## Crash recovery

At startup, and periodically, the engine reads `PostingLog.Unfinished()` and brings each posting to a final state:

| Found | Action |
|---|---|
| `pending` or `failed` | Delete its movements, set `rolledBack`, and append `post_failed` (reason: `"interrupted"`) if it's missing |
| `committed`, but the document has no `posted` revision for it | Update the totals, then append the `posted` revision |
| `retiring` | If the `unposted` revision is missing, update the totals and append it. Then delete movements, set `retired` |

Every step is **idempotent**, so recovery can run any number of times, including concurrently with a previous run that was interrupted.

## Ordering and time

- Each movement carries one time, **`timestamp`**. It always equals the document's `date` (date and time, microsecond precision). The engine sets it, and a script can't override it ([ADR 0003](adr/0003-repo-layout-isolation-document-date-metadata-version.md)).
- Each movement also carries `documentId` and a copy of the document's type and number. It is identified by `documentId`, register and line. `postingId` is an internal tag for visibility and cleanup: after an unpost and a new post, it tells the old rows from the new ones.
- Movements are ordered for state and balance calculations by:
  1. `timestamp`,
  2. posting sequence (a counter assigned per app **at commit**),
  3. line number.
- System times (posting `startedAt`, revision `at`) are kept for audit only. They don't affect calculations.

## Testing requirements

The posting engine must have tests for:

- a successful post,
- a script failure,
- a write failure part-way through,
- a crash at **every** step of post and unpost, including between two total rows, followed by recovery,
- stored totals that equal the totals computed from movements after each of the cases above.
