# Tracker

The tracker is a movable list of the route's stops in order, with what to do next, the quests at
each stop, travel times, and notes about anything left out. It's the main way to follow a route.

<!-- screenshot: images/tracker.png (the tracker mid-route, with a flight leg and an objective) -->

Settings are on the **Tracker** page (`/qr config tracker`). See the
[settings reference](settings-reference.md#tracker). `/qr list`, the minimap button, or a key
binding show and hide it.

## What it shows

From top to bottom:

| Part | What it is |
|---|---|
| **Title** | "Turn-ins", then what the route has left: quests to turn in (`4 quests`), objectives in orange when there are any (`3 obj`), and the estimated time (`~12 min`). Hover it for what this run has done. |
| **Refresh icon** | At the right end of the title, after the time. Click it to re-plan the route now. |
| **Objectives switch** | Three small buttons under the title: **Turn-ins**, **Along the way** and **All**. The lit one is the current [Objectives of open quests](route-planning.md#open-quest-objectives) setting; click another to switch and re-plan. Hover a button for what it includes; while you [quest in a zone](route-planning.md#questing-in-a-zone), it also says that zone's quests are routed on every tab. Setting: **Show the objectives switch**. |
| **What to do next** | One line saying what the next step is: "Fly Stormwind to Lakeshire", "Kill Murloc Forager 4/10", "Talk to Marshal Dughan to turn in 3 quests", "Hearth to Goldshire, then ...", "Take the boat at Auberdine docks to Menethil Harbor". Setting: **Show what to do next**. |
| **Goal line** | While you [prepare for dungeons](route-planning.md#preparing-for-a-dungeon): "Preparing: The Deadmines, then Wailing Caverns, 2 of 9 quests", or "Ready for The Deadmines: 4 quests" once everything is picked up. Hover it for each dungeon's progress and the quests left out and why; click it to stop preparing for all of them. |
| **Zone line** | While you [quest in a zone](route-planning.md#questing-in-a-zone): "Questing in Westfall: 5 to pick up, 3 open". Hover it for the level range and the quests left out and why; click it to stop. |
| **Re-plan notice** | For a few seconds after a re-plan that changes the order or adds stops: "Route re-planned, ...: 6 stops, ~14 min". Setting: **Say when the route changes**. |
| **Finished stops** | Stops you just finished, ticked off and greyed out, as a confirmation. Each stays for a minute and a half, three at most. Setting: **Show stops just finished**. |
| **Stops** | Numbered, in route order, each with its travel time or distance on the right. A turn-in stop for one quest is named after that quest; one where you hand in several quests is named after its NPC. An objective stop is named after its quest, in orange. A stop to pick up one quest for a dungeon or zone goal is named after that quest, with a yellow **!**; the dungeon's entrance is listed as "Entrance: ...". A flight, boat or hearth leg gets an extra line saying how to get there, in blue with an icon for the hearthstone, flight, boat or zeppelin. When the way there takes more than one step, the steps are lettered **a.**, **b.**, ... in the order you take them. A walk of 500 yards or more to a flight point or dock is listed with them ("Walk to Menethil Harbor docks"). |
| **Quests** | Under a turn-in stop for one quest, the NPC to hand it to, with the quest's XP and money. Under a stop for several quests, the quests turned in there, each with its XP and money. Under an objective stop, the objective with its progress (`Murloc Forager slain 4/10`) and its zone. With quest lines off, the NPC or the objective follows the quest name on the stop's own line. Settings: **List quest names under each stop**, **Show XP and money for each quest**. |
| **Notes** | At the bottom: quests and objectives the route left out, grouped by reason. See [below](#notes-about-quests-left-out). Setting: **List objectives left out**. |

**Each stop shows** (`trackerMeasure`) picks travel time (the default), straight-line distance,
or both. Travel time counts flights, boats and the work at objective stops. For the next stop it
updates live from where you stand. For later stops it is counted from the stop before.

**Stops shown** (`trackerMaxStops`, default 10) is how many upcoming stops are listed. Compact
mode lists at most three, and leaves out finished stops.

When the route is finished, the tracker says "All quests turned in." with the run's summary under
it: "14 quests, 12,400 xp, 1g 20s in 9m 05s (planned 10 min)". If quests are left that the route
can't take you to, it says "Nothing left the route can take you to; see below." instead. With
**Only stops in the zone you're in** on and quests left elsewhere, it says "No stops in Westfall; see
below.", and the run goes on in the next zone.

With objectives on **Along the way** and nothing to turn in, the route starts where you stand, so
every open quest further than the detour limit is left out and the route is empty. Rather than
disappear, the tracker stays up and says "Nothing to turn in, and no open quest is close enough
for Along the way; see below." At the bottom, a green note ("Click to route 5 quests anyway
(All)") switches objectives to **All open quests** in one click. Hover it to see which quests it
means. Turn off
**Stay open when no objective is on the way** (`trackerStayOpen`) if you'd rather the tracker
hide until there is a route.

## Using it

| Do this | On | To |
|---|---|---|
| Drag | the title | move it (unless **Lock tracker position** is on) |
| Click | the title | collapse or expand it |
| Right-click | the title | open the [route menu](#menus) |
| Hover | the title | see rewards ready to collect, and the quests, objectives, XP and money done this run |
| Click | the refresh icon | re-plan the route now |
| Click | a button under the title | switch objectives between turn-ins only, along the way and all open quests |
| Click | a stop | go there next (the route is planned again with it first) |
| Right-click | a stop | open the [stop menu](#menus) |
| Hover | a stop | see why the route goes that way: the spawn area, "Fly X to Y, about 3 min quicker than running.", "Use your hearthstone before this stop, it saves about 6 min.", and the time to get there |
| Click | a quest | open the world map at the quest's zone (not in combat) |
| Right-click | a quest | open the [quest menu](#menus) |
| Hover | a quest | see its objectives and progress, quest text, who takes it, and its rewards |
| Click | a note | see the quests it lists, with what can be done about them |
| Drag | the bottom-right grip | change the width, and the most height it grows to (scroll for the rest) |
| Right-click | the grip | restore the default size |
| Scroll | the list | see stops beyond the height |

## Compact mode

**Compact tracker** (`trackerCompact`) shows only the next three stops, what to do next and the
objectives switch, without quest names or finished stops. Toggle it from the title's right-click menu.

## Menus

**Route menu** (the tracker title, or right-click the minimap button):

- Re-plan the route now
- Open quest objectives: Off / Along the way / All open quests
- Only stops in the zone you're in ([what it does](route-planning.md#only-the-zone-youre-in))
- Quest in a zone: the zone you're in first, then the zones with quests in your level range,
  lowest first, each a checkbox ("Westfall (10-15): 8 quests"); the level range above and below
  yours; Only quests given in this zone; Stop questing in ...
- Prepare for a dungeon: the dungeons near your level, lowest first, each a checkbox with its
  level range and the quests you can take ("The Deadmines (17-22): 4 quests"). With two or more
  ticked: the order of their entrances, and Stop preparing for all of them
- Compact tracker, Lock tracker
- Restore N quests you skipped (when you've skipped any)
- Announce the route to your group (when you're in a party or raid): posts the stops in order
  and the time it takes to party or raid chat
- Hide / Show the tracker
- Settings

**Stop menu** (right-click a stop, or a pin on the world map):

- Go here next (on any stop but the first)
- Skip this stop for now (N quests), or, on an objective, skip this quest for now, or, on a
  pickup, skip this pickup for now
- Stop preparing for that dungeon (on a stop that's there for a dungeon you prepare for, and on its entrance)
- Stop questing in that zone (on a stop that's there for the zone you quest in)
- Show on the world map
- Route: the route menu above

**Quest menu** (right-click a quest under a stop):

- Show the quest's zone on the world map
- Tick it (bring it into the route), for unticked quests
- Bring it back into the route, for quests you skipped
- Skip this quest for now

## Notes about quests left out

| Note | Meaning | What to do |
|---|---|---|
| **Not in QuestRunner's quest data** | Questie's data doesn't say who takes these quests | Turn them in yourself (the quest text usually names the NPC). `/qr debug` prints the quest IDs to report. |
| **Left out of the route** | The finisher is known, but not somewhere the route can go | Hover for the reason. "on another continent": turn on **Include finishers on other continents**. "inside a dungeon": turn on **Include finishers inside dungeons**. "no known location": the data names the NPC but not where it stands, so turn these in yourself. |
| **Objectives not in route** | Open quests whose objectives were left out, each with a reason ("too far (+7 min)", "elite or group quest", "no known location", ...) | Switch objectives to **All open quests**, raise the detour, or do them yourself |
| **Only stops in ...** | **Only stops in the zone you're in** is on, and these quests have an objective or turn-in in another zone | Click to route every zone again, or go there |
| **Unticked in the quest log** | The quest is untracked, and the route leaves unticked quests out | Click to tick it (or **Tick all of them**), or turn off **Skip quests unticked in the map's quest log** |
| **Skipped by you** | You skipped these from a menu | Click to bring one back, or **Bring them all back** |
| **Kalimdor flights unknown: open a flight master** | No flight points known on that continent yet | Talk to any flight master there once. See [Travel](travel.md#how-flight-points-are-learned). |

## Look and position

**Tracker scale** (0.6 to 1.6) and **Tracker background opacity** (0 to 1) change how it looks.
**Lock tracker position** stops it being dragged or resized. The position and size are saved per
account.

## See also

- [Route planning](route-planning.md)
- [Maps and minimap](maps.md): the minimap button has the same route menu
- [Settings reference: Tracker](settings-reference.md#tracker)
