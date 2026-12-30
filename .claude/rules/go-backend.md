---
paths:
  - "backend/**/*.go"
---

# Go backend conventions

- Every exported operation takes `ctx context.Context` first. The app is resolved from the request into ctx for services only; store calls take an explicit `Scope`, never read from ctx (ADR 0003). Never use globals for app, config, or stores.
- Metadata is typed structs (`metadata.Document`, `metadata.Register`, …). `map[string]any` is allowed only for document `content` payloads and must be validated against metadata at the boundary.
- No `panic` outside `main` and truly impossible states. Return errors.
- Errors: wrap with `fmt.Errorf("...: %w", err)`. Domain errors are sentinel/typed values in one package (e.g. `ErrRevisionConflict`, `ErrDocumentPosted`, `ErrPostFailed`, `ErrScriptError`, `ErrValidation`, `ErrForbidden`, `ErrPeriodClosed`, `ErrAlreadyExists`) and map 1:1 to API codes `revision_conflict`, `document_posted`, `post_failed`, `script_error`, `validation_error`, `forbidden`, `period_closed`, `already_exists`.
- Packages under `internal/` depend downward: `api → posting/document/register → storage interfaces`. Adapters import interfaces, never the other way round. No adapter imports in core packages.
- Time: inject a clock (`func() time.Time`) for audit fields; never call `time.Now()` deep in logic. Business ordering never uses system time.
- IDs: UUIDv7 for catalogs, documents and postings, from an injected generator so tests are deterministic. Client-supplied ids go through a conditional create (`ErrAlreadyExists`).
- The app comes from context and is part of every store key (`DocRef{App, Type, ID}`). The tenant is a config constant: never in keys, records or `Scope`.
- Timestamps are UTC with microsecond precision.
- Tests: table-driven, `t.Parallel()` where safe, `-short` skips anything >1s. Use the in-memory adapter for unit tests of core logic. Run `-race` for `posting/` and `lock/`.
- Keep the stdlib + goja + `github.com/google/uuid` (UUIDv7, BSD) + one SQLite driver as dependencies unless the user agrees to more. Ask before adding a module.
- Prototype at `../metadata-repository` is reference only. Port ideas, not code with `map[string]any` or globals.
