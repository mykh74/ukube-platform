---
paths:
  - "backend/internal/api/**"
---

# REST API v2 rules (design.md §9)

- All routes under `/v2/apps/{app}`. Never put the tenant in a path. Resolve the app into request context in one middleware; handlers never parse it themselves.
- Error body is always `{ "code", "message", "details" }`. Codes: `revision_conflict`, `document_posted`, `post_failed`, `script_error`, `validation_error`, `forbidden`, `period_closed`, `already_exists`, plus generic `not_found`/`bad_request`/`internal`. One function maps domain errors → code + HTTP status; don't map inline.
- Save requires `expectedRevision` in the body; missing → `validation_error`.
- Handlers are thin: decode → call service → encode. No business logic, no storage calls.
- Register endpoints return committed movements only (they go through the register service which applies the visibility rule).
- Every endpoint has an `httptest` test covering success and each error code it can return.
- New or changed endpoint → update `docs/api-reference.md` (docs-sync agent). Use the `api-endpoint` skill.
