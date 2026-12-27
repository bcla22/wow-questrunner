<p align="center">
  <img src="docs/questrunner.jpg" alt="QuestRunner" width="200">
</p>

<h1 align="center">QuestRunner</h1>

<p align="center"><b>Finish quests faster: one optimized route for every objective and turn-in.</b></p>

<p align="center">
  <a href="https://github.com/bcla22/wow-questrunner/actions/workflows/ci.yml"><img src="https://github.com/bcla22/wow-questrunner/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
  <a href="https://github.com/bcla22/wow-questrunner/releases/latest"><img src="https://img.shields.io/github/v/release/bcla22/wow-questrunner" alt="Latest release"></a>
  <a href="https://www.curseforge.com/projects/1839136"><img src="https://img.shields.io/curseforge/dt/1839136?logo=curseforge&label=CurseForge%20downloads" alt="CurseForge downloads"></a>
  <a href="https://bcla22.github.io/wow-questrunner/"><img src="https://img.shields.io/badge/docs-online-blue" alt="Documentation"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--or--later-blue" alt="License: GPL-3.0-or-later"></a>
</p>

<p align="center"><b><a href="https://www.curseforge.com/projects/1839136">Install from CurseForge</a></b> · <a href="https://bcla22.github.io/wow-questrunner/">Documentation</a> · <a href="https://github.com/bcla22/wow-questrunner/issues">Report a problem</a></p>

A World of Warcraft addon for **WoW Forever**. It reads your quest log and plans the fastest
route through it: the objectives of the quests you still have open and the quests you're ready
to turn in. It counts flight paths, boats, zeppelins and your hearthstone, draws the route on
your maps, guides you stop by stop, and turns the quests in when you reach the NPC.

## Installation

<table>
<tr>
  <td width="33%" align="center" valign="top">
    <a href="https://www.curseforge.com/projects/1839136"><img src="docs/icons/install-app.svg" width="32" height="32" alt=""><br><strong>CurseForge app</strong></a>
    <p>Installs Questie too, and keeps both up to date.</p>
    <a href="https://www.curseforge.com/projects/1839136"><strong>Install →</strong></a>
  </td>
  <td width="33%" align="center" valign="top">
    <a href="https://github.com/bcla22/wow-questrunner/releases/latest"><img src="docs/icons/install-zip.svg" width="32" height="32" alt=""><br><strong>Manual download</strong></a>
    <p>Get Questie too, then copy one folder into your AddOns.</p>
    <a href="https://github.com/bcla22/wow-questrunner/releases/latest"><strong>Get the latest zip →</strong></a>
  </td>
  <td width="33%" align="center" valign="top">
    <a href="https://bcla22.github.io/wow-questrunner/getting-started.html"><img src="docs/icons/install-guide.svg" width="32" height="32" alt=""><br><strong>Getting started</strong></a>
    <p>Set up flights and your hearthstone, then follow your first route.</p>
    <a href="https://bcla22.github.io/wow-questrunner/getting-started.html"><strong>Read the guide →</strong></a>
  </td>
</tr>
</table>

QuestRunner needs **WoW Forever** and **[Questie](https://www.curseforge.com/wow/addons/questie)**
(see [Requirements](#requirements)). The CurseForge app installs Questie for you.

**Installing by hand:** install Questie, then copy the `QuestRunner` folder from the zip into
`World of Warcraft/_forever_/Interface/AddOns/`.

Then, once per character: **open any flight master on each continent** (the game only tells an
addon your flight points while a flight map is open) and **bind your hearthstone or use it once**
(QuestRunner never guesses where it goes). After that the route uses both whenever they save time.

More in [Installation](https://bcla22.github.io/wow-questrunner/installation.html).

## What it does

- **Plans one route for your whole quest log.** Kills, items, objects, places to explore and
  turn-ins go into one order with the least total travel time, starting where you stand. By
  default open quests join when they're on the way (adding at most 3 minutes each); you can also
  route every open quest, or turn-ins only. It re-plans as you go: when a quest becomes ready, you
  accept one, you land from a flight, and so on.
- **Counts every way to travel.** Each leg is priced in seconds: running, flight paths (several
  hops if needed), boats and zeppelins, the Deeprun Tram, the Darnassus portal, and your hearthstone when it saves time. With
  [Shortest Path Forever](https://www.curseforge.com/projects/1708599) installed, walks are
  measured around mountains and walls instead of in straight lines.
- **Shows you the way.** Numbered pins and a route line on the world map (OpenMap's stitched map
  too) and the minimap, the planned flight highlighted on the flight master's map, an arrow to
  the next stop (TomTom's, when installed), and a tracker that says what to do next: "Fly
  Stormwind to Lakeshire", "Kill Murloc Forager 4/10".
- **Turns quests in for you.** Talk to the finisher and the route's quests are completed and a
  reward picked: highest sell price, an item-level upgrade, or your own choice. Hold Shift to do
  it yourself.
- **Quests a zone for you.** Pick a zone (or the one you're in) and the route also picks up its
  quests in your level range, does them and hands them in, follow-ups included.
- **Prepares you for dungeons.** Pick one or more dungeons and the route also picks up every quest
  for them you can take, does the quests that lead to them, and ends at their entrances.

Every feature can be switched off on its own in `/qr config`. The
[full documentation](https://bcla22.github.io/wow-questrunner/) covers each one: [route planning](docs/route-planning.md),
[travel](docs/travel.md), the [tracker](docs/tracker.md), [maps and minimap](docs/maps.md),
[guidance](docs/guidance.md), [alerts](docs/alerts.md) and [auto turn-in](docs/auto-turn-in.md).

## Requirements

- **WoW Forever** (interface 16001). Other Classic and Retail clients are not supported.
- **[Questie](https://www.curseforge.com/wow/addons/questie)**, with the QuestieDB database it
  comes with. QuestRunner reads its quest, NPC and objective data from Questie while you play, so
  updating Questie also updates QuestRunner's data. Without Questie, QuestRunner tells you so in
  chat and plans nothing.
- **Optional:** [TomTom](https://www.curseforge.com/wow/addons/tomtom) for its arrow. OpenMap
  for its stitched map and the flight points it has recorded for your character.
  [Shortest Path Forever](https://www.curseforge.com/projects/1708599) for real walking distances
  and paths around mountains.

QuestRunner's own text is in English only.

## Using it

The route plans itself from your quest log. Follow the arrow or the tracker, do each objective,
talk to each finisher. A few commands worth knowing:

| Command | What it does |
|---|---|
| `/qr` | Turn QuestRunner on or off |
| `/qr objectives [off\|along\|all]` | Turn-ins only, open quests on the way (the default), or every open quest |
| `/qr zone here` | Quest in the zone you're in |
| `/qr dungeon <name>` | Prepare for a dungeon |
| `/qr config` | Open the settings |
| `/qr debug` | Print the route and why anything was left out |

Right-click the tracker's title, a stop or a map pin for menus (go here next, skip, announce the
route to your group). [Commands and key bindings](docs/commands.md) lists every shortcut, and
[Troubleshooting](docs/troubleshooting.md) helps when no route appears or a quest is missing.

## How it works

```mermaid
flowchart LR
    QL["Quest log<br>ready and open quests"] --> SO["Stops and objectives<br>finishers, spawn areas"]
    QD[("Questie's data<br>read at runtime")] -.-> SO
    SO --> SV["Solver<br>visiting order"]
    TR["Travel costs<br>flights, boats, hearth,<br>walking"] --> SV
    SV --> RO["Route"]
    RO --> UI["World map, minimap,<br>tracker, arrow, alerts"]
    RO --> TI["Auto turn-in"]
```

1. **Quest log → stops.** Each ready quest becomes a stop at its finisher; each unfinished
   objective becomes a stop at the areas where it can be done (spawns grouped into areas, up to
   five per objective). Every stop keeps several **candidate positions**, and choosing between
   them is part of the problem. QuestRunner ships no quest data: it reads Questie's database in
   game ([why](docs/quest-data.md)).
2. **Travel costs.** A cost function prices any leg in seconds: walking straight there, or walking
   to one of the 6 nearest flight points or docks, travelling the network, and walking on. The
   fastest time between every pair of network nodes is precomputed once (all-pairs shortest
   paths over flights, boats and zeppelins). The hearthstone is a one-time jump with a fixed
   cost. With Shortest Path Forever installed, measured walking distances replace the straight
   lines and the route is refined in the background.
3. **Solver.** The problem is an asymmetric travelling-salesman *path* with a choice of location
   per stop (a generalised TSP), an optional one-time hearthstone jump, and precedence
   constraints (each quest's turn-in after its objectives). It's NP-hard, so
   [`Core/Solver.lua`](QuestRunner/Core/Solver.lua) picks between two methods:
   - **Exact, Held-Karp** dynamic programming over (visited set, current candidate, hearth
     used), for up to 16 stops while the work stays under 2 million relaxations, keeping each
     stop's 4 candidates nearest the player.
   - **Heuristic** for bigger routes: nearest-neighbour starts, improved by 2-opt and relocate
     moves. Every order is scored *exactly* for candidate choice and hearth placement by a small
     dynamic program along it, and a move only re-scores the part of the order it changed.
4. **Route.** The solver runs in a coroutine with a 4 ms per-frame budget, so a big solve
   spreads over frames and never freezes the game. The finished route is published as one
   message; the tracker, maps, arrow, alerts and auto turn-in each listen for it and never reach
   into the planner.

The solver is pure Lua with no game API calls, so it's tested outside the game.
[How it works](docs/how-it-works.md), [How the solver works](docs/route-solver.md) and
[Architecture](docs/architecture.md) go into the details.

### How it's tested

| Layer | What it checks |
|---|---|
| **Solver tests** ([`tests/test_solver.lua`](tests/test_solver.lua)) | The exact solver against brute force on random small inputs (with candidates, hearth, fixed first stop, precedence), and the heuristic against the exact optimum. On 30 seeded random 9-stop inputs the heuristic's worst route is 1.087× the optimum (the test fails above 1.15); on 40 small inputs with random precedence it matches brute force. |
| **Util tests** ([`tests/test_util.lua`](tests/test_util.lua)) | Text formatting, next-action sentences, route change detection, dashed-line geometry |
| **End to end** ([`tests/test_addon.lua`](tests/test_addon.lua), [`tests/wow_mock.lua`](tests/wow_mock.lua)) | Loads every addon file in `.toc` order into a mock WoW client with a fake Questie and invented data, and plays a whole session: login, planning, the tracker and its modes, menus, map drawing, tooltips, nameplates, the item button in combat, alerts, turn-ins and the summary. The mock errors on any widget method it doesn't know. |
| **Lint and docs** | luacheck over the addon and tests; the [settings reference](docs/settings-reference.md) is generated from the code, and every link and anchor in the docs is checked. |

CI runs all of it on every push to `main` and every pull request, and `main` requires it to pass.
Releases are automated: a Release workflow opens a version-bump pull request, and merging it tags
the release, builds and verifies the zip, writes the release notes from
[Conventional Commits](https://www.conventionalcommits.org/), and publishes to GitHub Releases
and CurseForge. See [Development](docs/development.md) and [Releasing](docs/releasing.md).

The tests can't show real game behaviour, textures or layout, so every change is also checked in
game.

## Contributing

Bug reports and pull requests are welcome on
[GitHub](https://github.com/bcla22/wow-questrunner/issues). For a wrong or missing quest, NPC or
flight point, say which quest or place it is, your faction, your Questie version, and include
`/qr debug`. A wrong spawn or finisher usually comes from Questie's data and belongs in
[Questie's issues](https://github.com/Questie/Questie/issues).

```sh
git clone https://github.com/bcla22/wow-questrunner.git
cd wow-questrunner
python3 -m venv .venv && .venv/bin/pip install lupa    # for make test and make docs
make test       # syntax, solver and Util tests, end-to-end run in a mock client, docs check
make deploy     # copy the addon into the game's AddOns folder, then /reload in game
```

[Development](docs/development.md) covers setup, the tests and deploying. Coding agents and new
contributors should read [AGENTS.md](AGENTS.md).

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
