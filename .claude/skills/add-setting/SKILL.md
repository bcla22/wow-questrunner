---
description: Checklist for adding or changing a QuestRunner setting or experiment (Core/Settings.lua def, docs, locales, tests). Use when a change adds, renames, moves or removes a setting.
---

# Add or change a setting

1. **Declare it** in `QuestRunner/Core/Settings.lua`:
   - a normal setting: `def({ key, type = "bool"|"choice"|"number", default, label, tip, parent? })`
     under the right `page(...)` and `section(...)`; a `parent` must be on the same page;
   - an opt-in feature: `experiment({ key, label, tip })` on the Experiments page.
   Planning reads it: add `replan = true` (`network = true` instead when `Flights.Network` does).
   Label and tip are plain English, say what the player gets, and are their own translation keys.
2. **Read it** with `S:Get(key)` (or `S:Experiment(key)`), and react to `SETTING_CHANGED`
   (`S:On(key)` / `S:Affects(changed, key)`) so it applies live without a reload. Remember `"*"`
   means everything may have changed.
3. **Regenerate**: `make docs` (rewrites `docs/settings-reference.md`) and `make locales`
   (rewrites `Locales/enUS.lua`). `make test` fails until both match.
4. **Docs**: update the player page that covers the feature (index: `docs/README.md`), and
   `docs/architecture.md` if it's an internal mechanism.
5. **Tests**: in `tests/test_addon.lua`, flip the setting and check the behaviour changes live.
6. Run `make test`. Tell the user what to check in game: the panel under Options > AddOns >
   QuestRunner, the greyed-out state under its parent, `/qr get <key>` and `/qr set <key> <value>`.
