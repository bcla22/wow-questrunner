# Where the quest data comes from

QuestRunner ships **no** quest, NPC, object or objective data. It reads Questie's database on the
player's machine while the game runs. This page explains why, how
[`Core/QuestData.lua`](../QuestRunner/Core/QuestData.lua) does it, and where the bundled flight
and boat data comes from.

## Why read it from Questie

Questie's database isn't clearly licensed for redistribution, so QuestRunner doesn't copy it.
Reading it at runtime also has advantages:

- **Always current:** updating Questie updates QuestRunner's data, including Questie's
  corrections.
- **Nothing to export or rebuild:** there's no data build step.

The cost: Questie is a hard dependency (`## Dependencies: Questie` in the `.toc`).

> [!WARNING]
> Don't add Questie data to this repository, and that includes the tests.
> [`tests/test_addon.lua`](../tests/test_addon.lua) uses a fake Questie with invented data.

## Startup

1. At `LOGIN`, `QuestData.Start` asks QuestieDB for its public API with
   `GetLibQuestieDB(QuestData.CONTRACT, "QuestRunner")` (contract 6). If QuestieDB refuses that
   contract, it explains why in chat itself, and QuestRunner prints "can't read this Questie
   database version" and stops. A QuestieDB older than 1.1.12 has no `GetLibQuestieDB`; only then
   is the `LibQuestieDB` global read. QuestieDB names addons that still read the global, so it is
   never read when `GetLibQuestieDB` exists.
2. It checks that the library and `Questie.API.RegisterOnReady` exist. If not, it prints
   "Questie is not loaded, ..." and stops. On an older QuestieDB it also calls
   `LibQuestieDB.RequireContract(QuestData.LEGACY_CONTRACT)` (contract 4, the newest whose
   features QuestRunner uses), with the same message when that fails.
3. It registers with `Questie.API.RegisterOnReady`, so reading starts only once Questie has
   loaded and applied its corrections.
4. When Questie is ready, it imports two Questie internals (see below), marks the data ready,
   fires `DATA_READY`, and starts the flight master scan.

Until then `QuestData.ready` is false, every lookup returns `nil`, and `Route.Plan` waits for
`DATA_READY`.

## What's read

Through QuestieDB's public API (`Quest/Npc/Object/Item.Get`, `GetAllIds`, `ObjectiveFirst`,
`Enum.npcFlags`), on first use and cached for the session, into these tables:

| Table | Shape |
|---|---|
| `ns.Data.quests[questId]` | `{ npcFinisherIds or false, objectFinisherIds or false }` |
| `ns.Data.npcs[id]`, `ns.Data.objects[id]` | `{ name, friendlyToFaction or nil, spawns or nil, dungeonEntrances or nil }` |
| `ns.Data.objectives[questId]` | `{ { type, npcIds, objectIds, vendorNpcIds, spawns }, ... }` in quest-log order. Type: `m` monster, `o` object, `i` item, `k` kill credit, `e` event/explore, `r` reputation, `s` spell. |
| `ns.Data.mobs[id]`, `ns.Data.mobObjects[id]` | `{ name, spawns or false, onlyInDungeon }` |
| `ns.Data.flightMasters[id]` | `{ name, friendlyToFaction or nil, spawns }` |
| `ns.Data.disallowedNPCs`, `ns.Data.disallowedQuests` | `{ [id] = true }`: Questie's auto turn-in blocklists |

Spawns and entrances are `{ [uiMapID] = { x1, y1, x2, y2, ... } }` in 0–100 map percentages.
They're converted to world yards with QuestRunner's private copy of HereBeDragons (see
[Architecture](architecture.md#libraries)).

## Questie internals

Two things have no public API, so they come from Questie's modules. Both are feature-detected:

| Module | Used for | Without it |
|---|---|---|
| `ZoneDB` (`GetUiMapIdByAreaId`, `GetDungeonLocation`) | Area id → `uiMapID`, dungeon entrances | Nothing can be placed. QuestRunner reports Questie as incompatible. |
| `AutoQuesting.private` (`disallowedNPCs`, `disallowedQuests.turnIn`) | Auto turn-in blocklists | Auto turn-in works without that extra check |

Keep both checks when changing this code.

## Flight masters

Linking flight points to their flight master NPCs (for the target key's flight legs) needs a scan
of every NPC for the flight master flag. It runs in the background after login, 4 ms per frame.
The result is cached in `QuestRunnerDB.flightMasters`, keyed by QuestieDB version, locale and
contract version, so it runs again only when one of those changes.

## Flight paths and boats (bundled)

The flight network and boat/zeppelin routes **are** bundled, in
[`QuestRunner/Data/Flights.lua`](../QuestRunner/Data/Flights.lua) and
[`Data/Transports.lua`](../QuestRunner/Data/Transports.lua). They're generated from OpenMap's
data files, which are MIT licensed (see [`NOTICE.md`](../QuestRunner/NOTICE.md)), by
[`tools/build_data.py`](../tools/build_data.py):

```sh
make flights    # reads OpenMap from $WOW_DIR/Interface/AddOns/OpenMap
```

Both files start with `-- GENERATED ... Do not edit by hand.` and document their table shape.
Fix data problems in the generator, then regenerate. Don't commit a regenerated `Data/` unless the
change is meant to refresh it.

Which flight points a *character* knows is learned in game: see
[Travel](travel.md#how-flight-points-are-learned).

## Data problems

A wrong NPC position, missing spawn or wrong finisher almost always comes from Questie's
database, and belongs in [Questie's issues](https://github.com/Questie/Questie/issues). A wrong
flight path or boat route comes from OpenMap's data or `build_data.py`.

## See also

- [How it works](how-it-works.md)
- [Architecture](architecture.md)
