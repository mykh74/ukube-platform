---
paths:
  - "backend/internal/script/**"
  - "examples/**/*.js"
---

# Movement script runtime rules (design.md §7)

Runner (`internal/script`, goja):
- Entry point `post(doc, ctx)` returns an array of movements `{register, dimensions, facts, line, ...}`.
- `ctx` exposes only: `balance`, `state`, `turnover` (committed movements only), `catalog(type, id)`, `fail(reason)`. All read-only.
- Sandbox: no `require`, file, network, env, timers. Remove or freeze `Date` (no wall clock) and `Math.random`. Enforce a time limit (`vm.Interrupt` from a timer) and a memory/allocation limit. Each run gets a fresh runtime.
- Map errors: JS exception/syntax → `ErrScriptError`; `ctx.fail` → `ErrPostFailed` with the given reason; invalid rows → `ErrValidation`. The message becomes the `post_failed` revision reason, so it must be user-readable.
- Same revision + same committed data ⇒ same output. Tests must assert determinism.
- Required tests: happy path, `ctx.fail`, thrown error, syntax error, infinite loop hits time limit, huge allocation hits memory limit, `Date`/`Math.random` unavailable, no `require`.

Scripts (examples/*):
- Pure functions of `doc` and `ctx`. Set `line` on every row. Failure messages name the item/warehouse the user must fix.
- Verify with dry run before posting (`movement-script` skill).
