# Architecture

The conventions every QuestRunner module follows, and the quirks of the WoW Forever client they
work around. [AGENTS.md](../AGENTS.md) is the authoritative list of rules for changing code. This
page explains the reasons behind them.

## Plain Lua, no build step

QuestRunner is Lua 5.1 as the game runs it. The game loads the files listed in
[`QuestRunner.toc`](../QuestRunner/QuestRunner.toc) directly, in that order:

1. `Libs/`: LibStub, CallbackHandler-1.0, and the private HereBeDragons
2. `Core/Init.lua`: namespace, printing, messages, events, error containment
3. `Locales/Locale.lua` (`ns.L`), then the locale files (`Locales/enUS.lua`, ...)
4. `Data/*` and `Core/QuestData.lua`
5. the rest of `Core/`, then `UI/` (`UI/Common.lua` first), then `Auto/`
6. `Core/Slash.lua` last

A new file must be added to the `.toc` or it isn't loaded. `make package` checks that every
listed file exists.

Lua 5.1 means no `goto`, no `//` and no `utf8` library.

## One namespace

Every file starts with `local ADDON, ns = ...` (or `local _, ns = ...`) and attaches its module
to `ns`, named after the file:

```lua
local _, ns = ...
local Route = {}
ns.Route = Route
```

There are no other globals, except the ones the game requires: the saved variables
(`QuestRunnerDB`, `QuestRunnerCharDB`), the binding functions (`QuestRunner_Replan`,
`QuestRunner_ToggleList`) and binding names, the slash command, and named frames. `_G.QuestRunner
= ns` exists for `/dump` debugging. Luacheck enforces this. A new global must be added to
`globals` in [`.luacheckrc`](../.luacheckrc).

## Messages, not calls

Modules talk through `ns.On(msg, fn)` and `ns.Fire(msg, ...)`. UI modules listen for
`ROUTE_UPDATED` and never reach into the planner. The full list is in
[How it works](how-it-works.md#internal-messages).

## Shared UI pieces

[`UI/Common.lua`](../QuestRunner/UI/Common.lua) holds what several UI modules need. Use it rather
than a copy:

| Use | For |
|---|---|
| `Common.COLOR`, `Common.Colored(name, text)` | What each colour means (objective, next stop, flight, ...) |
| `Common.Pool(create)` | Widgets that are reused between redraws |
| `Common.SavePosition`, `Common.RestorePosition` | Windows the player can drag |
| `Common.Reach(cand)`, `Common.Arrived(leg)` | How close counts as arrived (the distance itself is `ns.Legs.DistanceTo(point)`) |
| `Common.PinArt(frame, layer)`, `Common.QuestLine(stop, quest, pending)` | A stop's numbered dot, and one of its quests as a line of text |

## Errors are contained

One broken module must not break the others. All of these live in
[`Core/Init.lua`](../QuestRunner/Core/Init.lua):

| Use | For |
|---|---|
| `ns.RegisterEvent(event, fn)` | Game events. Runs `fn` under `xpcall`, and skips events the client doesn't have, which would otherwise raise an error. |
| `ns.RegisterPlayerEvent(event, fn)` | `UNIT_*` events about the player only, so the client doesn't call the addon for every other unit's |
| `ns.On(msg, fn)` | Internal messages, also under `xpcall` |
| `ns.After(sec, fn)`, `ns.NewTicker(sec, fn)` | Timers, in place of bare `C_Timer` |
| `ns.Safe(fn)` | Hooks and widget scripts |
| `ns.SafeUpdate(fn, every)` | `OnUpdate` scripts, every frame or every `every` seconds: each distinct error reaches the error handler once, not every frame |
| `ns.Throttle(sec, fn)` | Coalescing bursts of events |

Errors are printed to chat once per distinct message, since most players have Lua error popups
off, and passed to `geterrorhandler()`. The handler runs where the error happened, so error addons
show the failing line's stack.

## Settings

Every optional feature has a `def({...})` entry in
[`Core/Settings.lua`](../QuestRunner/Core/Settings.lua) with a key, a type (`bool`, `choice` or
`number`), a default, a label and a tip, and optionally a `parent`. Each entry sits under a
`page(...)` and `section(...)`. Pages are grouped by what the player is doing, not by module.
From those entries:

- [`UI/SettingsPanel.lua`](../QuestRunner/UI/SettingsPanel.lua) builds the options pages, each
  when it is first opened,
- `/qr set`, `/qr get` and `/qr config` work,
- `make docs` writes the [settings reference](settings-reference.md).

So a new setting needs only its `def` and a `make docs`. Read values with `S:Get(key)`, or
`S:On(key)` (which is true only when the addon is also enabled). React to `SETTING_CHANGED`, so
changes apply without a reload: `S:Affects(changed, key)` is true when the changed key is the
setting itself, a switch it sits under, `enabled` or `"*"`. Stored values that no longer validate are dropped at load.

Give a setting that changes what the route contains or how its legs are priced `replan = true`, and
one the travel network is built from `network = true` instead: changing it then plans again, after
building the network again if needed, with no code of its own (`S:AffectsAny(changed, flag)`). `make test` fails when
planning reads a setting without its flag.

### Experiments

An experiment is a feature that ships switched off, for players to opt into while it's tried out.
Declare it in `Core/Settings.lua` under the Experiments page's "Turn experiments on or off" section:

```lua
experiment({ key = "smartRest", label = "Plan rest stops", tip = "What it does, for players." })
```

That makes an on/off setting, off by default, under the **Allow experiments** master switch
(`experiments`), with its widget, `/qr set` key, settings reference row and `/qr debug` line. In
code, read it only with `S:Experiment(key)`: true when the experiment, the master switch and the
addon are all on. React to changes with `S:Affects(key, "smartRest")` in a `SETTING_CHANGED`
listener, which covers the master switch too.
`S:Experiment` raises an error for a key that isn't an experiment, so a call left behind after the
experiment graduates or is removed fails in `make test` instead of quietly reading the wrong thing.

- **Testing:** the end-to-end test runs every declared experiment through "every setting can be
  set". Add a scenario that turns yours on and checks what it does.
- **Graduating:** move its `def` to its real page as an ordinary setting, *keeping the key*, so
  players who opted in stay in. Set the default you want, and change `S:Experiment(key)` to
  `S:On(key)`.
- **Removing:** delete the declaration and the code. Saved values for keys that no longer exist are
  dropped at load.

Commit an experiment as `feat(<area>): ... (experiment)`, so the release notes tell players
where to switch it on.

## Text and languages

Player-facing text goes through `ns.L`, keyed by the English text, with one file per language in
`Locales/`; settings text is translated as it is defined. Nothing decides anything by reading
display text, ours or the game's: reasons carry codes, and units, flight points and objectives
are matched by id or by digits. See [Translating](development.md#translating).

## Optional integrations

TomTom ([`UI/Nav.lua`](../QuestRunner/UI/Nav.lua)), OpenMap's stitched map (`OpenMapAPI`, in
[`UI/MapLines.lua`](../QuestRunner/UI/MapLines.lua)), OpenMap's recorded flight points
(`OpenMapCharDB`, in [`Core/Flights.lua`](../QuestRunner/Core/Flights.lua)), Shortest Path
Forever's walking estimates and paths (`ShortestPathForever.API`, in
[`Core/Walks.lua`](../QuestRunner/Core/Walks.lua)), and LibDataBroker
([`UI/Broker.lua`](../QuestRunner/UI/Broker.lua)) are all detected at runtime and must stay
optional. Questie is the one required dependency: see [quest data](quest-data.md).

## WoW Forever specifics

Forever is not a standard Classic or Retail client, and most bugs come from assuming it is.

- **Interface 16001**, client build `1.60.x`. Every `.toc` says `## Interface: 16001`.
- **Retail-era engine, Classic content.** Forever reports Retail's `WOW_PROJECT_ID`, but its
  maps, zones and instance transforms are Classic. Detect Forever by interface range
  (`16000 <= interface < 17000`), never by `WOW_PROJECT_ID`.
- **Both API generations exist.** Legacy globals (`GetQuestLogTitle`, `GetQuestReward`, ...)
  live beside `C_QuestLog`, `C_GossipInfo`, `C_Container` and friends. Code feature-detects:

  ```lua
  if C_QuestLog and C_QuestLog.GetInfo then ... elseif GetQuestLogTitle then ... end
  ```

  Keep both branches, even if one works on your machine.
- **Secret values.** Some unit data, such as `UnitGUID` in some contexts, can be a Retail-style
  secret value. Guard with `if issecretvalue and issecretvalue(v) then ... end` before comparing
  or parsing it (see [`Auto/TurnIn.lua`](../QuestRunner/Auto/TurnIn.lua)).
- **Client language.** Game text (unit names, objective text, flight point and instance names)
  is in the client's language, and so are Questie's names where it has a translation. Match by
  id (`ns.UnitNpcId` for the NPC id in a unit's GUID, `Flights.NodeId` for flight points),
  read game text only for its digits and separators (`Util.ObjectiveCounts`,
  `Util.ObjectiveName`), and pass reasons as codes, turned into text only for display (Goal's
  `why.code`, `Stops.REASON_TEXT`). See [Names and the client's language](quest-data.md#names-and-the-clients-language).
- **Unknown events error.** Hence `ns.RegisterEvent`.
- **Protected actions.** Targeting and using items need a hardware event and can't change in
  combat. The target and item keys are `SecureActionButtonTemplate` buttons whose attributes are
  only changed outside `InCombatLockdown()`. Updates queue until combat ends. Never call
  protected functions from timers or event handlers.

## Coordinates and units

- **Data** is per `uiMapID`, in 0–100 map percentages.
- **Planning** is in world yards plus a continent/instance id, converted with HereBeDragons.
- **Costs** are seconds, distances are yards, speeds are yards per second. The constants are at
  the top of `Core/Flights.lua` and `Core/Route.lua`.

## Libraries

| Library | Notes |
|---|---|
| LibStub, CallbackHandler-1.0 | Stock |
| HereBeDragons-2.0, HereBeDragons-Pins-2.0 | A **private, modified copy** taken from Questie, registered as `ns.HBD` and `ns.HBDPins`, *not* through LibStub, so no other addon's copy can replace it. It carries the Forever detection fix. Don't swap in upstream HereBeDragons. |

Every bundled third-party file and its license is listed in
[`QuestRunner/NOTICE.md`](../QuestRunner/NOTICE.md), which ships in the zip.

## Pure modules

[`Core/Solver.lua`](../QuestRunner/Core/Solver.lua) and
[`Core/Util.lua`](../QuestRunner/Core/Util.lua) call no game API, so their tests run under plain
Lua 5.1. Callers gather game state and pass it in. Keep it that way: no `C_Timer`, `wipe`,
`strjoin` or other WoW globals in them. Util's text goes through `ns.L`, and falls back to the
English keys when it runs outside the game without one.

## See also

- [How it works](how-it-works.md)
- [Development](development.md)
- [AGENTS.md](../AGENTS.md)
