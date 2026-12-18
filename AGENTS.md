# AGENTS.md

Guidance for coding agents (and humans) working on QuestRunner. Read this before changing code.
[README.md](README.md) covers what the addon does for players, [docs/](docs/README.md) is the full
guide for players and contributors, and [tools/README.md](tools/README.md) covers the scripts.

## What this is

QuestRunner is a World of Warcraft addon for **WoW Forever**. It collects the objectives of open
quests and the quests ready to turn in, orders them into the fastest route (counting flights,
boats/zeppelins and the hearthstone), draws it on the world map and minimap, guides the player
with a tracker and arrow, and turns quests in automatically.

It is plain Lua 5.1 running inside the game client, with no build step: the game loads the
`.lua` files listed in `QuestRunner/QuestRunner.toc`, in that order. A new file must be added to
the `.toc` or it isn't loaded. `QuestRunner/` is what ships; `docs/`, `tests/` and `tools/` don't.

## WoW Forever: what's unusual about the target client

WoW Forever is not one of the standard Classic or Retail flavours, and most mistakes come from
assuming it is.

- **Interface 16001**, client build `1.60.x`. Every `.toc` must say `## Interface: 16001`.
- **Engine and API are Retail-era; content and maps are Classic.** Forever reports Retail's
  `WOW_PROJECT_ID`, but its map hierarchy, zones and instance transforms are Classic ones. Detect
  Forever by interface range (`16000 <= interface < 17000`), never by `WOW_PROJECT_ID`.
- **Both API generations exist side by side.** Some legacy globals (`GetQuestLogTitle`,
  `GetQuestReward`, `GetNumQuestChoices`, ...) live alongside `C_QuestLog`, `C_GossipInfo`,
  `C_Container`, `C_AddOns` and friends. Code feature-detects instead of assuming:
  `if C_QuestLog and C_QuestLog.GetInfo then ... elseif GetQuestLogTitle then ... end`. Keep that
  pattern, and don't delete a fallback because one branch works on your machine.
- **Secret values.** Some unit data (for example `UnitGUID` in certain contexts) can come back as
  a Retail-style "secret value". Guard with `if issecretvalue and issecretvalue(v) then ... end`
  before comparing or parsing it (see `Auto/TurnIn.lua`). Unit numbers such as `GetUnitSpeed` and
  `GetPlayerFacing` can be secret too: read them through `ns.Plain(v)`, which gives nil for a secret.
- **Unknown events error.** `RegisterEvent` with an event the client doesn't have raises an
  error. Always register through `ns.RegisterEvent`, which skips unknown events quietly.
- **Protected actions.** Targeting needs a hardware event and can't change in combat. The
  "target next" key is a `SecureActionButtonTemplate` macro button whose macro is only rewritten
  outside `InCombatLockdown()` (`UI/TargetButton.lua`). Never call protected functions from
  timers or event handlers.
- **Taint.** Calling Blizzard's Lua functions that store state (`OpenWorldMap`,
  `WorldMapFrame:SetMapID`, `QuestMapFrame_OpenToQuestDetails`) taints that state for the session, and
  the objective tracker shares some of it: it then errors on secret auras, blaming QuestRunner. Go
  through a `C_*` function that makes the client fire an event instead (`UICommon.OpenMap`). Don't add
  messages to `RaidWarningFrame` either (an Edit Mode frame): alerts have their own frame.
- **Coordinates.** Data is stored per `uiMapID` as 0–100 map percentages. It is converted to
  world coordinates (yards plus a continent/instance id) with HereBeDragons, and the solver and
  travel costs work in world yards.

You cannot run the game client here. Anything that touches the WoW API can only be verified
in game by the user. Say so instead of claiming an in-game change works.

## Architecture

The module map is in [docs/development.md](docs/development.md#repository-layout) and the design in
[docs/architecture.md](docs/architecture.md). The rules:

- **One namespace.** Every file starts with `local ADDON, ns = ...` (or `local _, ns = ...`) and
  attaches its module to `ns` (`ns.Route`, `ns.Flights`, ...). `_G.QuestRunner = ns` exists only
  for `/dump` debugging. Don't add other globals. The exceptions the game requires are the
  SavedVariables, bindings and slash commands, listed in `.luacheckrc`'s `globals` (luacheck fails
  on any other), and named frames.
- **Internal messages.** Modules talk through `ns.On(msg, fn)` / `ns.Fire(msg, ...)`. The
  messages are `INIT`, `LOGIN`, `SETTING_CHANGED` (key, value; `"*"` means everything may have
  changed), `ROUTE_UPDATED` (route or nil; a replacing route carries `.change`),
  `PROGRESS_UPDATED`, `OBJECTIVE_DONE`, `ROUTE_COMPLETE`, `FLIGHTS_CHANGED`,
  `FLIGHT_MASTERS_READY`, `FLIGHT_STARTED`, `FLIGHT_LANDED`, `HEARTH_USED`, `WALKS_UPDATED`,
  `DATA_READY`, `GOAL_CHANGED` (`"changed"|"cleared"|"ready"`, state) and `DUNGEONS_READY`. UI
  modules listen for `ROUTE_UPDATED` and never call the planner's internals.
- **Errors are contained.** Register events through `ns.RegisterEvent` (`ns.RegisterPlayerEvent`
  for `UNIT_*` events about the player) and listeners through `ns.On`, which run under `xpcall`.
  Timers go through `ns.After` / `ns.NewTicker` (not bare `C_Timer`), hooks and widget scripts
  through `ns.Safe(fn)`, and `OnUpdate` scripts through `ns.SafeUpdate(fn)`.
- **Settings.** Every optional feature is a `def` (or an `experiment`) in `Core/Settings.lua`; the
  panel, `/qr set|get|config` and `docs/settings-reference.md` are generated from it. Read values
  with `S:Get(key)` and react to `SETTING_CHANGED` so changes apply without a reload.
- **Planner pipeline.** QuestLog → Stops / Objectives (looked up in QuestData) → Flights (cost
  function over the travel network) → Solver (ordering) → Route publishes `ROUTE_UPDATED`. A
  dungeon goal (`Core/Goal.lua`) or zone goal (`Core/Zone.lua`) adds pickup stops and forces its
  quests' objectives.
- **The solver is pure Lua.** `Core/Solver.lua` and `Core/Util.lua` call no game API, so their
  tests run under plain Lua 5.1.
- **Units.** Costs are seconds, distances world yards, speeds yards per second. The constants
  live at the top of `Core/Flights.lua` and `Core/Route.lua`.
- **Optional integrations** are detected at runtime and must stay optional: TomTom, OpenMap
  (stitched map and recorded flight points) and Shortest Path Forever (walking estimates and
  paths, behind the `walkingPaths` setting; only its query functions, never its guidance).
- **Questie is a required dependency.** QuestRunner ships **no** quest, NPC, object or objective
  data and must not start shipping any: Questie's database is not clearly licensed for
  redistribution. `Core/QuestData.lua` reads it in game. See [docs/quest-data.md](docs/quest-data.md).

## Rules for specific files

These load automatically in Claude Code from `.claude/rules/` when a matching file is opened.
Other agents: read the file before changing what it covers.

| Rule | Covers |
|---|---|
| [solver.md](.claude/rules/solver.md) | `Core/Solver.lua`, `Core/Util.lua` and their tests |
| [quest-data.md](.claude/rules/quest-data.md) | `Core/QuestData.lua`, `Goal.lua`, `Zone.lua`, `Auto/TurnIn.lua` |
| [settings.md](.claude/rules/settings.md) | `Core/Settings.lua`, `UI/SettingsPanel.lua` |
| [generated-data.md](.claude/rules/generated-data.md) | `QuestRunner/Data/` (generated, never hand-edited) |
| [libs.md](.claude/rules/libs.md) | `QuestRunner/Libs/` (private HereBeDragons), `NOTICE.md` |
| [tests.md](.claude/rules/tests.md) | `tests/` (the mock client and end-to-end scenario) |
| [docs.md](.claude/rules/docs.md) | `docs/` (the guide and documentation site) |

Step-by-step procedures are skills in `.claude/skills/`: `add-setting`, `add-event-handler`,
`verify-in-game`, `file-issue` and `release`.

## Commands

Run from the repository root; `make help` lists every target.

```sh
make test       # syntax, solver + Util tests, end-to-end run in a mock client, docs and locales checks
make check      # exactly what CI runs: luacheck, the client API check, make test, make book
make docs       # regenerate docs/settings-reference.md from Core/Settings.lua, check docs links
make locales    # regenerate Locales/enUS.lua from the L["..."] keys and Core/Settings.lua
make deploy     # copy QuestRunner/ into the game's AddOns folder (then /reload in game)
```

- Setup: `python3 -m venv .venv && .venv/bin/pip install lupa`. In a git worktree without its own
  `.venv`, `tools/check.sh` uses the main checkout's; for single targets pass
  `PYTHON=<main checkout>/.venv/bin/python`.
- `WOW_DIR` defaults to `/mnt/c/Program Files (x86)/World of Warcraft/_forever_` (WSL against a
  Windows install). It contains spaces: quote it everywhere.
- CI (`.github/workflows/ci.yml`, job `Lint and tests`, required by the `main` ruleset) runs the
  same steps as `tools/check.sh`; keep the two in step, and don't rename the job.
- A `.toc` version change on `main` **is** a release ([docs/releasing.md](docs/releasing.md)).
  Don't bump versions or run `make package` in a normal change.

## Working rules

- Run `make test` after any Lua change and report the result. In Claude Code, hooks in
  `.claude/settings.json` luacheck each Lua file as it is edited and run `make check` at the end of
  every turn that changed something, handing failures back: fix them before finishing.
- Extend the scenario in `tests/test_addon.lua` when you add a feature. Every event the addon
  registers must be fired in it, and a new widget method needs adding to `tests/wow_mock.lua`.
  Passing shows the code paths run and the logic is right, not real API behaviour.
- After a Lua change the user verifies in game with `make deploy` and `/reload`. Point out what
  to check in game.
- Target Lua 5.1 as WoW runs it. No `goto`, no integer division `//`, no `utf8` library. Use the
  WoW globals (`strjoin`, `tostringall`, `wipe`, `C_Timer`, ...) only outside the solver.
- `make check` fails on a global or `C_*` function the client doesn't have
  (`tools/check_api.py`). A deliberate, feature-detected fallback for other clients goes in
  `tests/api_fallbacks.txt` with the reason.
- Print to chat with `ns.Print` and debug output with `ns.Debug` (shown only with the `debug`
  setting on). Don't use bare `print`.
- Player-facing text is plain English and explains what to do. It goes through `ns.L` with the
  English sentence as the key (`L["no route."]`); text with values is one format string
  (`L["Fly %s to %s"]:format(a, b)`), never fragments joined with `..`. Run `make locales` after
  changing text. `ns.Debug` output and `/qr debug` stay English. See
  [docs/development.md](docs/development.md#translating).
- No logic on display text. Never compare or pattern-match text the player reads (it differs by
  client language): carry a code next to a reason, match units by the NPC id in their GUID
  (`ns.UnitNpcId`), flight points by taxi node id, and read objective text only for its digits
  (`Util.ObjectiveCounts`).
- Comment sparingly: say why (a client quirk, a unit, a constraint, heavy math, a data shape), not
  what the code already says. Behaviour is documented in `docs/`.
- Keep `docs/` current: a change players can see updates its page, an internal change the
  developer pages. Links between pages are relative with `.md`, and `make test` checks them.
- Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/) with a type
  of `feat`, `fix`, `docs`, `chore`, `refactor`, `test`, `ci` or `perf`. Only `feat`, `fix`,
  `perf` and breaking changes reach the release notes, so write those summaries for players, and
  always give them a scope naming the player-facing area: `tracker`, `nav` (arrow, TomTom), `map`,
  `minimap`, `route`, `travel` (flights, boats, hearth), `alerts`, `turnin`, `settings`, `units`,
  `target`, `item`, `commands` (`/qr`), `install` (dependencies, installing and updating). Use one
  of these when it fits, and add to this list when a new area appears.
- Code style: 4-space indents, `local` everything, module tables named after the file
  (`local Route = {}; ns.Route = Route`), cache hot globals as upvalues in hot paths.
- Only file an issue when the user asks; follow the `file-issue` skill
  (`.claude/skills/file-issue/SKILL.md`). Wrong NPC positions, spawns or quest finishers belong in
  Questie's issues.
