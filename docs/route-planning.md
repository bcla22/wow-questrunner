# Route planning

QuestRunner turns your quest log into one route: a list of stops in the order that takes the
least total time, starting where you stand. This page explains what becomes a stop, what gets
left out and why, and when the route is planned again.

Settings for everything here are on the **Route planning** page (`/qr config route`). See the
[settings reference](settings-reference.md#route-planning).

## What becomes a stop

**Quests ready to turn in.** Each quest whose objectives are complete gets a stop at its
finisher, the NPC or object that takes it. Quests with the same finisher share one stop. When the
finisher stands in several places, the route picks the one that fits best.

**Open quest objectives** (unless objectives are off). Each unfinished objective becomes a stop at
an area where it can be done: where the mobs spawn, where the objects are, where the item drops,
or, if it can't be looted, the vendor that sells it. Spawns are grouped into areas, and up to five
of the busiest areas are kept as options for each objective. Once every objective of a quest has a
place, its turn-in is added too, and the route always puts the turn-in after those objectives.

Objectives that can't be routed:

- reputation and spell objectives,
- objectives whose mobs or objects are only inside a dungeon,
- objectives with no known location in Questie's data.

These are listed at the bottom of the tracker, with the reason.

## Open quest objectives

The **Objectives of open quests** setting (`objectives`) decides how many open quests join. Switch it in one click with the buttons under the
[tracker's](tracker.md#what-it-shows) title (Turn-ins, Along the way, All), or from the tracker's
right-click menu:

| Mode | What happens |
|---|---|
| **Along the way** (`along`, default) | QuestRunner first plans the turn-ins alone, then tries each open quest, cheapest first. A quest joins when fitting in its objectives and turn-in adds at most **Most detour per quest** minutes of travel (default 3). If the turn-in is too far but the objectives alone fit, the objectives join and the turn-in comes later, once the quest is done. Quests turned down are listed as "too far (+N min)". With the [Pick Along the way quests by XP](#picking-along-the-way-quests-by-xp) experiment on, XP per minute decides which quests join instead. |
| **All open quests** (`all`) | Every open quest with a known location joins, however far away. |
| **Off** (`off`) | Only quests ready to turn in. |

**Seconds per kill or item** (default 30) estimates how long each objective takes, so a stop that
needs ten kills weighs more than one that needs a single item. Explore objectives count as 15
seconds once you're there.

**Skip elite and group quests** (default on) leaves out quests the game tags as elite or group,
dungeon, raid or PvP, or that suggest a group of two or more. Quests that lead to a dungeon you
[prepare for](#preparing-for-a-dungeon) are routed anyway, and their tooltip says you may need help.

> [!TIP]
> Hover an objective stop in the tracker to see why it's in the route, for example "In the route
> because it adds only about 2 min of travel."

### Picking Along the way quests by XP

**Pick Along the way quests by XP** (`xpWeighting`) is an [experiment](configuration.md#experiments):
switch it on from the Experiments page (`/qr config experiments`). It changes only which open
quests **Along the way** adds to the route. The order of the stops is still the fastest way round,
turn-ins are always included, and **All open quests** and **Turn-ins** work as before.

Instead of a fixed detour limit, each open quest is valued by the XP it gives per minute of the
time it adds, and the poor ones for their time are left out:

- **XP** is the quest's reward, plus the kills its objectives need (at the level of the mobs,
  against yours; an item that mobs drop counts one kill each), plus the
  [quests it leads to](#follow-up-quests).
- **Time** is the travel it adds to the route plus doing its objectives (from **Seconds per kill or
  item**).
- The **average** is over your open quests with objectives within 15 minutes of travel, including
  the ones a [dungeon](#preparing-for-a-dungeon) or [zone goal](#questing-in-a-zone) always routes.
  Quests further away would drag it down with their long travel, so they only count when no quest
  is that close. Comparing
  quests with each other, not with your past play, means the same quest log in the same place
  gives the same route.
- **Within your detour limit** (**Most detour per quest**), a quest joins unless it gives under half
  the average. **Beyond it**, up to 15 minutes of travel, it joins only if it beats the average, so
  a long detour has to be worth it.
- Quests best for their time are tried first. With no other quest to compare with, the detour limit
  decides as usual.

#### Follow-up quests

A quest that gives little XP but leads to a rich one nearby joins for it: QuestRunner prices the
quest together with up to three of the quests that follow it (their XP from Questie), and takes
the best. The follow-up itself joins the route once you've picked it up. Follow-ups you can't take
yet (too high, for another race or class, elite or group, a dungeon) aren't counted.

Quests without XP, and every quest at the level cap, follow the detour limit as before. Quests
turned down say "little XP for the time: N XP/min, while your open quests average M", or "too far
for its XP" beyond the detour limit. The stop tooltip says how much XP per minute a quest gives, or
which follow-up it leads to, and `/qr debug` shows each routed quest's XP per minute and the
average.

## Leaving quests out

| How | Lasts until | Undo |
|---|---|---|
| **Untick** the quest in the world map's quest list (the game's quest tracking) | You tick it again | Tick it, or click the "Unticked in the quest log" note in the tracker |
| **Skip** from a menu: right-click a stop or a quest in the tracker, or a map pin | `/reload`, or you restore it | `/qr unskip`, "Restore N quests you skipped" in the route menu, or the "Skipped by you" note in the tracker |

Turn off **Skip quests unticked in the map's quest log** (`respectTracking`) to route every
quest whether it's ticked or not.

Skipping a stop with several quests skips all of them. To skip just one, right-click the quest
under the stop instead.

## Other continents and dungeons

- **Include finishers on other continents** (`crossContinent`, default on): with this off, only
  finishers and objectives on your current continent are routed. The rest are listed as "on
  another continent".
- **Include finishers inside dungeons** (`includeDungeons`, default on): a finisher who stands
  inside a dungeon is routed to the dungeon's entrance. The stop's tooltip says "Inside a
  dungeon: the route goes to the entrance." If you turn in at an object rather than an NPC, it also
  suggests checking the quest text: some of these objects appear when you use a quest item, so you
  may not need to go to the dungeon at all.
- **Dungeons with several entrances:** the route goes to the quickest one to reach, and the stop's
  tooltip says how many there are. They can lead to different parts of the dungeon: Uldaman has a
  back door, for example.

## Only the zone you're in

Tick **Only stops in the zone you're in** in the route menu (right-click the tracker title), or
turn on the setting of the same name (`currentZoneOnly`, off by default), to see just what you can
do where you are:

- **What stays:** turn-ins and objectives with a place in your zone. A mob that lives in two zones
  is hunted in this one. A cave or a town inside a zone counts as that zone; a capital city is a
  zone of its own.
- **What's left out:** everything elsewhere, even just over the border. A quest with its objectives
  here and its turn-in in another zone keeps the objectives. A note at the bottom of the tracker
  counts the quests with stops in other zones; hover it for which and where, click it to route
  every zone again.
- **It follows you:** the route is planned again once you've been in another zone for about 5
  seconds, so walking along a border doesn't keep changing it. Re-planning yourself uses the zone
  you're in right away.
- **Goals stay:** the stops for a [dungeon you prepare for](#preparing-for-a-dungeon) and a
  [zone you quest in](#questing-in-a-zone) are kept wherever they are, except a zone quest's
  objectives in another zone.

It adds no new quests, and the route is usually slower overall, since a turn-in just over the border
waits for another trip. To pick up a zone's quests as well, see
[Questing in a zone](#questing-in-a-zone).

## Preparing for a dungeon

Before a dungeon run you want every quest for it in your log, and the quests that lead to them
done. Pick one or more dungeons and QuestRunner adds that to the route, on top of your other
quests, so you can prepare once and then run them back to back:

- **Pick:** right-click the tracker's title (or the minimap button) and open **Prepare for a
  dungeon**, or type `/qr dungeon <name>` (part of the name is enough: `/qr dungeon dead`). Both
  list the dungeons near your level, lowest first, each with its level range (the levels of its
  quests) and how many quests you can take: "The Deadmines (17-22): 4 quests". A dungeon you'll
  soon be able to prepare for is greyed out with the level you need. In the menu each dungeon is
  a checkbox: tick as many as you like. In chat, each `/qr dungeon <name>` adds one.
- **Names:** dungeons go by their official names. The Temple of Atal'Hakkar also shows the name
  players use, Sunken Temple. `/qr dungeon` understands that and the usual abbreviations, such as
  `st`, `brd`, `zf` or `ubrs`. `dm` fits both The Deadmines and Dire Maul, so it asks for more.
- **Blackrock Spire** is listed as two dungeons, Lower and Upper Blackrock Spire (`lbrs` and
  `ubrs`), each with its own quests. Tick both to prepare for the whole of it. They share an
  entrance, so reaching or entering it takes both off the list.
- **What's added:** a stop at each quest giver for the dungeons' quests you can take now. A quest
  that needs an earlier quest first gets the earlier one instead. Once you have it, its
  objectives and turn-in are always in the route, whatever **Objectives of open quests** says and
  even if it's unticked. Handing it in brings the next quest of the chain into the route. The
  dungeons' entrances are the last stops.
- **Only dungeon quests:** tick **Only dungeon quests** at the bottom of the dungeon menu (or
  turn on **Only dungeon quests while preparing**, `dungeonOnly`, off by default) and the route
  leaves out your other turn-ins and objectives. What's left is the dungeons' pickups, their
  quests and the quests that lead to them (turn-ins included), and the entrances. Your other
  quests come back when you stop preparing or reach the last dungeon.
- **Order of the entrances:** with several dungeons, **Order of the dungeons you prepare for**
  (`dungeonOrder`) chooses between the order you picked them (the default) and whichever order
  is fastest. It's also in the dungeon menu once two are picked. The tracker shows the order:
  "Preparing: The Deadmines, then Wailing Caverns".
- **What's left out:** quests above your level ("you can take it at level 25"), quests started by
  an item or inside the dungeon, quests Questie says you can't take yet (race, class, reputation,
  professions, another version already taken), and quests that would overfill your quest log (40
  quests on WoW Forever; the dungeons you picked first get the room first). Hover the goal line at
  the top of the tracker for the list, and each dungeon's progress. A dungeon with nothing left
  to prepare is dropped with a message.
- **Ready:** once there's nothing left to pick up or finish for any of them, an alert says "Ready
  for The Deadmines: 4 quests" and only the entrances are left. Reaching a dungeon's entrance, or
  entering it, takes that dungeon off the list; the next entrance stays in the route.
- **Stop:** untick a dungeon in the menu, choose **Stop preparing for ...** on one of its stops,
  or type `/qr dungeon remove <name>`. To stop for all of them, click the goal line at the top of
  the tracker, choose **Stop preparing for all of them** in the dungeon menu, or type
  `/qr dungeon off`. Skipping a pickup from its menu leaves that quest out.

The dungeons are saved per character, so they survive a `/reload`. Which quests belong to a
dungeon, and what they need first, comes from Questie's data. Some dungeon quests are filed under
the zone outside instead of the dungeon, and those aren't found.

## Questing in a zone

Pick a zone and QuestRunner picks up its quests in your level range and does them: the quest
givers, then each quest's objectives and turn-in, on top of your other quests. Quests that follow
on join as you hand in the ones before them.

- **Pick a zone:** in the route menu (right-click the tracker title) choose **Quest in a zone**.
  The zone you're in comes first ("Here: Westfall (10-15): 8 quests"), then the zones with quests
  for you, lowest level first. Each is a checkbox. In chat, `/qr zone here` quests where you are
  and `/qr zone <name>` picks a zone (part of the name is enough). `/qr zone` lists them. A cave or
  a town inside a zone counts as that zone.
- **Which quests:** those given by an NPC or object standing in the zone, that you can take now
  and that fit the level range:
  - **Quest levels above yours** (`zoneAbove`, default 2): how far above your level.
  - **Quest levels below yours** (`zoneBelow`, default: down to grey quests, the game's own line
    for quests that give little experience). Also 3, 5 or 10 levels below, or any level.

  Both are in the zone menu too.
- **Left out:** repeatable, dungeon, raid and PvP quests, elite and group quests while **Skip
  elite and group quests** is on, quests started by an item, quests Questie says you can't take
  (race, class, reputation, professions, an earlier quest not done), quests you or Questie hid,
  and quests that would overfill your quest log (the nearest givers get the room first). Hover the
  zone line in the tracker for what's left out and why.
- **Taken quests are always done.** A quest you took in that zone has its objectives and turn-in
  routed even with objectives set to Turn-ins or Along the way, so nothing you picked up is left
  behind. The objectives switch says so when you hover it.
- **Unless it sends you away.** A quest given in the zone whose objectives are in another zone (mobs
  to kill in the next zone over, say) isn't forced: it's treated like any other open quest, so
  Turn-ins leaves it out, Along the way takes it only if it's worth the trip, All routes it, and
  **Only stops in the zone you're in** leaves it out.
- **Only that zone's quests:** tick **Only quests given in this zone** in the zone menu (or turn on
  **Only quests given in that zone while questing in a zone**, `zoneOnly`) to leave quests from
  anywhere else out until you stop. This goes by where a quest was given, so its turn-in may still
  be in another zone; to go by where the stops are, see
  [Only the zone you're in](#only-the-zone-youre-in).
- **A quest giver that doesn't offer a quest:** Questie's data sometimes lists a quest an NPC
  doesn't give on WoW Forever. When you talk to a quest giver on the route and it doesn't offer a
  quest you were sent there for, chat says so and that pickup is left out until you `/reload`.
  This works for the dungeon goal's pickups too.
- **Done:** when the zone has nothing left for you, QuestRunner stops questing there and names
  the zone with the most quests for you next: "Redridge Mountains has 9 quests for you: /qr zone
  Redridge Mountains, or pick it from the route menu."
- **Stop:** click the zone line at the top of the tracker, untick the zone in the menu, choose
  **Stop questing in ...** on one of its stops, or type `/qr zone off`.

The zone is saved per character, so it survives a `/reload`. You can quest in a zone and prepare
for dungeons at the same time: the dungeons' pickups get the room in your quest log first.

## When the route is planned

QuestRunner plans:

- a few seconds after login, and again once Questie's data is ready,
- when a quest becomes ready to turn in, or a new quest is accepted (with **Plan
  automatically when quests become ready** on). While you talk to an NPC, what you hand in or
  pick up is only crossed off, and the route is planned once when the window closes,
- after each turn-in. With **Re-optimise after each turn-in** off, finished stops are dropped
  and the rest keep their order,
- when an objective is finished, or a quest is ticked, unticked, abandoned or skipped,
- when you change continent, step off a boat or zeppelin, come out of a portal, leave the Deeprun Tram, land from a flight, or use your
  hearthstone,
- when you settle in another zone, with **Only stops in the zone you're in** on,
- when you leave an objective's area without finishing it (it's weighed again from where you
  are),
- when you learn new flight points, or change a setting that affects the route,
- whenever you ask: `/qr plan`, the **Re-plan** key, the route menu, or Shift-click on the
  minimap button.

A kill that only moves a counter (4/10 → 5/10) updates the tracker without re-planning.

While you're in an objective's area that you have started (or that is already your next stop), it
stays first, unless another order would save more than 45 seconds.

With **Plan automatically** off, nothing is planned until you ask. Turn-ins still remove
finished stops.

QuestRunner doesn't plan while you're **on a flight** (it plans when you land) or **inside an
instance**, where the game gives no map position (it keeps the old route and plans when you come
out).

## Choosing the next stop yourself

Click a stop in the tracker, or a pin on the world map, or choose **Go here next** from its menu.
The route is planned again with that stop first. A turn-in that must wait for its objectives
can't go first.

## How travel is priced

Every leg is priced in seconds: running, flights, boats and zeppelins, the Deeprun Tram, the Darnassus portal, and the hearthstone. The
route minimises total time, not distance. See [Travel](travel.md), and
[How the solver works](route-solver.md) for the details.

## See also

- [Tracker](tracker.md): reading the route
- [Troubleshooting](troubleshooting.md#a-quest-is-missing-from-the-route): a quest is missing
- [Settings reference: Route planning](settings-reference.md#route-planning)
