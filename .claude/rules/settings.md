---
paths:
  - "QuestRunner/Core/Settings.lua"
  - "QuestRunner/UI/SettingsPanel.lua"
---

# Settings

- Every optional feature has a `def({...})` entry: key, type `bool|choice|number`, default,
  label, tip, and optionally `parent`. It sits under a `page(...)` and `section(...)`.
- `replan = true` on an entry makes a change plan again, `network = true` rebuild the travel
  network first. `make test` fails when planning reads a setting that lacks its flag.
- Pages are grouped by what the player is doing (route planning, tracker, map and minimap,
  guidance, alerts, auto turn-in), not by module.
- A `parent` setting is indented under that switch, greyed out while it is off, and must be on
  the same page.
- The settings panel and `/qr set|get|config` are generated from the entries, so a new setting
  needs only a `def`. Its text is plain English and is its own translation key.
- Read values with `S:Get(key)` / `S:On(key)`, and react to `SETTING_CHANGED` so changes apply
  live without a reload.
- An opt-in feature is an `experiment({ key, label, tip })` on the Experiments page, read only with
  `S:Experiment(key)` and reacted to with `S:Affects(changed, key)`. Graduating keeps the key and
  moves the `def` to its real page. See `docs/architecture.md#experiments`.
- After any change here run `make docs` and `make locales`: `make test` fails until
  `docs/settings-reference.md` and `Locales/enUS.lua` match. The `add-setting` skill has the full
  checklist.
