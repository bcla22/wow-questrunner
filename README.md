<p align="center">
  <img src="docs/questrunner.jpg" alt="QuestRunner" width="240">
</p>

<h1 align="center">QuestRunner</h1>

<p align="center"><b>Finish quests faster: one optimized route for every objective and turn-in.</b></p>

A World of Warcraft addon for **WoW Forever** that plans the fastest route through your quest
log: the objectives of quests you still have open and the quests you're ready to turn in. It
counts flight paths, boats, zeppelins and your hearthstone, draws the route on your maps, guides
you stop by stop and turns quests in when you reach the NPC.

**[Download from CurseForge](https://www.curseforge.com/projects/1839136)** (or install it with the CurseForge app, see
[Installation](#installation)).

**[Read the full documentation](docs/README.md)**: every feature, every setting, troubleshooting,
and how it works inside.

## Features

- **Route planning.** Every stop goes into one route ordered for the shortest total travel time:
  the kills, items, objects and explore spots your open quests need, and the NPCs or objects that
  finish your ready quests. Each quest's turn-in comes after its objectives. By default
  objectives join when they add only a few minutes of travel; you can also route every open
  quest, or turn-ins only. The planner counts flight paths, boats, zeppelins and your hearthstone.
- **Dungeon prep.** Pick one or more dungeons and the route also takes you to pick up every quest
  for them you can take, does the quests that lead to them, and ends at their entrances, in the
  order you picked them or the fastest one.
- **Map drawing.** Numbered pins and a route line appear on the world map, including OpenMap's
  stitched map, and on the minimap. The planned flight is highlighted on the flight master's map.
- **Guidance.** A resizable tracker lists the stops in order with travel times (or distances)
  and each quest's XP and money, with a line under the title that says what to do next ("Fly
  Stormwind to Lakeshire", "Kill Murloc Forager 4/10"). An arrow points to the next stop (TomTom's
  arrow when installed), and key bindings target the next NPC and use the next stop's quest item.
- **Alerts.** A message and a sound when you reach a stop or its flight master, finish an
  objective, or the next stop changes after a re-plan, and a summary when the route is done
  (quests, XP, money, time taken against the plan).
- **On the map and in the world.** Flights and boats are drawn dashed, later legs fade, and the
  next objective's spawn points show as dots on the world map and minimap. Unit tooltips and
  nameplates mark the next turn-in NPC and the mobs your objectives need.
- **Menus.** Right-click the tracker's title, a stop or a map pin to skip a stop for now, go
  there next, show it on the map, switch the objectives mode or compact mode, or announce the
  route to your group. A minimap button (and a data broker entry, when one is installed) shows
  progress and the time left.
- **Auto turn-in.** When you talk to a finisher, QuestRunner completes the route's quests and
  picks a reward: highest sell price, an item-level upgrade, or your own choice.

Every feature can be switched off on its own in `/qr config`. See
[Configuration](docs/configuration.md) and the [settings reference](docs/settings-reference.md).

## Requirements

- **WoW Forever** (interface 16001).
- **[Questie](https://www.curseforge.com/wow/addons/questie)**, with the QuestieDB database it
  comes with. QuestRunner reads its quest, NPC and objective data from Questie while you play, so
  updating Questie also updates QuestRunner's data. Without Questie, QuestRunner tells you so in
  chat and plans nothing.
- **Optional:** [TomTom](https://www.curseforge.com/wow/addons/tomtom) for its arrow. OpenMap
  for its stitched map and the flight points it has recorded for your character.
  [Shortest Path Forever](https://www.curseforge.com/projects/1708599) for real walking distances
  and paths around mountains (a setting turns it off).

## Installation

**With the CurseForge app:** open [QuestRunner on CurseForge](https://www.curseforge.com/projects/1839136) and click Install, or
search for QuestRunner under World of Warcraft (WoW Forever) in the app and install it. The app installs Questie for you too, and keeps both up to date.

**By hand:**

1. Download the latest `QuestRunner-X.Y.Z.zip` from [CurseForge](https://www.curseforge.com/projects/1839136) (Files tab) or from the
   [Releases](https://github.com/bcla22/wow-questrunner/releases) page.
2. Extract it and copy the `QuestRunner` folder into
   `World of Warcraft/_forever_/Interface/AddOns/`. Install Questie the same way if you don't
   have it.
3. Start the game, or `/reload` if it's running, and check that QuestRunner is enabled in the
   AddOns list.

Your settings are kept in the game's `WTF` folder, so updating never resets them. More in
[Installation](docs/installation.md).

## Usage

The route plans itself from your quest log and updates as you make progress. Follow the arrow or
the tracker, complete each objective, talk to each finisher, and the quests are turned in for you.

| Command | What it does |
|---|---|
| `/qr`, `/qr on`, `/qr off` | Toggle the addon, or turn it on or off |
| `/qr plan` | Re-plan the route now |
| `/qr list` | Show or hide the tracker |
| `/qr dungeon [name\|remove name\|off]` | Prepare for dungeons: list them, add one, take one off, or stop |
| `/qr objectives [off\|along\|all]` | Choose whether open quest objectives join the route |
| `/qr config [page]` | Open the settings (Options > AddOns > QuestRunner). Pages: `route`, `tracker`, `map`, `guidance`, `alerts`, `turnin` |
| `/qr set <key> <value>`, `/qr get [key\|page]` | Change or list settings from chat |
| `/qr reset` | Restore the default settings |
| `/qr debug` | Print the route, the travel plan and why anything was left out |
| `/qr tips` | Show the getting-started tips again |
| `/qr unskip` | Bring back the quests you skipped from a menu |
| `/qr announce` | Post the route to party or raid chat |

**Key bindings** (Key Bindings > AddOns > QuestRunner): target the next turn-in NPC, use the quest
item for the next stop, re-plan the route, show or hide the tracker.

**Tracker:** drag the title to move it and click it to collapse. Click a stop to go there next,
right-click it or the title for a menu, and hover a stop to see why the route goes that way. Drag
the corner grip to resize, and right-click the grip to reset the size. Compact mode (in the menu)
shows only the next three stops.

Hover a quest for its objectives and progress, its quest text, who takes it and its rewards; click
it to open it in the quest log, or right-click to skip just that quest. The notes at the bottom
explain quests the route had to leave out (unticked, not in the data, unreachable) and clicking one
offers the fix, such as ticking the quest again.

**Skipping a quest:** untick it in the world map's quest list to leave it out of the route until
you tick it again, or right-click its stop and choose Skip to leave it out until you restore it
(or `/reload`).

**Skipping auto turn-in:** hold Shift (configurable) while opening an NPC.

The [user guide](docs/README.md#using-questrunner) covers each of these in detail, and
[Commands and key bindings](docs/commands.md) lists every shortcut.

## Known limitations

These come from what the game lets an addon see.

- **Flight points.** The game only reveals which flight points you know while a flight master's
  map is open, and only for that continent. Open any flight master once per continent and the
  route uses your flight points from then on. OpenMap's records are imported at login.
- **Hearthstone.** Your hearth location is learned when you bind at an innkeeper or arrive by
  hearthstone. It is never guessed.
- **Ground travel.** Distances are straight lines. The "Ground path factor" setting (default 1.3)
  makes up for paths that wind around mountains. With Shortest Path Forever installed, walks are
  measured along its walking maps instead, and the map line and arrow follow the way round.

If something isn't working, see [Troubleshooting](docs/troubleshooting.md).

## How it works

Each leg of the route is priced in seconds, by any mix of running, flights, boats and zeppelins,
and the hearthstone. Short routes are ordered exactly with Held–Karp, and longer ones with
nearest-neighbour starts improved by 2-opt and relocate moves, spread over frames so the game
never stalls. See [How it works](docs/how-it-works.md) and
[How the solver works](docs/route-solver.md).

## Development

```sh
git clone https://github.com/bcla22/wow-questrunner.git
cd wow-questrunner
python3 -m venv .venv && .venv/bin/pip install lupa    # only needed for make test and make docs

make deploy     # copy the addon folder into the game's AddOns folder, then /reload in game
make test       # syntax check, solver and Util tests, end-to-end run in a mock client, docs check
make help       # every target
```

[Development](docs/development.md) covers setup, the tests and deploying.
[Where the quest data comes from](docs/quest-data.md) explains why QuestRunner ships no quest
data and reads it from Questie instead. [Releasing](docs/releasing.md) covers cutting a release.
Coding agents and new contributors should read [AGENTS.md](AGENTS.md).

## Contributing

Bug reports and pull requests are welcome on
[GitHub](https://github.com/bcla22/wow-questrunner/issues). For a wrong or missing quest, NPC or
flight point, say which quest or place it is, your faction and your Questie version. Quest, NPC
and spawn data comes from Questie, so a wrong spawn or finisher usually belongs in
[Questie's issues](https://github.com/Questie/Questie/issues). Run `make test` before opening a pull
request, and say what you checked in game: the tests run in a mock client and can't show real API
behaviour.

## Credits

- Quest, NPC, object and objective data: read at runtime from
  [Questie](https://github.com/Questie/Questie)'s QuestieDB database. QuestRunner does not ship
  any of it.
- Flight network and boat/zeppelin routes: OpenMap's data (MIT, see `QuestRunner/NOTICE.md`).
- Walking distances and paths around terrain: asked at runtime from
  [Shortest Path Forever](https://github.com/cjber/shortest-path-forever)'s public API, when it is
  installed. QuestRunner does not ship any of its code or data.
- [HereBeDragons](https://github.com/Nevcairiel/HereBeDragons) by Nevcairiel, from Questie's
  private copy. Also LibStub (public domain) and CallbackHandler-1.0 (Ace3).
- Auto turn-in follows the flow and safety lists of Questie's AutoQuesting.

## License

Copyright (C) 2026 the QuestRunner contributors

QuestRunner is free software: you can redistribute it and/or modify it under the terms of the
GNU General Public License as published by the Free Software Foundation, either version 3 of the
License, or (at your option) any later version. It is distributed in the hope that it will be
useful, but WITHOUT ANY WARRANTY; see [LICENSE](LICENSE) for the full text.

QuestRunner does not include Questie's database; it reads it from your Questie install. The
bundled flight and boat data in `QuestRunner/Data/` comes from OpenMap under the MIT license.
Bundled libraries keep their own licenses. [QuestRunner/NOTICE.md](QuestRunner/NOTICE.md) lists
every third-party part and its terms.
