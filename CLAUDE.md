# uKube Platform

Metadata-driven business application platform (1C:Enterprise-inspired). Go backend, Next.js frontend, pluggable storage adapters.

**Source of truth:** [docs/design.md](docs/design.md). Developer docs: [docs/README.md](docs/README.md). Progress: [docs/progress.md](docs/progress.md).
If code and design.md disagree, stop and ask; don't silently pick one. Record decisions with the `design-decision` skill.

## Repository layout (decided by ADR 0003)

```
backend/                     Go module
  cmd/ukube/                 server binary
  internal/metadata/         typed metadata model (no map[string]any)
  internal/document/         document service: save, revisions, history
  internal/register/         state / balance / accumulator calculation
  internal/posting/          posting log, post, unpost, visibility, recovery
  internal/script/           goja runner + sandbox
  internal/lock/             Locker interface + in-process impl
  internal/storage/          store interfaces (DocumentStore, RegisterStore, PostingLog, MetadataStore)
  internal/storage/memory/   reference adapter
  internal/storage/sqlite/   first persistent adapter
  internal/storage/conformance/  shared adapter test suite
  internal/api/v2/           REST handlers under /v2/apps/{app}
frontend/                    Next.js: /config/... and /run/...
examples/store/              example app (Product, Warehouse, GoodsReceipt, InventoryBalance)
docs/                        design + developer docs + ADRs (docs/adr/)
```

Prototype code (read-only reference, never import): `../metadata-repository` (Go backend, `deployer`), `../fe-nextjs-config` (reference picker, DataGrid list, Monaco editor to reuse).

## Commands

```bash
cd backend && go build ./... && go vet ./...
cd backend && go test ./...                      # all tests
cd backend && go test -short ./...               # fast loop (Stop hook runs this)
cd backend && go test ./internal/storage/...     # conformance suite across adapters
cd backend && go test -race ./internal/posting/...
cd frontend && npm run lint && npx tsc --noEmit && npm test
```

## Non-negotiable invariants

1. Saving appends an immutable revision; nothing is overwritten. Writes carry `expectedRevision` (conditional create).
2. A posted document is read-only. No automatic repost.
3. Posting atomicity comes from the posting log, NOT from DB transactions. The posting status write is the single commit point.
4. Register reads exclude movements of postings in `pending`, `failed`, `retiring`. Totals are stored, updated after the commit point, and always rebuildable from movements.
5. Every recovery step is idempotent. Every post/unpost step has a crash test.
6. Core depends only on storage interfaces. Adapters may only assume: atomic single-record write, conditional create, delete by key/tag, filtered queries.
7. Movement scripts run only on the backend, in goja: no I/O, no clock, no randomness, time + memory limits. Never compute movements in the frontend.
8. App is request-scoped context. No globals (the prototype's `AppName` is banned). No panics for control flow.
9. No secrets in code. Config via env/files excluded from git.
10. One installation per tenant: the tenant is a config constant, never in keys, records, `Scope` or URLs. Every key starts with `app` (an experiment; may be dropped if one app per tenant is enough, ADR 0002). Catalog, document and posting ids are UUIDv7.
11. Documents dated before the app's lock date can't be created, saved, posted or unposted (`period_closed`). The lock date only moves forward.
12. MVP = single node, simplest logic (ADR 0002). Don't build ADR 0001 (distributed) features unless asked.
13. Open source only: no paid products or paid tiers (MUI X community editions only).

## MCP servers (.mcp.json)

- `gopls`: Go symbols, references, diagnostics, package API for `backend/` (needs gopls ≥ v0.20). Prefer it over grep for "who calls/implements X" (e.g. all `DocumentStore` implementations).
- `next-devtools`: live Next.js dev-server errors, routes, and Next docs for `frontend/`.
- `playwright`: browser verification (used by `ui-verifier`).
- `context7`: current library docs (goja, Next.js, SQLite drivers, …).

## Workflow

- Work milestone by milestone (docs/roadmap.md build order). Use the `milestone` skill.
- Non-trivial change → plan first, tests first for engine/storage/script code.
- After changes to `posting/`, `storage/`, `script/`, `lock/`: run the `design-reviewer` agent before calling it done.
- Behavior or API changed → run the `docs-sync` agent.
- Blocked by an open question (docs/roadmap.md) → ask the user, then `design-decision` skill. Don't guess.
- Path-specific conventions live in `.claude/rules/`.
