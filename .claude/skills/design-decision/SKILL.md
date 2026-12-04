---
name: design-decision
description: Record an architecture decision or answer to an open question in design.md §12 as an ADR, then update design.md and the docs. Use when the user decides something that changes or extends the design.
---

# Design decision

1. Restate the decision and confirm it with the user if there's any ambiguity. Claude never decides an open question alone.
2. Copy `docs/adr/0000-template.md` to the next number `docs/adr/NNNN-short-title.md`. Fill context, decision, consequences. Status `accepted`.
3. Update `docs/design.md`: the affected section, and remove or annotate the question in §12 with "Resolved by ADR NNNN".
4. Run the `docs-sync` agent with the ADR path.
5. List code and tests that must change, and add them as tasks to the current milestone in `docs/progress.md`.
