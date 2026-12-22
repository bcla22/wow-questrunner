---
paths:
  - "QuestRunner/Core/QuestData.lua"
  - "QuestRunner/Core/Goal.lua"
  - "QuestRunner/Core/Zone.lua"
  - "QuestRunner/Auto/TurnIn.lua"
---

# Questie and its database

- Read QuestieDB's public API (`Quest/Npc/Object/Item.Get`, `GetAllIds`, `ObjectiveFirst`,
  `Enum.npcFlags`), got at login from `GetLibQuestieDB(QuestData.CONTRACT, "QuestRunner")` and
  read once `Questie.API.RegisterOnReady` fires, so Questie's corrections are applied.
- Only a QuestieDB older than 1.1.12 (no `GetLibQuestieDB`) falls back to the `LibQuestieDB`
  global plus `RequireContract(QuestData.LEGACY_CONTRACT)`. Never read that global when
  `GetLibQuestieDB` exists: QuestieDB names addons that do in chat.
- Questie internals are feature-detected: `ZoneDB` (area id to uiMapID, dungeons and entrances),
  `AutoQuesting.private` (auto turn-in blocklists), `QuestieDB.IsDoable` (dungeon goal). Keep the
  checks when touching them.
- `ns.Data.*` tables are filled on first lookup and cached for the session; their shapes are in
  the file's header. Everything is nil until `QuestData.ready`; `Route.Plan` waits for
  `DATA_READY`.
- The flight master scan and the quest index (quests by dungeon and by zone) run a few ms per frame
  after login and are cached in `QuestRunnerDB.flightMasters` / `questIndex`. What makes them run
  again is in `docs/quest-data.md`.
- Without Questie, or with an incompatible version, print one plain message and plan nothing.
- Developer docs to keep current: `docs/quest-data.md`.
