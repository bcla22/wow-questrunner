---
paths:
  - "docs/**"
  - "book.toml"
---

# Docs

- `docs/` is the player and developer guide and the documentation site (mdBook: `book.toml`,
  `docs/theme/`, `tools/book.py`). A new page needs a line in `docs/SUMMARY.md`.
- Links between pages are relative with `.md`; `make test` checks every link and anchor.
- `docs/settings-reference.md` is partly generated from `Core/Settings.lua` by `make docs`: edit
  the `def`, not the generated part.
- A change players can see updates its page (index: `docs/README.md`). An internal change updates
  the developer pages: `how-it-works.md`, `route-solver.md`, `quest-data.md`, `architecture.md`.
- `docs/releasing.md` links to `AGENTS.md#working-rules`: keep that heading.
