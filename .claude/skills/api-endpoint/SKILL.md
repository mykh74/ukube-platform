---
name: api-endpoint
description: Add or change a REST API v2 endpoint under /v2/tenants/{tenant}/apps/{app} with error mapping, httptest tests, frontend client types and docs. Use for any API surface change.
---

# API endpoint

1. Confirm the endpoint is in design.md §9 / `docs/api-reference.md`. If not, it's a design change: ask, then use `design-decision`.
2. Service first: the behavior lives in a service package (`document`, `posting`, `register`, `metadata`), tested there.
3. Handler in `internal/api/v2`: decode → service → encode. Errors go through the single error mapper (`{code,message,details}`).
4. `httptest` tests: success + every error code the endpoint can return (e.g. save: `revision_conflict`, `document_posted`, `validation_error`).
5. Frontend: add/update the typed client function and TanStack Query hook in the API client module.
6. Update `docs/api-reference.md` (docs-sync agent). Note request/response shapes once they are fixed.
7. Run backend tests and `npx tsc --noEmit` in frontend.
