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
   loads the cached flight masters (or starts the scan for them), and fires `DATA_READY`.

Until then `QuestData.ready` is false, every lookup returns `nil`, and `Route.Plan` waits for
`DATA_READY`.

## What's read

Through QuestieDB's public API (`Quest/Npc/Object/Item.Get`, `GetAllIds`, `ObjectiveFirst`,
`Enum.npcFlags`), on first use and cached for the session, into these tables:

| Table | Shape |
|---|---|
| `ns.Data.quests[questId]` | `{ npcFinisherIds or false, objectFinisherIds or false }` |
| `ns.Data.npcs[id]`, `ns.Data.objects[id]` | `{ name, friendlyToFaction or nil, spawns or nil, dungeonEntrances or nil }` |
| `ns.Data.objectives[questId]` | `{ { type, npcIds, objectIds, vendorNpcIds, spawns, action }, ... }` in quest-log order. Type: `m` monster, `o` object, `i` item, `k` kill credit, `e` event/explore, `r` reputation, `s` spell. Action, for `m` and `k`: `slay`, `talk`, `interact` or `event` (see [below](#npc-credit-that-isnt-a-kill)). |
| `ns.Data.mobs[id]`, `ns.Data.mobObjects[id]` | `{ name, spawns or false, onlyInDungeon }`, and for mobs whether the NPC has any `npcFlags` (talks, trades, ...) and the lowest level it spawns at (`minLevel`, for kill XP) |
| `ns.Data.flightMasters[id]` | `{ name, friendlyToFaction or nil, spawns }` |
| `ns.Data.disallowedNPCs`, `ns.Data.disallowedQuests` | `{ [id] = true }`: Questie's auto turn-in blocklists |
| `ns.Data.questInfo[questId]` | `{ name, npcStarters, objectStarters, itemStarters, level, races, classes, preSingle, preGroup, exclusiveTo, next, zone }`: what the [dungeon goal](route-planning.md#preparing-for-a-dungeon) needs to know about a quest to pick up, and `next`, the quest that follows it, for [picking Along the way quests by XP](route-planning.md#picking-along-the-way-quests-by-xp) (Questie's `startedBy`, `requiredLevel`, `requiredRaces`, `requiredClasses`, `preQuestSingle`, `preQuestGroup`, `exclusiveTo`, `nextQuestInChain`, `zoneOrSort`) |

Spawns and entrances are `{ [uiMapID] = { x1, y1, x2, y2, ... } }` in 0–100 map percentages.
They're converted to world yards with QuestRunner's private copy of HereBeDragons (see
[Architecture](architecture.md#libraries)).

### NPC credit that isn't a kill

The game counts many objectives as credit for an NPC that nobody kills: talking to it, healing it,
or reaching a place where an invisible NPC stands. Questie stores them all as monster or kill credit
objectives and tells them apart by an icon (`Enum.iconTypes`, or the same `ICON_TYPE_*` names on `Questie` without it), which becomes the objective's action:

| Questie has | Action | Next step reads |
|---|---|---|
| No icon, or slay | `slay` | "Kill" and the mob's name, or the quest log's text when several mobs count |
| Talk | `talk` | "Talk to" and the NPC's name |
| Event | `event` | The quest log's text. An NPC without `npcFlags` is taken for an invisible marker: it's a place, with nobody to target |
| Any other icon, or no icon but a text of its own | `interact` | The quest log's text |

### Names and the client's language

Names (NPCs, objects, quests) come in the client's language where QuestieDB has a translation:
QuestieDB 1.1.13 ships translations of NPC, object, item and quest names for deDE, esES, esMX,
frFR, koKR, ptBR, ruRU, zhCN and zhTW, picked by `GetLocale()`, and falls back to the English
name where a translation is missing. An older QuestieDB gives English names only. So QuestRunner
never relies on a name matching the game's:

- Units are matched by the NPC id in their GUID (`ns.UnitNpcId`), by name only when the GUID is
  a secret value ([`UI/Units.lua`](../QuestRunner/UI/Units.lua)).
- The target key's `/targetexact` macro needs the name the client shows, so it uses the name
  learned from a unit seen with that NPC id where there is one (`QuestRunnerDB.npcNames`, per
  locale), else Questie's ([`UI/TargetButton.lua`](../QuestRunner/UI/TargetButton.lua)).
- Flight points are learned by taxi node id (`C_TaxiMap.GetAllTaxiNodes`), which is what
  `Data/Flights.lua` is keyed by ([`Core/Flights.lua`](../QuestRunner/Core/Flights.lua)).

## Questie internals

A few things have no public API, so they come from Questie's modules. All are feature-detected:

| Module | Used for | Without it |
|---|---|---|
| `ZoneDB` (`GetUiMapIdByAreaId`, `GetDungeonLocation`) | Area id → `uiMapID`, dungeon entrances | Nothing can be placed. QuestRunner reports Questie as incompatible. |
| `ZoneDB` (`GetDungeons`, `GetLocalizedDungeonName`, `IsDungeonZone`, `GetParentZoneId`) | The dungeon list and names for the dungeon goal (nicknames and abbreviations are our own: `Goal.NICKNAMES`, `Goal.ALIASES`) | No dungeons are listed |
| `ZoneDB.instanceIdToAreaId` | Which of the dungeons you prepare for you just entered (from `GetInstanceInfo`'s instance id) | Matched by the instance's name instead; with one dungeon picked, any instance counts |
| `QuestieDB.IsDoable` | Whether the player can take a quest: race, class, earlier quests, reputation, professions, exclusive quests, quests Questie hides. It doesn't check level; `Core/Goal.lua` does. | `Core/Goal.lua` checks race, class, earlier quests and exclusive quests itself |
| `AutoQuesting.private` (`disallowedNPCs`, `disallowedQuests.turnIn`) | Auto turn-in blocklists | Auto turn-in works without that extra check |
| `QuestXP` (`GetQuestLogRewardXP`, `db`) | The XP of a follow-up quest not in the log yet, scaled to the player's level, for [picking Along the way quests by XP](route-planning.md#picking-along-the-way-quests-by-xp) (`QuestData.QuestXP`). Quests in the log use the client's own number. | Follow-ups aren't counted; each quest is weighed by its own XP |

Keep these checks when changing this code.

## Flight masters

Linking flight points to their flight master NPCs (for the target key's flight legs) needs a scan
of every NPC for the flight master flag. It runs in the background after login, 4 ms per frame.
The result is cached in `QuestRunnerDB.flightMasters`, keyed by QuestieDB version, locale and
contract version, so it runs again only when one of those changes.

The cached list is loaded before `DATA_READY`, because that message plans a route at once and the
travel network takes the names when it is built. A scan finishes later and fires
`FLIGHT_MASTERS_READY`: `Core/Flights.lua` then names the flight points of the network in place, which
the current route's legs share, and the target key updates without a new plan.

## Dungeon and zone quests

Which quests belong to a dungeon, for the dungeon goal, needs every quest's `zoneOrSort`. A
second background scan runs after the flight master one, at the same budget, and groups quest
ids under the dungeon whose area (or one of its alternative areas) they're filed under. It's
cached in `QuestRunnerDB.questIndex` with the same key plus Questie's own version, and fires
`DUNGEONS_READY` when done. Quests Questie files under the zone outside a dungeon aren't found.

Questie has one Blackrock Spire, and its NPCs and objects there have no position that says which half
they're in. `QuestData.WINGS` splits it: a short list of our own names the quests of the upper half,
and the lower half gets every other quest, new ones included. A wing has a string id (`lbrs`, `ubrs`)
that takes the area id's place in the dungeon goal; the index still stores the whole dungeon.
Entrances and the instance are shared, through `QuestData.DungeonArea`.

The same pass indexes quests by where they're given, for the zone goal: each quest's NPC and
object starters' spawns, as `uiMapID`s (a cave's, a building's or a dungeon's map counted as the
zone around it, `QuestData.ZoneMap`). A quest's own `zoneOrSort` is not used for this: in
Questie's data for WoW Forever it names the zone its giver stands in for only about 6 quests in 10.
The index and each quest's level (its quest level, else its required level, so the zone goal can
skip quests out of range without reading them) are cached alongside it.
`QuestData.QuestKinds` asks Questie whether a quest is repeatable, elite, a dungeon, raid or PvP
quest (kept for the session), through `QuestieDB.IsRepeatable`, `IsGroupQuest`, `IsDungeonQuest`,
`IsRaidQuest` and `IsPvPQuest` when they exist. The client only knows the tags of quests it has
loaded (`HaveQuestData`): the zone goal asks for the others once, and plans again 2 seconds later
if one turns out to be a kind it leaves out.

## Flight paths and boats (bundled)

The flight network and boat/zeppelin routes **are** bundled, in
[`QuestRunner/Data/Flights.lua`](../QuestRunner/Data/Flights.lua) and
[`Data/Transports.lua`](../QuestRunner/Data/Transports.lua). They're generated from OpenMap's
data files, which are MIT licensed (see [`NOTICE.md`](../QuestRunner/NOTICE.md)), by
[`tools/build_data.py`](../tools/build_data.py), which adds the Deeprun Tram and the Darnassus portal itself:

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
