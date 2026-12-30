---
paths:
  - "backend/internal/storage/**"
---

# Storage adapter rules (design.md §5)

- Interfaces live in `internal/storage`. Adapters live in `internal/storage/<name>`. The shared suite is `internal/storage/conformance` and every adapter's test file calls it.
- An adapter may rely only on what it provides itself: atomic single-record write, conditional create, delete by key and by tag (`postingId`), filtered queries. **Never** make correctness depend on multi-record transactions, even if the backend has them.
- `AppendRevision` must reject if revision `expectedRevision+1` exists → `ErrRevisionConflict`.
- `PostingLog.Create` is a conditional create. `SetStatus` is one atomic write (it is the commit point).
- `DeleteMovements` is idempotent (deleting nothing is success).
- `PutTotal` is one atomic write of a total row, including `lastOp`. The engine maintains totals in Go; they must equal a rebuild from `QueryMovements`.
- An optional `Aggregator` may sum movements natively for speed but must return identical results; add a conformance test comparing both paths.
- The in-memory adapter is the reference implementation. If adapters disagree, memory is right unless design.md says otherwise.
- Changing an interface: update every adapter + the conformance suite in the same change, then run docs-sync for `docs/storage-adapters.md`.
- An adapter is done only when `go test ./internal/storage/...` passes for it.
