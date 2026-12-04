---
paths:
  - "docs/**"
---

# Docs rules

- `docs/design.md` is the source of truth. Developer pages (`docs/*.md`) explain it; they never introduce behavior design.md doesn't state. Where design.md is silent, say "not specified yet".
- Change order: decision → ADR in `docs/adr/NNNN-title.md` → design.md → affected pages → `docs/roadmap.md` open questions.
- Keep relative links and anchors valid. Mark examples that aren't fixed specs as illustrative.
- `docs/progress.md` is updated only by the `milestone` skill.
