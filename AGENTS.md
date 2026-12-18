# AGENTS.md

Guidance for coding agents (and humans) working on QuestRunner. Read this before changing code.
[README.md](README.md) covers what the addon does for players, and [docs/](docs/README.md) is the
full guide for players and contributors. [tools/README.md](tools/README.md) covers the data,
docs and release scripts in detail.

## What this is

QuestRunner is a World of Warcraft addon for **WoW Forever**. It collects the objectives of open
quests in the player's log and the quests that are ready to turn in (the `objectives` setting
chooses between along-the-way objectives, the default, all open quests, or turn-ins only). It
orders them into the fastest route, counting flights, boats/zeppelins and the hearthstone, and draws that
route on the world map and minimap. A tracker and arrow guide the player, and quests are turned
in automatically when the player talks to the finisher.

It is plain Lua 5.1 running inside the game client. It has no build step: the game loads the
`.lua` files listed in the `.toc` directly.

## WoW Forever: what's unusual about the target client

WoW Forever is not one of the standard Classic or Retail flavours, and most mistakes come from
assuming it is.

- **Interface 16001**, client build `1.60.x`. Every `.toc` must say `## Interface: 16001`.
- **Engine and API are Retail-era; content and maps are Classic.** Forever reports Retail's
  `WOW_PROJECT_ID`, but its map hierarchy, zones and instance transforms are Classic ones. Detect
  Forever by interface range (`16000 <= interface < 17000`), never by `WOW_PROJECT_ID`. See the
  flag block at the top of `QuestRunner/Libs/HereBeDragons-2.0.lua`.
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

## Repository layout

```
QuestRunner/              the addon; this folder is what ships
  QuestRunner.toc         load order, SavedVariables, metadata (version is bumped by make package)
  Core/                   Init (namespace, events, messages), QuestData (quest data read live
                          from Questie), Settings, Util (pure text/geometry helpers), Solver,
                          QuestLog, XpRate (measured XP per minute), Stops, Objectives, Hearth, Flights (travel network + costs),
                          Walks (Shortest Path Forever's walking distances and paths, optional),
                          Goal (dungeon prep: pickups, chains, entrance), Zone (questing in a
                          zone: its pickups in a level range), Route (planner),
                          Slash (/qr, first-login tips)
  UI/                     Common (shared stop tooltip, next-action text, alerts output, colours, widget
                          pools), Menu (right-click menus), MapLines (world map), Minimap, Nav (arrow),
                          TargetButton, ItemButton (quest item), TrackerNotes, Tracker, TaxiMap (flight-map
                          highlight), Units (unit tooltips, nameplate icons), Broker (minimap
                          button, LibDataBroker), Alerts, Report (/qr report window),
                          SettingsPanel
  Auto/TurnIn.lua         auto turn-in and reward choice
  Locales/                Locale.lua (ns.L: translations keyed by the English text), enUS.lua
                          (GENERATED by make locales: every text to translate), <locale>.lua
  Data/                   GENERATED flight/boat data from OpenMap; do not hand-edit
  NOTICE.md               third-party parts and their licenses (ships with the addon)
  Libs/                   LibStub, CallbackHandler-1.0, private HereBeDragons (see below)
  Media/                  textures drawn by tools/make_textures.py
  Bindings.xml            key bindings
docs/                     the user and developer guide (Markdown, rendered on GitHub), README images;
                          settings-reference.md is partly generated by tools/build_docs.py
tests/test_solver.lua     solver tests, run outside the game through lupa
tests/test_util.lua       Core/Util.lua tests
tests/test_changelog.py   tools/changelog.py (release notes) tests, run by make test
tests/test_curseforge.py  tools/curseforge.py (CurseForge upload) tests, run by make test
tests/test_locales.py     tools/build_locales.py (locale files) tests, run by make test
tests/test_api_tools.py   tools/build_api.py, check_api.py and translations.py tests, run by make test
tests/forever_api.txt     the names WoW Forever's client has, captured in game (make api)
tests/api_fallbacks.txt   globals the addon reads on purpose that Forever lacks (feature-detected fallbacks)
tests/wow_mock.lua        a mock WoW client: widgets, events, timers, quest log, HBD stand-in
tests/test_addon.lua      loads the whole addon into the mock and plays a session end to end
tools/                    Python scripts; paths.py holds the repo and game paths
dist/  .venv/            local, untracked
```

## Architecture

- **One namespace.** Every file starts with `local ADDON, ns = ...` (or `local _, ns = ...`) and
  attaches its module to `ns` (`ns.Route`, `ns.Flights`, ...). `_G.QuestRunner = ns` exists only
  for `/dump` debugging. Don't add other globals. The exceptions the game requires are the
  SavedVariables, the binding functions (`QuestRunner_Replan`, `QuestRunner_ToggleList`) and
  named frames.
- **Load order is the `.toc` order.** Libs, then `Core/Init.lua`, then `Locales/Locale.lua` and the
  locale files, then `Data/*` and
  `Core/QuestData.lua`, then Core, UI, Auto, and `Core/Slash.lua` last. A new file must be added to the `.toc` or it isn't loaded.
  `make package` verifies that every file the `.toc` lists exists.
- **Internal messages.** Modules talk through `ns.On(msg, fn)` / `ns.Fire(msg, ...)`. The
  messages are `INIT`, `LOGIN`, `SETTING_CHANGED` (key, value; key `"*"` means everything may
  have changed), `ROUTE_UPDATED` (route or nil; a route that replaced another carries `.change`),
  `PROGRESS_UPDATED`, `OBJECTIVE_DONE` (progress entry), `ROUTE_COMPLETE` (run summary),
  `FLIGHTS_CHANGED`, `FLIGHT_MASTERS_READY` (the flight master scan finished), `FLIGHT_STARTED`,
  `FLIGHT_LANDED`, `HEARTH_USED`, `WALKS_UPDATED` (new
  walking paths, or a new bend for the arrow), `DATA_READY` (the
  quest data can be read), `GOAL_CHANGED` (event `"changed"|"cleared"|"ready"`, state; the dungeon
  goal or the zone goal) and `DUNGEONS_READY` (quests are indexed by dungeon and by zone). UI modules listen for `ROUTE_UPDATED`
  and never call the planner's internals.
- **Errors are contained.** Event handlers and message listeners run under `xpcall`, and errors
  are reported once per message to chat and to `geterrorhandler()`. Keep new handlers going
  through `ns.RegisterEvent` (`ns.RegisterPlayerEvent` for `UNIT_*` events about the player) and `ns.On` so one broken module can't break the rest. Timers go
  through `ns.After` / `ns.NewTicker` (not bare `C_Timer`), hooks and widget scripts through
  `ns.Safe(fn)`, and `OnUpdate` scripts through `ns.SafeUpdate(fn)`, which passes each distinct
  error to the error handler once instead of every frame.
- **Settings.** Every optional feature has a `def({...})` entry in `Core/Settings.lua` (key,
  type `bool|choice|number`, default, label, tip, and optionally `parent`), placed under a
  `page(...)` and `section(...)`. Pages are grouped by what the player is doing (route planning,
  tracker, map and minimap, guidance, alerts, auto turn-in), not by module; each is a sub-page
  under QuestRunner in the game's AddOns options. A `parent` setting is indented under that switch
  and greyed out while it is off, and must be on the same page. The settings panel and
  `/qr set|get|config` are generated from those entries, so a new setting needs only a `def`
  (plus `make docs`, which regenerates `docs/settings-reference.md` from them, and `make locales`
  for its text). Its text is English and is its own translation key. Read values with
  `S:Get(key)` / `S:On(key)`, and react to `SETTING_CHANGED` so changes apply live without a
  reload. Saved in `QuestRunnerDB` (account) and `QuestRunnerCharDB` (per character profile).
- **Experiments.** A feature that ships off for players to opt into is declared with
  `experiment({ key, label, tip })` on the Experiments page of `Core/Settings.lua` (an off-by-default
  bool under the `experiments` master switch) and read only with `S:Experiment(key)`; react to it
  with `S:Affects(changed, key)`. Graduating keeps the key and moves the `def` to its real page.
  See docs/architecture.md#experiments.
- **Planner pipeline.** QuestLog (what's ready or open) → Stops / Objectives (one stop per
  finisher or objective target, looked up in QuestData, which reads Questie's database, with candidate positions for every spawn) → Flights (cost
  function over the travel network) → Solver (ordering) → Route publishes `ROUTE_UPDATED`.
  A dungeon goal (`Core/Goal.lua`) adds pickup stops, forces its quests' objectives, and adds the
  entrance as a stop after every other one. A zone goal (`Core/Zone.lua`) adds pickup stops for a
  zone's quests in a level range and forces its quests' objectives.
  Route runs the solver in a coroutine on an `OnUpdate` frame with a per-frame time budget
  (`Solver.Yield`), so a big solve never freezes the client, and a time limit per solve
  (`Route.SOLVE_LIMIT_MS`). Each solve starts from the last route's order (`seed`).
- **The solver is pure Lua.** `Core/Solver.lua` (and `Core/Util.lua`) must not call any game
  API. That is what lets `tests/test_solver.lua` and `tests/test_util.lua` run them under plain
  Lua 5.1. Keep game-specific logic out of it and
  pass everything in through the input table (stops, candidates, `after` precedence lists,
  hearth, continent cost).
- **Units.** Costs are seconds, distances world yards, speeds yards per second. The constants
  live at the top of `Core/Flights.lua` and `Core/Route.lua`.
- **Optional integrations** are detected at runtime and must stay optional: TomTom
  (`UI/Nav.lua`), OpenMap's stitched map (`UI/MapLines.lua` via `OpenMapAPI`), OpenMap's
  recorded flight points (`OpenMapCharDB`, read in `Core/Flights.lua`) and Shortest Path
  Forever's walking estimates and paths (`ShortestPathForever.API`, `Core/Walks.lua`, behind the
  `walkingPaths` setting; only its query functions, never its guidance).
- **Questie is a required dependency** (`## Dependencies: Questie`). See below.

## Libraries

`Libs/HereBeDragons-*.lua` is a **private, modified copy** taken from Questie. It registers as
`ns.HBD` / `ns.HBDPins`, not through LibStub, so no other addon's copy can replace it. It carries
the Forever detection fix. Don't swap in upstream HereBeDragons or register it with LibStub.
LibStub and CallbackHandler-1.0 are stock.

## Quest data (from Questie, at runtime)

QuestRunner ships **no** quest, NPC, object or objective data, and must not start shipping any:
Questie's database is not clearly licensed for redistribution. `Core/QuestData.lua` reads it in
game instead:

- Through QuestieDB's public API (`Quest/Npc/Object/Item.Get`, `GetAllIds`, `ObjectiveFirst`,
  `Enum.npcFlags`), got at login from `GetLibQuestieDB(QuestData.CONTRACT, "QuestRunner")` and read
  once `Questie.API.RegisterOnReady` fires, so Questie's corrections are applied. Only a QuestieDB
  older than 1.1.12 (no `GetLibQuestieDB`) falls back to the `LibQuestieDB` global plus
  `RequireContract(QuestData.LEGACY_CONTRACT)`. Never read that global when `GetLibQuestieDB`
  exists: QuestieDB names addons that do in chat.
- Questie internals, feature-detected: `ZoneDB` (area id → uiMapID, dungeons and their
  entrances), `AutoQuesting.private` (auto turn-in blocklists) and `QuestieDB.IsDoable` (can the
  player take a quest, for the dungeon goal). Keep the checks when touching them.
- It exposes the tables the rest of the addon reads (`ns.Data.quests`, `npcs`, `objects`,
  `objectives`, `mobs`, `mobObjects`, `flightMasters`, `disallowedNPCs`, `disallowedQuests`,
  `questInfo`),
  filled on first lookup and cached for the session. Their shapes are in the file's header.
  Everything is nil until `QuestData.ready`, and `Route.Plan` waits for `DATA_READY`.
- Flight masters need a scan of every NPC; it runs a few ms per frame after login and is cached
  in `QuestRunnerDB.flightMasters`, keyed by QuestieDB version, locale and contract.
  A second scan indexes quests by dungeon (`zoneOrSort`) for the dungeon goal, cached in
  `QuestRunnerDB.dungeonQuests` the same way.
- Without Questie, or with an incompatible version, it prints one plain message and nothing is
  planned. `tests/test_addon.lua` has a fake Questie/QuestieDB with invented data; never copy
  real Questie data into the tests.

## Generated data

`QuestRunner/Data/Flights.lua` and `Transports.lua` are generated by `tools/build_data.py` from
OpenMap's files in the game's AddOns folder (`make flights`). Each starts with
`-- GENERATED ... Do not edit by hand.` and documents its table shape in its header. Fix data
problems in the generator, then regenerate.

## Commands

Run everything from the repository root.

```sh
make test       # syntax check, solver + Util tests, end-to-end addon run in a mock client,
                # release notes tests, docs and locales checks (needs lupa)
make coverage   # line coverage of QuestRunner/ by the Lua tests into build/coverage/ (needs lupa; slow)
make docs       # regenerate docs/settings-reference.md from Core/Settings.lua and check every docs link
make locales    # regenerate Locales/enUS.lua from the L["..."] keys and Core/Settings.lua, check translations
make translations / make translations-upload   # fetch translations from CurseForge into Locales/ / send it the texts
make api        # tests/forever_api.txt from an in-game /qr apidump (the client's API names)
make book       # build the documentation site (mdBook over docs/) into build/book/ and check its links
make lint       # luacheck over the addon and tests (config in .luacheckrc; needs luacheck)
make check      # exactly what CI runs: luacheck, the client API check, make test, make book (tools/check.sh)
make hooks      # turn on the pre-commit hook (.githooks/pre-commit runs make check on the staged tree)
make deploy     # rsync QuestRunner/ into $WOW_DIR/Interface/AddOns
make flights    # regenerate Data/Flights.lua and Data/Transports.lua from OpenMap
make textures   # redraw Media/*.png
make changelog  # preview the next release's notes (tools/changelog.py)
make package-dry / make package   # preview / build a release zip into dist/ (bumps the version)
```

- Setup: `python3 -m venv .venv && .venv/bin/pip install lupa`. The Makefile uses `.venv`
  automatically. The scripts need only the standard library, `lupa` excepted.
- `WOW_DIR` defaults to `/mnt/c/Program Files (x86)/World of Warcraft/_forever_` (development
  happens in WSL against a Windows install). The path contains spaces, so quote it everywhere.
- `make deploy` mirrors with `--delete` and refuses to write into a target folder that contains
  `.git`.
- CI (`.github/workflows/ci.yml`) runs luacheck and `make test` in one job on the cheap
  `ubuntu-slim` runner, on every push to `main` and every pull request. A global the game needs
  (SavedVariables, bindings, slash commands) must be added to `globals` in `.luacheckrc`, or
  luacheck fails on it.
- Releases: the Release workflow (`.github/workflows/release.yml`, started by hand with a
  patch/minor/major choice) opens a `release: vX.Y.Z` PR that bumps the `.toc` version. Merging it
  releases: `.github/workflows/publish.yml` runs when a push to `main` changes the `.toc`, and
  if the version has no tag it builds the zip with `tools/package.py --current`, then creates the
  tag and the GitHub Release, with notes from `tools/changelog.py`. A `.toc` version change is a
  release, so don't bump versions in a normal change.
- `make package` bumps the version and rewrites the `.toc`. Only run it when asked to cut
  a release locally.
- The same zip and notes are uploaded to CurseForge by the Publish workflow's `curseforge` job
  (`tools/curseforge.py`, configured by the `CURSEFORGE_*` secret and variables).
  CurseForge requires the zip to hold only addon folders: keep `QuestRunner/` its single
  top-level entry, and never add scripts or executables (`.bat`, `.exe`, `.ps1`) to it.
  `QuestRunner/NOTICE.md` must ship, and must list every bundled third-party file and its license.
- Repository rules live in `.github/rulesets/*.json`, a copy of the rulesets active on GitHub
  (Settings > Rules > Rulesets; a changed file is re-imported there by hand). The `main` ruleset requires the CI check
  named `Lint and tests`, so renaming that job in `ci.yml` blocks every merge until the ruleset is
  updated to match.

## Working rules

- Run `make test` after any Lua change and report the result. In Claude Code, a Stop hook
  (`.claude/settings.json`, `.claude/hooks/stop-check.sh`) runs `make check` at the end of every
  turn and hands failures back, so fix them before finishing. `tools/check.sh` must stay in step
  with `ci.yml`. Add solver tests in
  `tests/test_solver.lua` when you change `Core/Solver.lua`, and Util tests in
  `tests/test_util.lua` for `Core/Util.lua`.
- `tests/test_addon.lua` runs the real addon files against `tests/wow_mock.lua`. Extend the
  scenario when you add a feature. Every event the addon registers must be fired somewhere in it
  (a check at its end fails otherwise), so a new event handler needs a scenario that fires it and
  checks what it does. `make coverage` shows which lines no test runs. The mock errors on widget
  methods it doesn't know, so a new widget method the addon uses must be added there too. Passing it shows the code paths run
  without Lua errors and the logic is right; it can't show real API behaviour, textures or layout.
- After a Lua change the user verifies in game with `make deploy` and `/reload`. Point out what
  to check in game, because the syntax check and solver tests can't see API behaviour.
- Target Lua 5.1 as WoW runs it. No `goto`, no integer division `//`, no `utf8` library. Use the
  WoW globals (`strjoin`, `tostringall`, `wipe`, `C_Timer`, ...) only outside the solver.
- `make check` fails on a global or `C_*` function the client
  doesn't have (`tools/check_api.py`). Use what the client has; a deliberate, feature-detected
  fallback for other clients goes in `tests/api_fallbacks.txt` with the reason.
- Don't edit `Data/*.lua` by hand, and don't commit a regenerated `Data/` unless asked to refresh
  the data.
- Print to chat with `ns.Print` and debug output with `ns.Debug`, which only shows when the
  `debug` setting is on. Don't use bare `print`.
- Player-facing text is plain English and explains what to do, as the existing messages do. It goes
  through `ns.L` with the English sentence as the key (`L["no route."]`); text with values is one
  format string (`L["Fly %s to %s"]:format(a, b)`), never fragments joined with `..`. Settings
  text stays plain in `Core/Settings.lua`, which translates it as it is defined. Run `make locales`
  after changing text (`make test` fails until `Locales/enUS.lua` matches). `ns.Debug` output and
  the `/qr debug` dump stay English. See docs/development.md#translating.
- No logic on display text. Never compare or pattern-match text the player reads, ours or the
  game's (it differs by client language): carry a code next to a reason, match units by the NPC
  id in their GUID (`ns.UnitNpcId`), flight points by taxi node id, and read objective text only
  for its digits (`Util.ObjectiveCounts`).
- Comment sparingly: say why (a client quirk, a unit, a constraint, heavy math, a data shape), not
  what the code already says. A file header is a line or two, and a function needs no doc comment
  unless its contract isn't clear from its name and signature. Behaviour is documented in `docs/`.
- `docs/` is also the documentation site (`book.toml`, `docs/theme/`, `tools/book.py`), deployed to
  GitHub Pages with each release. A new page needs a line in `docs/SUMMARY.md`.
- Keep `docs/` current. A new or changed setting needs `make docs` and `make locales` (`make test`
  fails until the settings reference and `Locales/enUS.lua` match `Core/Settings.lua`). A change players can see updates its page in
  `docs/` (the index is `docs/README.md`), and an internal change updates the developer pages
  (`how-it-works.md`, `route-solver.md`, `quest-data.md`, `architecture.md`). Links between
  pages are relative with `.md`, and `make test` checks that every link and anchor resolves.
- Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/):
  `type: summary` or `type(scope): summary`, with a type of `feat`, `fix`, `docs`, `chore`,
  `refactor`, `test`, `ci` or `perf`. They become the release notes (`tools/changelog.py`): only
  `feat`, `fix`, `perf` and breaking changes (`feat!:`, or a `BREAKING CHANGE:` footer) are
  listed, so write those summaries for players. Always give `feat`, `fix` and `perf` commits a
  scope naming the player-facing area they change, so every line of the notes is labelled the
  same way: `tracker`, `nav` (arrow, TomTom), `map`, `minimap`, `route`, `travel` (flights,
  boats, hearth), `alerts`, `turnin`, `settings`, `units`, `target`, `item`, `commands` (`/qr`),
  `install` (dependencies, installing and updating). Use one of these when it fits rather than
  inventing a near-synonym, and add to this list when a new area appears.
- Code style: 4-space indents, `local` everything, module tables named after the file
  (`local Route = {}; ns.Route = Route`), cache hot globals as upvalues in hot paths.

## Filing issues

Issues track bugs and new features. The templates are in `.github/ISSUE_TEMPLATE/`:
`bug_report.md` (label `bug`, title `bug: ...`) and `feature_request.md` (label `enhancement`,
title `feat: ...`). They are plain Markdown templates, not issue forms, so they can be filled from
the command line.

- Only file an issue when the user asks for one, and show them the title and body first.
- Keep every `##` heading of the template, in order, and write `n/a` or `unknown` under one you
  can't fill. Drop the `<!-- -->` guidance comments. Never invent versions, error text or
  `/qr debug` output: only use what the user gave or what the session showed.
- Write the body to a file in the scratchpad and create the issue with it:
  `gh issue create --title "bug: ..." --label bug --body-file <file>`
  (or `--label enhancement` for a feature).
- Under "Suspected cause" or "Scope", name the files and functions you found while looking
  into it (`Core/Route.lua`, `Route.Plan`), so the issue can be picked up in a later session.
- Wrong NPC positions, spawns or quest finishers come from Questie's data and belong in
  Questie's issues, not here.
