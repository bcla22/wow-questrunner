<p align="center">
  <img src="questrunner.jpg" alt="QuestRunner" width="160">
</p>

# QuestRunner documentation

QuestRunner is a World of Warcraft addon for **WoW Forever** that plans the fastest route through
your quest log. It covers the objectives of quests you have open and the quests you're ready to
turn in. It counts flight paths, boats, zeppelins and your hearthstone, draws the route on your
maps, guides you stop by stop, and turns quests in when you reach the NPC.

This is the full guide, also readable with search at
[bcla22.github.io/wow-questrunner](https://bcla22.github.io/wow-questrunner/). The [project README](../README.md) has the short version.

## Start here

**Playing with QuestRunner?** Read [Installation](installation.md), then
[Getting started](getting-started.md). Come back to the pages below when you want to know how
something works or how to change it.

**Contributing?** Read [How it works](how-it-works.md) and [Development](development.md), and
[AGENTS.md](../AGENTS.md) before changing code.

## Using QuestRunner

| Page | What's in it |
|---|---|
| [Installation](installation.md) | Requirements, installing, updating, where settings are saved |
| [Getting started](getting-started.md) | Your first route, and the two things to do once per character |
| [Route planning](route-planning.md) | What goes into the route, objectives modes, skipping quests, questing in a zone, preparing for a dungeon, when it re-plans |
| [Travel](travel.md) | Flights, boats and zeppelins, the hearthstone, ground speed |
| [Tracker](tracker.md) | Every part of the tracker, its clicks and menus, and the notes about quests left out |
| [Maps and minimap](maps.md) | The route on the world map, OpenMap, minimap, minimap button, flight master map |
| [Guidance](guidance.md) | The arrow, target key, quest item button, soft targeting, tooltips and nameplates |
| [Alerts](alerts.md) | On-screen messages, sounds and the run summary |
| [Auto turn-in](auto-turn-in.md) | Turning in at the finisher, which quests, and reward choice |

## Reference

| Page | What's in it |
|---|---|
| [Commands and key bindings](commands.md) | Every `/qr` command, key binding and mouse shortcut |
| [Configuration](configuration.md) | The options panel, settings from chat, per-character settings, experiments, resetting |
| [Settings reference](settings-reference.md) | Every setting with its key, default and allowed values (generated from the code) |
| [FAQ](faq.md) | Short answers to the questions players ask most |
| [Troubleshooting](troubleshooting.md) | No route, missing quests, reading `/qr debug`, known limitations, reporting a problem |

## Contributing

| Page | What's in it |
|---|---|
| [How it works](how-it-works.md) | The planning pipeline, which module does what, internal messages |
| [How the solver works](route-solver.md) | The routing problem, Held-Karp and the heuristic, how travel is priced |
| [Where the quest data comes from](quest-data.md) | Reading Questie at runtime, the data tables, flight and boat data |
| [Architecture](architecture.md) | Namespace, load order, error containment, settings, WoW Forever quirks |
| [Development](development.md) | Setup, make targets, tests, deploying, keeping these docs current |
| [Releasing](releasing.md) | Cutting a release on GitHub, CurseForge, local packaging |

## Help

Found a bug or a wrong route? See
[Troubleshooting: reporting a problem](troubleshooting.md#reporting-a-problem), or open an issue
on [GitHub](https://github.com/bcla22/wow-questrunner/issues).
