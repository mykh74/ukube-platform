---
name: new-adapter
description: Add a new storage adapter (SQLite, Postgres, JSON files, …) implementing DocumentStore, RegisterStore, PostingLog and MetadataStore, wired into the conformance suite. Use when asked to add or finish a storage backend.
---

# New storage adapter

1. Read `docs/storage-adapters.md`, `.claude/rules/storage-adapters.md`, the interfaces in `backend/internal/storage/`, and the reference in `internal/storage/memory/`.
2. Map the four required capabilities to the backend (write the mapping as a comment at the top of `doc.go`):
   - atomic single-record write → ?
   - conditional create → ? (e.g. SQL `INSERT` with PK / `ON CONFLICT DO NOTHING` + rows-affected; files: `O_CREATE|O_EXCL` + rename)
   - delete by key and by tag → ? (index on `posting_id`)
   - filtered queries → ?
3. Create `internal/storage/<name>/` with a constructor taking config (no globals) and a test file that calls `conformance.Run` with a fresh store per test.
4. Run the suite first (expect failures), then implement until green. Don't use multi-record transactions for correctness.
5. Deploy hooks: if the backend needs schema per register (e.g. one table per register), implement it in the deploy step, not lazily on first write.
6. Optional: implement `Aggregator` and add the equivalence conformance test.
7. Register the adapter in config loading (`config/app.yaml` selection) and document it in `docs/storage-adapters.md` (docs-sync).
8. Run `design-reviewer`. Done = conformance suite green, with output shown.
