---
description: Files a QuestRunner bug report or feature request as a GitHub issue from the repo's templates. Use only when the user asks to file, open or create an issue.
allowed-tools: Read, Bash(gh issue list *), Bash(gh issue view *)
---

# File an issue

Issues track bugs (`.github/ISSUE_TEMPLATE/bug_report.md`, label `bug`, title `bug: ...`) and new
features (`.github/ISSUE_TEMPLATE/feature_request.md`, label `enhancement`, title `feat: ...`).
They are plain Markdown templates, not issue forms.

1. Only file when the user asked for an issue. Wrong NPC positions, spawns or quest finishers come
   from Questie's data: tell the user they belong in Questie's issues instead.
2. Check for a duplicate: `gh issue list --search "<keywords>" --state all`.
3. Read the template. Keep every `##` heading, in order. Write `n/a` or `unknown` under one you
   can't fill. Drop the `<!-- -->` guidance comments.
4. Never invent versions, error text or `/qr debug` output: only use what the user gave or what
   the session showed.
5. Under "Suspected cause" (bug) or "Scope" (feature), name the files and functions found while
   looking into it (`Core/Route.lua`, `Route.Plan`), so a later session can pick it up.
6. Write the body to a file in the scratchpad. Show the user the title and body and wait for
   their OK.
7. Create it: `gh issue create --title "bug: ..." --label bug --body-file <file>` (or
   `--label enhancement` for a feature). Give the user the issue URL.
