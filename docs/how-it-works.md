# How it works

An overview of QuestRunner's insides for contributors: how a quest log becomes a route on screen,
which module does what, and how they talk to each other. The [architecture](architecture.md) page
covers the conventions every module follows. [How the solver works](route-solver.md) and
[Where the quest data comes from](quest-data.md) go deeper into those two parts.

## The planning pipeline

```mermaid
flowchart LR
    QL["QuestLog<br>ready and open quests"] --> ST["Stops<br>one stop per finisher"]
    QL --> OB["Objectives<br>areas per objective"]
    GO["Goal<br>dungeon prep"] --> SO
    ZO["Zone<br>questing in a zone"] --> SO
    QD[("QuestData<br>read from Questie")] -.-> ST
    QD -.-> OB
    QD -.-> GO
    QD -.-> ZO
    FL["Flights<br>travel network and cost"] --> SO
    HE["Hearth<br>learned location"] --> SO
    ST --> SO["Solver<br>visiting order"]
    OB --> SO
    SO --> RO["Route<br>publishes ROUTE_UPDATED"]
    RO --> UI["Tracker, MapLines, Minimap,<br>Nav, Alerts, Units, ..."]
    RO --> TI["Auto/TurnIn"]
```

1. **[`Core/QuestLog.lua`](../QuestRunner/Core/QuestLog.lua)** reads the quest log: quests ready
   to turn in, open quests with their objectives and progress, rewards, quest items and tracking
   (ticks). It handles both the legacy quest-log API and `C_QuestLog`.
   Live objective progress is read once and kept until the game reports a quest log change
   (`QUEST_LOG_UPDATE` and friends), since the arrow, tracker and nameplates ask for it often.
   The list of quests itself is read at most once per frame, however many modules ask.
2. **[`Core/Stops.lua`](../QuestRunner/Core/Stops.lua)** turns ready quests into stops: one per
   finisher, shared by quests with the same finisher. Each stop has a *candidate* position for
   every known spawn, plus dungeon entrances when **Include finishers inside dungeons** is on.
   A finisher's place is worked out once per continent and kept for the session. With
   [`currentZoneOnly`](route-planning.md#only-the-zone-youre-in), `Route.Plan` then drops the
   candidates in other zones, except at goal stops.
3. **[`Core/Objectives.lua`](../QuestRunner/Core/Objectives.lua)** turns unfinished objectives of
   open quests into stops. It groups spawns into areas (110-yard clusters; up to 5 busiest kept
   as candidates), once per objective, continent and (with `currentZoneOnly`) zone, kept for the session so a re-plan only
   looks them up. In "along the way" mode it picks which quests join by cheapest insertion into
   the turn-in-only route.
4. **[`Core/Flights.lua`](../QuestRunner/Core/Flights.lua)** builds the travel network from
   known flight points, the Deeprun Tram, the Darnassus portal and the boats and zeppelins your faction can use (each sailing is one-way;
   a loop's legs chain into trips that stay aboard past a dock). It precomputes the
   fastest time between every pair of network nodes, and returns a `cost(a, b)` function in
   seconds plus an `explain(a, b)` that lists the steps. Walks are straight lines times the
   ground path factor, or the real distance where
   **[`Core/Walks.lua`](../QuestRunner/Core/Walks.lua)** has measured it with Shortest Path
   Forever (optional; see [Walking paths](route-solver.md#walking-paths)).
5. **[`Core/Goal.lua`](../QuestRunner/Core/Goal.lua)**, while the player
   [prepares for dungeons](route-planning.md#preparing-for-a-dungeon), follows each of the
   dungeons' quests back through its earlier quests to the next step: a quest to pick up (a
   `pickup` stop at its quest giver, built with `Stops.Entities`) or a goal quest in the log
   (whose objectives and turn-in Objectives must take). It also gives each dungeon's entrance as an
   `entrance` stop, which Route makes come after every other stop through `after` (and, with
   `dungeonOrder` "picked", after the entrance of the dungeon picked before it). Only the next
   step of each chain is planned: taking or handing in a goal quest changes the quest log, and the
   route is planned again.
6. **[`Core/Zone.lua`](../QuestRunner/Core/Zone.lua)**, while the player
   [quests in a zone](route-planning.md#questing-in-a-zone), finds the zone's quests the player can
   take now in the level range (from QuestData's zone index, then Questie's checks) and gives a
   `pickup` stop per quest giver standing in the zone, nearest first while the quest log has room.
   The zone's quests in the log are always chosen, like the dungeon goal's. It also watches
   `GOSSIP_SHOW` and `QUEST_GREETING`: a planned pickup the quest giver doesn't offer (by quest id,
   in a list where every quest has one) goes into `Route.notOffered` until `/reload`.
7. **[`Core/Hearth.lua`](../QuestRunner/Core/Hearth.lua)** says whether the hearthstone can be
   used now and where it goes. After a hearthstone cast it waits for the player's position to jump
   before saving the place, because the cast succeeds before the teleport.
8. **[`Core/Solver.lua`](../QuestRunner/Core/Solver.lua)** orders the stops, picks one candidate
   per stop, and places the hearth. It's pure Lua with no game API. See
   [How the solver works](route-solver.md).
9. **[`Core/Route.lua`](../QuestRunner/Core/Route.lua)** decides *when* to plan, runs the solver
   in a coroutine spread over frames, and fires `ROUTE_UPDATED`.
10. **[`Core/Legs.lua`](../QuestRunner/Core/Legs.lua)** says where to head on a leg right now and how
    long each still takes, priced live for the first.
11. **[`Core/Run.lua`](../QuestRunner/Core/Run.lua)** counts what you finish and earn while a route is
    on, for the tracker and the summary at the end.

With objectives on, Route solves twice. First it solves the turn-ins alone, so Objectives can
measure each open quest's detour against that route. With the `xpWeighting` experiment on, a quest is weighed by XP per second
of extra travel and work instead: its reward, its kills (`Util.MobXP` at the mobs' level), and up to
three follow-ups (`questInfo.next`, their XP from Questie's `QuestXP`), priced by inserting their
stops after it, taking the best of those prefixes. The bar is the average over the open quests
within 15 minutes of travel (all of them when none is), goal quests included: half of it within the detour limit, all of it beyond (up to 15 minutes). With
nothing to compare, the detour limit decides. Then it solves again with the chosen
objective stops added, each turn-in listing its objectives in `after`. With a dungeon goal, its
pickups and entrance are in both solves, and its quests in the log are always chosen (even with
objectives off). The zone goal's pickups and quests are handled the same way, except that a zone
quest with an objective left only outside the zone is not forced (`Objectives.Build`): it is weighed
like any other open quest, under the objectives mode and the zone filter. Before solving, the
goals' pickups at an NPC that already has a stop (a ready turn-in, or another goal's pickup) are
put into that stop, so the solver sees one stop per NPC.

Each solve starts from the previous route's order (the solver's `seed`) and keeps it unless
another order saves more than 20 seconds (`Route.SEED_SLACK`), so a re-plan after a turn-in or a
quest taken doesn't reshuffle the route for a few seconds of travel. A re-plan the player asks for
(`Route.Replan`: the menu, the refresh icon, `/qr plan`, the key) starts from scratch. Each solve
may spend 1 second of CPU improving its order (`Route.SOLVE_LIMIT_MS`), spread over frames; the
first of two solves, which only helps choose objectives, gets a quarter of that.

Looking through the goals' quests (`Goal.Read`, `Zone.Read`) is spread over frames in the same
coroutine. It changes nothing others can see until it is done, and a quest taken or handed in
meanwhile makes it look again.

## Who listens

UI modules only react to messages. They never call the planner's internals.

| Module | Draws / does |
|---|---|
| [`UI/Tracker.lua`](../QuestRunner/UI/Tracker.lua) | The stop list, next-action line, summary |
| [`UI/TrackerNotes.lua`](../QuestRunner/UI/TrackerNotes.lua) | The tracker's notes: the goals' lines, and quests left out and why |
| [`UI/MapLines.lua`](../QuestRunner/UI/MapLines.lua) | World map line, pins, spawn dots (also on OpenMap's stitched map) |
| [`UI/Minimap.lua`](../QuestRunner/UI/Minimap.lua) | Minimap pins, line, spawn dots |
| [`UI/TaxiMap.lua`](../QuestRunner/UI/TaxiMap.lua) | The planned flight on the flight master's map |
| [`UI/Nav.lua`](../QuestRunner/UI/Nav.lua) | The arrow (TomTom or built-in) |
| [`UI/TargetButton.lua`](../QuestRunner/UI/TargetButton.lua), [`UI/ItemButton.lua`](../QuestRunner/UI/ItemButton.lua) | Secure buttons for the target and quest-item keys |
| [`UI/Units.lua`](../QuestRunner/UI/Units.lua) | Unit tooltip lines, nameplate icons |
| [`UI/Alerts.lua`](../QuestRunner/UI/Alerts.lua) | On-screen alerts, sounds, run summary |
| [`UI/Broker.lua`](../QuestRunner/UI/Broker.lua) | Minimap button and data broker entry |
| [`UI/Menu.lua`](../QuestRunner/UI/Menu.lua) | Right-click menus (MenuUtil, or UIDropDownMenu on older clients) |
| [`UI/Common.lua`](../QuestRunner/UI/Common.lua) | Shared tooltips, next-action text, colours, widget pools, alert output |
| [`UI/SettingsPanel.lua`](../QuestRunner/UI/SettingsPanel.lua) | The options pages, generated from `Core/Settings.lua` |
| [`Auto/TurnIn.lua`](../QuestRunner/Auto/TurnIn.lua) | Completing quests and choosing rewards at the finisher |

## Internal messages

Modules talk through `ns.On(msg, fn)` and `ns.Fire(msg, ...)` (in
[`Core/Init.lua`](../QuestRunner/Core/Init.lua)):

| Message | Arguments | Fired when |
|---|---|---|
| `INIT` | | Saved variables are loaded and settings are ready |
| `LOGIN` | | The player is in the world (`PLAYER_LOGIN`) |
| `DATA_READY` | | Questie's data can be read (see [quest data](quest-data.md)) |
| `SETTING_CHANGED` | `key, value` | A setting changed. Key `"*"` means anything may have changed (reset, profile switch). |
| `ROUTE_UPDATED` | `route` or `nil` | A new or pruned route is published. A route that replaced another carries `.change`. |
| `PROGRESS_UPDATED` | | A turn-in was recorded, or objective counts moved |
| `OBJECTIVE_DONE` | `entry` | An objective in the route was completed |
| `ROUTE_COMPLETE` | `summary` | The route became empty after stops were done |
| `FLIGHTS_CHANGED` | | New flight points were learned |
| `FLIGHT_MASTERS_READY` | | The flight master scan finished (not fired when the list comes from its cache, which is loaded before `DATA_READY`) |
| `FLIGHT_STARTED`, `FLIGHT_LANDED` | | Taxi flight began or ended |
| `HEARTH_USED` | | The player arrived by hearthstone |
| `GOAL_CHANGED` | `event, state` | A dungeon was added to or taken off the goal, or a zone picked (`"changed"`), the dungeon goal or the zone goal was cleared (`"cleared"`), or everything for the dungeons is done (`"ready"`, with the goal's state) |
| `DUNGEONS_READY` | | QuestData finished indexing quests by dungeon and by the zone their giver stands in (or read the indexes from their cache) |
| `WALKS_UPDATED` | | Shortest Path Forever found a walking path, or the next bend on it changed (maps and arrow redraw) |

## When planning happens

[`Route.lua`](../QuestRunner/Core/Route.lua) watches `QUEST_LOG_UPDATE`,
`QUEST_WATCH_LIST_CHANGED` and `QUEST_TURNED_IN`, throttled to every 0.5 seconds, and compares
*signatures* of the quest log:

- **Ready set changed:** a quest became ready, so plan. A quest left (turned in), so plan again,
  or prune if **Re-optimise after each turn-in** is off.
- **Open-quest signature changed:** an objective finished, or a quest was added, dropped or
  ticked, so plan.
- **Goal signature changed:** a quest of the dungeon or zone goal was taken, finished or handed
  in, or the number of quests in the log changed (it decides how many pickups fit), so plan. A
  level gained with a goal plans too, since it can unlock quests.
- **Progress signature changed:** only a count moved, so `PROGRESS_UPDATED` (the displays refresh,
  no re-plan).

While a conversation window is open (gossip, quest, or Immersion's), a change only prunes the
route (what was handed in or picked up is crossed off). The plan waits until `GOSSIP_CLOSED` or
`QUEST_FINISHED` and a second with no window open, so taking four quests at one NPC plans once. A route
emptied this way doesn't end the run: its totals carry on until that plan finds nothing left.

A 2-second ticker also re-plans after changing continent, after 5 seconds in another zone with
`currentZoneOnly` on (`ZONE_SETTLE`; until then every plan keeps to the old zone), at the far end of a boat, zeppelin
or portal crossing, on coming out of the Deeprun Tram (whose own map gives no position to plan from:
`Flights.PlayerPosition` returns nil there), and on leaving an objective area unfinished (more than 250 yards past its edge). Each
plan records a reason (`r.reason`) that `/qr debug` prints.

### Waiting for the first walk

A straight line over a mountain can say to walk where flying is quicker. So a solved plan whose first
walk is only a guess (`Walks.Guessed`) isn't published yet. `Route.measuring` is set, the route shown
stays (less what is done), and `Walks.Measure` asks for that one path:

- **About as long as guessed, or no answer:** the plan is published.
- **Much longer:** the plan is made again with the real length, and may wait for its own first walk.
- **In combat, or after `Route.MEASURE_LIMIT` (3 seconds, over all the plans that replace each other):** it
  is published with `route.guess` set, which the tracker shows until the walk is measured. If it
  turns out longer, the route is planned again.

Published at once: a plan for something the player chose (a skipped or picked stop), a re-plan
for measured walks, one that starts with what the route shown already says, and one made after a ride,
since the route shown is then behind you.

### Holding the area you're working in

Overlapping objective areas score nearly the same, so a small change in costs could swap the next
stop and send you off half-done kills. When you're inside an objective's area (up to 20 yards past
its edge), `Route.Plan` tells the solver to prefer that stop and area: it goes first unless another
order saves more than 45 seconds (`Route.HOLD_SLACK`). A started objective is held before an unstarted one; an unstarted one is held
only if it was already the first stop. A stop chosen with **Go here next** wins.

## See also

- [Architecture](architecture.md)
- [How the solver works](route-solver.md)
- [Where the quest data comes from](quest-data.md)
- [AGENTS.md](../AGENTS.md): the rules for changing code
