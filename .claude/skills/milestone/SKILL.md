---
name: milestone
description: Drive one build-order milestone from docs/roadmap.md (1 core+memory, 2 posting engine, 3 SQLite, 4 API v2, 5 FE runtime, 6 FE configurator, 7 example app) from plan to verified done. Use when the user says "start/continue milestone N" or asks what to build next.
---

# Milestone workflow

Argument: milestone number (if missing, take the first not-done row in `docs/progress.md`).

1. **Load context.** Read the milestone row in `docs/roadmap.md`, the design.md sections it depends on, `docs/progress.md`, and the matching `.claude/rules/`. Check earlier milestones are done; if not, say so.
2. **Check blockers.** List open questions (design.md §12) that this milestone needs answered. Ask the user about any that block; record answers with the `design-decision` skill.
3. **Plan.** Break into tasks of ≤ ~1 hour, each with acceptance criteria and the tests that prove it. Present the plan and wait for approval. Add the task list under the milestone in `docs/progress.md`.
4. **Per task:** tests first (use `test-engineer` agent for engine/storage/script), implement, run the package tests, tick the task in `docs/progress.md`.
5. **Verify.** Run the full commands from CLAUDE.md. Backend milestones: `go test -race` on posting/lock and the conformance suite. Frontend milestones: `ui-verifier` agent.
6. **Review.** Run `design-reviewer` agent on backend changes. Fix blockers and majors.
7. **Docs.** Run `docs-sync` if contracts or behavior changed.
8. **Close.** Set the milestone row to `done` with a one-line note. Report: what was built, test results (actual output), open issues.

Never mark a task or milestone done with failing or skipped tests; mark it `blocked` with the reason.
