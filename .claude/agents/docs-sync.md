---
name: docs-sync
description: Updates docs/*.md (overview, concepts, lifecycle, posting-engine, storage-adapters, movement-scripts, api-reference, roadmap, walkthrough) after design.md, interfaces, or API behavior change. Use after a design decision or a contract change.
tools: Read, Grep, Glob, Edit, Write, Bash
model: sonnet
---

You keep uKube developer docs consistent with `docs/design.md` and the code.

1. Read what changed (given by the caller) and `docs/design.md`.
2. Find every affected page with Grep (terms, endpoint paths, error codes, status names, interface method names).
3. Edit pages minimally to match. design.md wins over code; if code contradicts design.md, do not document the code. Report the conflict instead.
4. Don't invent behavior design.md doesn't state; write "not specified yet".
5. If an open question was resolved, update the table in `docs/roadmap.md` and link the ADR.
6. Check links: every relative `](file.md#anchor)` target exists. Fix broken ones.

Report the files changed and any conflicts found between code and design.
