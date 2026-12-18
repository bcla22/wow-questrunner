# Settings reference

Every QuestRunner setting, grouped as the options panel shows them. For how to change settings,
where they're saved and how per-character settings work, see [Configuration](configuration.md).

Each setting can be changed in the options panel (`/qr config`, or Options > AddOns >
QuestRunner) or from chat with its key:

```
/qr set objectives all
/qr set trackerScale 1.2
/qr set useHearth off
```

On/off settings accept `on`, `off`, `true`, `false`, `yes`, `no`, `1` and `0`. Numbers outside a
setting's range are clamped to it and rounded to its step. `/qr get <key>` shows one setting, and
`/qr get <page>` (for example `/qr get tracker`) lists a page.

A setting marked *Used only while ...* sits under another switch. The options panel shows it
indented and greyed out while that switch is off.

> [!NOTE]
> The tables below are generated from
> [`Core/Settings.lua`](../QuestRunner/Core/Settings.lua) by `make docs`, so they always match
> the addon. Edit the settings there, not here.

<!-- BEGIN GENERATED: settings -->

## QuestRunner

Plans the fastest route to turn in your quests. Pick a page on the left, or below, for the details. In game: `/qr config main`.

### QuestRunner: General

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Enable QuestRunner | `enabled` | on | on, off | Master switch. Off hides and stops everything. |
| Use character-specific settings | `perCharacter` | off | on, off | This character gets its own copy of every setting on every page. |

### QuestRunner: Troubleshooting

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Debug output in chat | `debug` | off | on, off |  |

## Route planning

Which quests go into the route, and how travel between them is priced. In game: `/qr config route`.

### Route planning: When to plan

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Plan automatically when quests become ready | `autoPlan` | on | on, off | Off: plan only with /qr plan or the Re-plan key. |
| Re-optimise after each turn-in | `replanOnTurnIn` | on | on, off | On: the whole remaining route is re-planned from where you stand. Off: finished stops are dropped and the order is kept. |

### Route planning: What to include

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Skip quests unticked in the map's quest log | `respectTracking` | on | on, off | Untick a quest in the world map's quest list to leave it out of the route for now; tick it again to bring it back. |
| Include finishers on other continents | `crossContinent` | on | on, off |  |
| Include finishers inside dungeons (routes to the entrance) | `includeDungeons` | on | on, off |  |
| Only stops in the zone you're in | `currentZoneOnly` | off | on, off | Leaves turn-ins and objectives in other zones out of the route, and follows you when you change zone. Stops for a dungeon you prepare for or a zone you quest in always stay. |

### Route planning: Open quest objectives

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Objectives of open quests | `objectives` | `along` | `off`: Off (turn-ins only)<br>`along`: Along the way<br>`all`: All open quests | Along the way: adds objectives of quests you have open when they cost little extra travel. All: routes every open quest's objectives and turn-in. Off: only quests ready to turn in. |
| Most detour per quest (minutes) | `objectiveDetour` | 3 | 1 to 15, steps of 1 | Along the way only: a quest's objectives join the route when they add at most this much travel. *Used only while "Objectives of open quests" is not `off`.* |
| Seconds per kill or item | `objectiveSeconds` | 30 | 5 to 120, steps of 5 | Used to estimate how long objectives take. *Used only while "Objectives of open quests" is not `off`.* |
| Skip elite and group quests | `objectiveSkipGroup` | on | on, off | *Used only while "Objectives of open quests" is not `off`.* |

### Route planning: Dungeon prep

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Only dungeon quests while preparing | `dungeonOnly` | off | on, off | While you prepare for a dungeon, the route leaves out your other turn-ins and objectives. They come back when you stop preparing or the dungeon is off the list. |
| Order of the dungeons you prepare for | `dungeonOrder` | `picked` | `picked`: The order you picked them<br>`fastest`: Whichever is fastest | When you prepare for several dungeons: the route goes to their entrances in the order you picked them, or in the order with the least travel. |

### Route planning: Questing in a zone

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Quest levels above yours | `zoneAbove` | 2 | 0 to 10, steps of 1 | While you quest in a zone, the route picks up its quests up to this many levels above yours. |
| Quest levels below yours | `zoneBelow` | `green` | `green`: Down to grey quests (the game's own line)<br>`3`: Up to 3 levels below<br>`5`: Up to 5 levels below<br>`10`: Up to 10 levels below<br>`all`: Any level, grey quests too | While you quest in a zone, the lowest quests the route still picks up. Grey quests give little experience. |
| Only quests given in that zone while questing in a zone | `zoneOnly` | off | on, off | While you quest in a zone, the route leaves out quests given anywhere else. They come back when you stop. |

### Route planning: Travel

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Use hearthstone when it saves time | `useHearth` | on | on, off | Needs your hearth location: it is learned when you bind at an innkeeper or arrive by hearthstone. |
| Use flight paths when faster | `useFlights` | on | on, off | Legs where running to a flight master, flying and running on is quicker than running straight there go by air. |
| Assume all flight points are known | `flightsAssumeAll` | off | on, off | Off: only flight points this character has learned (seen at a flight master, or recorded by OpenMap). *Used only while "Use flight paths when faster" is on.* |
| Ground travel speed | `travelSpeed` | `auto` | `auto`: Auto (mount from level 40)<br>`run`: Running<br>`mount`: Mount (60%)<br>`epic`: Epic mount (100%) | How fast you cover ground; the faster you are, the less often flying pays off. |
| Ground path factor | `walkFactor` | 1.3 | 1 to 2, steps of 0.1 | Without walking paths, distances are measured in straight lines, but real paths wind around mountains and walls. Walking is counted as this many times the straight line. Raise it if routes run when flying would be quicker; 1 = straight lines. |
| Use Shortest Path Forever's walking paths | `walkingPaths` | on | on, off | Needs the Shortest Path Forever addon. Walks are timed along its walking maps, around mountains, walls and water, and the map lines and arrow follow the way round. Off, or without it: straight lines times the ground path factor. |

## Tracker

The movable list of stops. Right-click its title in game for quick options. In game: `/qr config tracker`.

### Tracker: Contents

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Show the turn-in tracker | `tracker` | on | on, off | A movable list of the stops in order, with progress. Drag it by its title. |
| Compact tracker | `trackerCompact` | off | on, off | Only the next three stops, what to do next and the objectives switch, without quest names or finished stops. *Used only while "Show the turn-in tracker" is on.* |
| Show the objectives switch | `trackerModeBar` | on | on, off | Three small buttons under the title (Turn-ins, Along the way, All) that set "Objectives of open quests" in one click. *Used only while "Show the turn-in tracker" is on.* |
| Show what to do next | `trackerAction` | on | on, off | A line under the title saying what the next step is, such as "Fly Stormwind to Lakeshire" or "Kill Murloc 4/10". *Used only while "Show the turn-in tracker" is on.* |
| Show travel time or distance for each stop | `trackerDistance` | on | on, off | *Used only while "Show the turn-in tracker" is on.* |
| Each stop shows | `trackerMeasure` | `time` | `time`: Travel time<br>`distance`: Distance<br>`both`: Time and distance | Travel time counts flights, boats and objective work; distance is a straight line. *Used only while "Show travel time or distance for each stop" is on.* |
| List quest names under each stop | `trackerQuests` | on | on, off | *Used only while "Show the turn-in tracker" is on.* |
| Show XP and money for each quest | `trackerRewards` | on | on, off | Next to each quest, and the route's total in the title's tooltip. *Used only while "Show the turn-in tracker" is on.* |
| Show stops just finished (ticked off) | `trackerDone` | on | on, off | Each finished stop stays ticked off at the top for a minute and a half, three at most. *Used only while "Show the turn-in tracker" is on.* |
| List objectives left out (and why) | `objectiveFooter` | on | on, off | *Used only while "Show the turn-in tracker" is on.* |
| Stay open when no objective is on the way | `trackerStayOpen` | on | on, off | With nothing to turn in, Along the way can leave every open quest out as too far, and the route is empty. The tracker then stays up to say so, lists what was left out, and offers a click to route them all (switching to All). Off: it hides until there is a route. *Used only while "Show the turn-in tracker" is on.* |
| Say when the route changes | `replanNotice` | on | on, off | After a re-plan that changes the order or adds stops, the tracker shows the new stop count and time for a few seconds. *Used only while "Show the turn-in tracker" is on.* |
| Stops shown | `trackerMaxStops` | 10 | 3 to 20, steps of 1 | *Used only while "Show the turn-in tracker" is on.* |

### Tracker: Look and position

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Tracker scale | `trackerScale` | 1 | 0.6 to 1.6, steps of 0.1 |  |
| Tracker background opacity | `trackerBackground` | 0.4 | 0 to 1, steps of 0.1 |  |
| Lock tracker position | `trackerLocked` | off | on, off |  |

## Map and minimap

How the route is drawn on the world map, the minimap and the flight master's map. In game: `/qr config map`.

### Map and minimap: World map

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Draw the route line | `mapLine` | on | on, off |  |
| Line colour | `lineColor` | `gold` | `gold`: Gold<br>`cyan`: Cyan<br>`green`: Green<br>`magenta`: Magenta<br>`white`: White<br>`red`: Red | *Used only while "Draw the route line" is on.* |
| Line thickness | `lineThickness` | 3 | 1 to 8, steps of 1 | *Used only while "Draw the route line" is on.* |
| Line opacity | `lineAlpha` | 0.9 | 0.2 to 1, steps of 0.1 | *Used only while "Draw the route line" is on.* |
| Dashed lines for flights, boats and zeppelins | `mapDashed` | on | on, off | Shows how each leg is travelled: solid lines are on foot, dashed ones by air or sea. *Used only while "Draw the route line" is on.* |
| Highlight the next leg | `highlightNext` | on | on, off | The next leg is drawn thicker and later ones fade the further along the route they are. |
| Numbered stop pins | `mapPins` | on | on, off |  |
| Spawn points of the next objective | `mapSpawns` | on | on, off | Small dots where the mobs or objects of the next objective appear, on the world map and the minimap. |

### Map and minimap: Minimap

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Stop pins on the minimap | `minimapPins` | on | on, off |  |
| Line to the next stop | `minimapLine` | on | on, off |  |
| Minimap button | `minimapButton` | on | on, off | Shows progress and the time left. Left-click: tracker. Right-click: menu. Shift-click: re-plan. Drag to move it around the minimap. A data broker (Titan, Bazooka, ChocolateBar) gets the same entry when one is installed. |

### Map and minimap: Flight master map

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Highlight the planned flight on the flight master's map | `taxiHighlight` | on | on, off |  |

## Guidance

The arrow, key bindings and buttons, and route info on units in the world. In game: `/qr config guidance`.

### Guidance: Arrow

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Arrow to the next stop | `arrow` | on | on, off |  |
| Arrow source | `arrowSource` | `tomtom` | `tomtom`: TomTom when installed<br>`builtin`: Always built-in | *Used only while "Arrow to the next stop" is on.* |
| Arrow direction | `arrowDirection` | `path` | `path`: Along the path (smoothed)<br>`stop`: Straight at the destination | Only matters with Shortest Path Forever's walking paths. Along the path: looks ahead and leads you round mountains and walls, without turning for small kinks. Straight at the destination: ignores what's in the way, so follow the line on the map. The distance counts the way round either way. *Used only while "Arrow to the next stop" is on.* |
| Arrival distance (yards) | `arrivalDistance` | 10 | 3 to 50, steps of 1 | How close counts as being at a stop, for the arrow, the tracker's next step and the arrival alert. |

### Guidance: Keys and buttons

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| "Target next turn-in" key | `targetButton` | on | on, off | Bind it under Key Bindings > AddOns > QuestRunner. |
| Chat message when the target key is used | `targetNotify` | off | on, off | *Used only while ""Target next turn-in" key" is on.* |
| Quest item button | `itemButton` | on | on, off | When the next stop needs an item from your quest log ("use the torch on the hut"), a button for it appears next to the tracker. You can also bind a key to it under Key Bindings > AddOns > QuestRunner. |
| Enable Interact-key soft targeting | `softInteract` | off | on, off | Sets the SoftTargetInteract CVar so your Interact key talks to the nearest NPC. Turning this off restores your previous value. |

### Guidance: In the world

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Route info in unit tooltips | `unitTooltip` | on | on, off | Hovering a turn-in NPC or a mob you need shows which stop it is and what it is needed for. |
| Icons on nameplates | `nameplateIcons` | on | on, off | A small icon over the nameplates of mobs the route's objectives need and of the next turn-in NPC. Needs nameplates turned on. |

## Alerts

Messages and sounds as you go, and a summary at the end. In game: `/qr config alerts`.

### Alerts: Alert me when

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| I reach a stop or its flight master | `alertArrival` | on | on, off | A message on screen, such as "Turn in 3 quests to Marshal Dughan". |
| An objective is done | `alertObjective` | on | on, off |  |
| A re-plan changes the next stop | `alertNext` | on | on, off |  |
| The route is done | `alertComplete` | on | on, off |  |

### Alerts: How alerts look

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Show alerts in the middle of the screen | `alertBanner` | on | on, off | Off: alerts go to chat only. |
| Play a sound with alerts | `alertSound` | on | on, off |  |

### Alerts: When the route is done

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Summary in chat | `summary` | on | on, off | Quests turned in, XP and money earned, and how long it took compared with the plan. |

## Auto turn-in

What happens when you talk to a quest finisher. In game: `/qr config turnin`.

### Auto turn-in: Turning in

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Auto turn-in when you talk to a finisher | `autoTurnIn` | on | on, off |  |
| Which quests | `autoTurnInScope` | `route` | `route`: Only quests in the route<br>`any`: Any completed quest | *Used only while "Auto turn-in when you talk to a finisher" is on.* |
| Hold to skip automation | `skipModifier` | `shift` | `shift`: Shift<br>`ctrl`: Ctrl<br>`alt`: Alt<br>`none`: None | *Used only while "Auto turn-in when you talk to a finisher" is on.* |
| Warn if Questie's auto-complete is also on | `questieWarn` | on | on, off | *Used only while "Auto turn-in when you talk to a finisher" is on.* |

### Auto turn-in: Rewards

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Reward choice | `rewardRule` | `vendor` | `vendor`: Highest sell price<br>`upgrade`: Item-level upgrade, else sell price<br>`manual`: I choose (stop at rewards) | *Used only while "Auto turn-in when you talk to a finisher" is on.* |

## Experiments

New features still being tried out. Each is off until you turn it on, and may change, misbehave or go away in a later version. In game: `/qr config experiments`.

### Experiments: All experiments

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Allow experiments | `experiments` | on | on, off | Off switches every experiment below off at once, whatever its own setting says. |

### Experiments: Turn experiments on or off

| Setting | Key | Default | Values | What it does |
|---|---|---|---|---|
| Pick Along the way quests by XP | `xpWeighting` | off | on, off | Along the way only: open quests are compared by the XP they give for their time. Within your detour limit a quest joins unless it gives under half the average of your open quests; beyond it, up to 15 minutes, only if it beats the average. XP counts the reward, the kills and the quests it leads to; time counts the travel it adds and doing its objectives. The route's order is still the fastest way round, and turn-ins and goal quests are always included. With nothing to compare, or no XP, the detour limit decides as usual. *Used only while "Allow experiments" is on.* |

<!-- END GENERATED -->

## See also

- [Configuration](configuration.md): the options panel, profiles, resetting
- [Commands and key bindings](commands.md)
