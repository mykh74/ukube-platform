---
paths:
  - "frontend/**"
---

# Frontend rules (design.md §8)

- One Next.js app. Route groups: `/config/...` (configurator), `/run/...` (runtime). Stack: React, MUI (DataGrid, date pickers), TanStack Query, Monaco. MUI X **community editions only** (no Pro/Premium features). Open-source libraries only; ask before adding any.
- All server data goes through TanStack Query hooks in one API client module typed from the v2 API. No `fetch` in components.
- The runtime renders **only** from form metadata via the generic renderer. No hand-written page per catalog/document type. Types without a form use the generated default form.
- Never compute movements, balances, or posting outcomes in the browser. Show what the API returns (dry run included).
- Saves send `expectedRevision`. Handle `revision_conflict` by offering reload; `document_posted` by showing the read-only state.
- Document pages show: state, post/unpost commands, history with failure reasons, movements of the active posting.
- Reuse starting points from `../fe-nextjs-config` (reference picker, DataGrid list, Monaco editor); port into this app, don't import across repos.
- Verify UI changes in a browser with the `ui-verifier` agent (Playwright MCP) before calling them done.
