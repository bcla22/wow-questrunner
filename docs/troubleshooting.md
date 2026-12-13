# Troubleshooting and FAQ

What to check when the route is empty, a quest is missing, or something looks wrong. It also
covers how to read `/qr debug`, the limits that come from the game itself, and where to report a
problem.

## No route appears

Work down this list:

1. **Is QuestRunner on?** `/qr on`.
2. **Is Questie loaded?** If not, chat says "Questie is not loaded, and QuestRunner reads its
   quest data from Questie." Install or enable Questie, then `/reload`.
3. **Is your Questie version supported?** If chat says "can't read this Questie database version"
   or "this version of Questie works differently from what QuestRunner knows", update both
   addons. If that doesn't help, [report it](#reporting-a-problem) with your Questie version.
4. **Has Questie finished loading?** Right after login Questie takes a few seconds. `/qr debug`
   says "(waiting for Questie to finish loading)" until it's done, and the route appears on its
   own once it is.
5. **Are you inside a dungeon, raid or battleground?** The game gives no map position there.
   `/qr debug` says "no route. (waiting for a position outside instances)". The route is planned
   when you come out.
6. **Are you on a flight?** Planning waits until you land.
7. **Is there anything to route?** With objectives **off**, only quests ready to turn in count.
   Try `/qr objectives along`. With **Along the way** and nothing to turn in, quests further
   than the detour limit are all left out: the tracker says so and offers to route them anyway
   (see [Tracker](tracker.md#what-it-shows)), or use `/qr objectives all`.
8. **Is automatic planning off?** With **Plan automatically when quests become ready** off, use
   `/qr plan`.

## A quest is missing from the route

Look at the notes at the bottom of the tracker. Each one says why its quests are left out, and
clicking it offers the fix. See [Tracker: notes](tracker.md#notes-about-quests-left-out). The
usual reasons:

| Reason | Fix |
|---|---|
| Unticked in the quest log | Tick it in the world map's quest list, or turn off **Skip quests unticked in the map's quest log** |
| Skipped by you | `/qr unskip`, or the note's **Bring them all back** |
| On another continent | Turn on **Include finishers on other continents** |
| Inside a dungeon | Turn on **Include finishers inside dungeons** (routes to the entrance) |
| Too far (+N min) | An open quest's objectives would add more than the detour limit: raise **Most detour per quest**, or use `/qr objectives all` |
| Elite or group quest, dungeon quest, ... | Turn off **Skip elite and group quests** |
| Reputation or spell objective | Can't be routed: there's no place to send you |
| Not in the data, or no known location | Questie's data doesn't say who takes it or where. Turn it in yourself. If you think the data is wrong, see [Reporting a problem](#reporting-a-problem). |

## The route walks when it should fly

- **Open a flight master on that continent once.** The game only tells addons your flight points
  while a flight map is open. See [Travel](travel.md#how-flight-points-are-learned).
- **Check Use flight paths when faster** is on.
- **Raise the ground path factor.** Straight-line distances underestimate winding paths. Try
  1.5. Or install [Shortest Path Forever](travel.md#walking-paths-from-shortest-path-forever),
  which measures the real way round.
- **Check your ground speed.** With an epic mount, flights pay off less often. **Ground travel
  speed** set to `auto` assumes a normal mount from level 40.

## The route doesn't use my hearthstone

`/qr debug` prints the reason on its `hearth:` line:

| Reason | Fix |
|---|---|
| location not learned yet | Bind at an innkeeper, or hearth once |
| bound somewhere new; hearth once to learn it | Hearth once |
| no hearthstone in bags | Get one from an innkeeper |
| on cooldown (N min) | Wait. The route uses it again when it's ready. |
| off in settings | Turn on **Use hearthstone when it saves time** |

If it's available but still not used, it just doesn't save time on this route.

## The route isn't drawn on the map

- Check **Draw the route line** and **Numbered stop pins** under `/qr config map`.
- Legs that can't be placed on the map you're looking at (for example on the other continent)
  aren't drawn there. Zoom out to the continent or world map.
- `/qr debug` ends with two lines about OpenMap and the map layers (lines drawn, pins, legs not on
  this map). Include them if you report a drawing problem.

## Auto turn-in didn't happen

- Check **Auto turn-in when you talk to a finisher** is on.
- With **Which quests** set to **Only quests in the route**, quests outside the route are left
  alone.
- Holding the skip key (Shift by default) while opening the NPC turns automation off for that
  conversation.
- Quests that cost money, and quests on Questie's auto turn-in blocklists, are never automated.
- With **Reward choice** set to **I choose**, QuestRunner stops at the reward window.

## Reading `/qr debug`

`/qr debug` prints the whole route and everything QuestRunner left out, in chat:

```
route: 6 stops, ~14 min, solver exact, planned for: turn-in
flights: on, 12 flight points known, ground speed 11.2 yd/s, path factor 1.3
hearth: not used - on cooldown (23 min)
1. Marshal Dughan @ map 1429 (42.1, 65.9), leg ~38s: Report to Goldshire [123]
2. [hearth] Innkeeper Farley @ map 1429 (43.8, 65.8) [flight Stormwind -> Lakeshire], leg ~140s: ...
not in data: Some Quest [456]
unticked in quest log (left out): Another Quest [789]
skipped: A Third Quest [321] - on another continent
objectives: along (Along the way)
objective not in route: The Fargodeep Mine [62] (Kobold Vermin slain) - too far (+7 min)
data: Questie 11.x.x, QuestieDB x.x.x
OpenMap: ...
map layer: ...
walking paths: Shortest Path Forever API 2.16, on; 14 searches (0 failed), 812 walks known, 0 queued, 4 paths, 1 re-plans
live path: 6 points, 412 yd
```

| Line | Meaning |
|---|---|
| `route:` | Number of stops, estimated time, which solver ordered them (`exact` or `heuristic`, see [How the solver works](route-solver.md)), and what triggered the last plan |
| `flights:` | Whether flights are used, how many flight points this character knows, ground speed and path factor |
| `hearth:` | Where the hearth goes, or why it isn't used |
| numbered lines | Each stop: `[hearth]` if you hearth first, the map ID and coordinates, any flight or boat on the way, the leg's time in seconds, and the quests there with their IDs. Objective stops show the area and spawn count. |
| `not in data`, `unticked`, `skipped`, `objective not in route` | What was left out, and why |
| `data:` | The Questie and QuestieDB versions being read |
| `OpenMap:`, `map layer:` | How the route was last drawn on the world map, for drawing problems |
| `walking paths:`, `live path:` | Whether [Shortest Path Forever](travel.md#walking-paths-from-shortest-path-forever) is installed and used, how many walks it has measured, any refusal (`combat`, `nodata` where it has no walking map), and the path the arrow follows |

Include this output when you report a routing problem. For more detail, turn on **Debug output in
chat** (`/qr set debug on`) to see each plan as it happens.

## Known limitations

These come from what the game lets an addon see.

> [!NOTE]
> **Flight points** are only visible to an addon while a flight master's map is open, and only for
> that continent. Open one per continent once.

> [!NOTE]
> **The hearthstone** location is learned when you bind or arrive. It is never guessed.

> [!NOTE]
> **Ground travel** is measured in straight lines, corrected by the ground path factor. Mountains,
> rivers and buildings aren't known, unless
> [Shortest Path Forever](travel.md#walking-paths-from-shortest-path-forever) is installed.

> [!NOTE]
> **Targeting and the quest item button** can't change during combat. They catch up when combat
> ends.

> [!NOTE]
> **Inside instances** there's no map position, so nothing is planned there.

## FAQ

**Does QuestRunner pick up quests too?**
No. It routes the quests in your log and turns them in. Questie shows where to pick up new
quests.

**Can it route quests I haven't accepted yet?**
No. Only quests in your quest log are routed.

**Why does a quest go to an NPC far away when one is nearby?**
Some NPCs have several spawn points, and the planner picks whichever fits the whole route best,
not the nearest. Hover the stop to see the reasoning. Use **Go here next** to override it.

**Does it work in a group?**
Yes, for your own quest log. `/qr announce` posts your route to party or raid chat.

**Will it conflict with Questie's own auto-accept or auto-complete?**
QuestRunner only turns in. If Questie's auto-complete is on too, QuestRunner warns you. See
[Auto turn-in](auto-turn-in.md#questies-own-auto-complete).

## Reporting a problem

Type `/qr report`: a window opens with your versions and everything `/qr debug` prints, already
selected. Press Ctrl+C, then paste it into the issue.

Open an issue on [GitHub](https://github.com/bcla22/wow-questrunner/issues/new/choose) and pick
**Bug report** or **Feature request**. A bug report asks for:

- what you expected and what happened,
- the quest or place it's about, and your faction,
- your QuestRunner and Questie versions (the last line of `/qr debug`),
- the output of `/qr debug` for routing problems.

A wrong NPC position, spawn or quest finisher usually comes from Questie's data. Those belong in
[Questie's issues](https://github.com/Questie/Questie/issues), since QuestRunner reads that data
as it is.

## See also

- [Route planning](route-planning.md)
- [Travel](travel.md)
