---
name: movement-script
description: Write or change a document type's movement script (processor field) and prove it with dry runs and a regression test. Use when authoring scripts for example apps or reproducing a post_failed reason.
---

# Movement script

1. Read `docs/movement-scripts.md`, the document type metadata and every register the script will write (dimensions, facts, kind).
2. Write `post(doc, ctx)`: pure, returns rows with `register`, `dimensions`, `facts`, `line`. Use `ctx.fail` with a user-actionable message for business rule violations.
3. Prepare fixtures: at least one document that should post, one that should fail via `ctx.fail`, and an edge case (empty table part, zero quantity, multiple warehouses).
4. Dry run each fixture (`POST .../documents/{type}/{id}/dry-run`, or the script runner directly in a Go test if the API isn't built yet). Compare movements to what you expect by hand.
5. Add a regression test: fixture → expected movements (golden), fixture → expected failure reason. Run it twice to confirm determinism.
6. Post for real on a test app and check `GET /registers/{name}/balance?at=` matches.
