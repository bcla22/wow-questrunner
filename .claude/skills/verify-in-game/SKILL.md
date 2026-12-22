---
description: Writes the in-game test plan for the current change (make deploy, /reload, what to look at), since the WoW client can't run here. Use at the end of a Lua change, or when the user asks how to test it in game.
---

# Verify in game

The game can't run here: the mock tests show code paths run and the logic is right, not real API
behaviour, textures, layout or taint. Hand the user a short plan instead of claiming it works.

1. Look at what changed, committed or not: `git diff main...HEAD --stat`, `git status --short` and
   `git diff HEAD --stat`, then the diff of `QuestRunner/`.
2. Write the plan, in this order:
   - **Deploy:** `make deploy`, then `/reload` in game (or restart the client if the `.toc`
     changed: new files or SavedVariables need a restart).
   - **Set up:** the state needed to see the change (quests in the log, zone, a setting via
     `/qr set <key> <value>`, an experiment switched on).
   - **Check:** each thing to look at, tied to the files changed: tracker, map lines, minimap,
     arrow, alerts, auto turn-in, targeting, settings panel.
   - **Watch for:** Lua errors (BugSack, or `/console scriptErrors 1`), taint messages blaming
     QuestRunner, anything in combat (protected actions), and `/qr debug` output for routes.
3. Keep it to what this change touches. Don't list generic checks.
