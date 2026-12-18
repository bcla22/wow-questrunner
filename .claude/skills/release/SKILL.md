---
description: Cut a QuestRunner release (version bump PR, publish to GitHub and CurseForge). Only when the user explicitly asks for a release.
disable-model-invocation: true
---

# Release

A `.toc` version change reaching `main` **is** a release. Never bump the version in a normal
change, and never run `make package` unless the user asked to cut a release locally.
Full details: `docs/releasing.md`.

## The usual way (GitHub)

1. Preview the notes: `make changelog`. Only `feat`, `fix`, `perf` and breaking changes are
   listed; check every line reads well for players and has a scope. Fix bad summaries before
   releasing if the user wants (they can only be edited on the GitHub Release afterwards).
2. Ask the user which bump: `patch`, `minor` or `major`. Then
   `gh workflow run release.yml -f bump=<choice>`. It opens a `release: vX.Y.Z` PR.
3. The user merges that PR. `.github/workflows/publish.yml` then runs the checks, builds the zip
   with `tools/package.py --current`, tags, creates the GitHub Release, uploads to CurseForge
   (`tools/curseforge.py`) and deploys the docs site.
4. If only the CurseForge upload fails, re-run the failed jobs of that run.

## Packaging rules

- The zip's single top-level entry is `QuestRunner/`. CurseForge rejects anything else, and never
  add scripts or executables (`.bat`, `.exe`, `.ps1`).
- `QuestRunner/NOTICE.md` must ship and list every bundled third-party file and its license.
- `make package-dry` previews a local build; `make package` bumps the version and rewrites the `.toc`.
