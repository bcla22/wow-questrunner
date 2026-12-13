# Development

How to set up a checkout, run the tests, try changes in game, and keep the docs current. Coding
agents and new contributors should also read [AGENTS.md](../AGENTS.md).

## Setup

Work in a checkout outside the game install, and copy the addon into the game to try it:

```sh
git clone https://github.com/bcla22/wow-questrunner.git
cd wow-questrunner
python3 -m venv .venv && .venv/bin/pip install lupa    # for make test and make docs
```

The tools need only the Python 3 standard library, plus [`lupa`](https://pypi.org/project/lupa/)
(a Lua runtime for Python) for the tests and docs. The Makefile uses `.venv` automatically when
it exists. `make lint` needs [luacheck](https://github.com/lunarmodules/luacheck).

## Repository layout

```
QuestRunner/     the addon; this folder is what ships
  Core/          planning, settings, quest log, data, travel
  UI/            everything drawn on screen
  Auto/          auto turn-in
  Data/          GENERATED flight and boat data (make flights)
  Libs/          LibStub, CallbackHandler, private HereBeDragons
  Media/         textures (make textures)
docs/            this documentation
tests/           solver and Util tests, mock client, end-to-end run
tools/           Python scripts: tests, docs, data, packaging, textures
```

## Make targets

Run from the repository root. `make help` lists them all.

| Target | Does |
|---|---|
| `make test` | Lua syntax check of every addon file, solver and Util tests, an end-to-end run of the whole addon in a mock client, the release notes tests, and the docs check |
| `make coverage` | Line coverage of `QuestRunner/` by the Lua tests, written to `build/coverage/`. See [Coverage](#coverage). |
| `make lint` | luacheck over the addon and tests (config in [`.luacheckrc`](../.luacheckrc)) |
| `make check` | Exactly what CI runs: luacheck, then `make test` ([`tools/check.sh`](../tools/check.sh)) |
| `make hooks` | Turn on the git pre-commit hook, which runs `make check` on what is staged |
| `make docs` | Regenerate [`docs/settings-reference.md`](settings-reference.md) from `Core/Settings.lua`, and check every docs link |
| `make deploy` | Copy `QuestRunner/` into the game's AddOns folder, then `/reload` in game |
| `make flights` | Regenerate `Data/Flights.lua` and `Data/Transports.lua` from OpenMap |
| `make textures` | Redraw `Media/*.png` |
| `make changelog` | Preview the next release's notes. See [Releasing](releasing.md#release-notes). |
| `make package-dry`, `make package` | Preview or build a release zip. See [Releasing](releasing.md). |
| `make clean` | Remove Python caches and `dist/` |

## Trying changes in game

```sh
make deploy
```

Then `/reload` in game. `make deploy` targets
`/mnt/c/Program Files (x86)/World of Warcraft/_forever_` (WSL against a Windows install) by
default. Set `WOW_DIR` to your `_forever_` folder to deploy elsewhere:

```sh
make deploy WOW_DIR="/path/to/World of Warcraft/_forever_"
```

Deploy mirrors the folder with `--delete`, so files removed from the repo are removed from the
game too. It refuses to write into a folder that contains `.git`.

Turn on **Debug output in chat** (`/qr set debug on`) to see each plan and its reason as it
happens. `/qr debug` dumps the current route. See
[Troubleshooting](troubleshooting.md#reading-qr-debug).

## Tests

`make test` ([`tools/run_tests.py`](../tools/run_tests.py)) runs five layers:

| Layer | File | Covers |
|---|---|---|
| Syntax | every `QuestRunner/**/*.lua` | Compiles under Lua 5.1 |
| Solver | [`tests/test_solver.lua`](../tests/test_solver.lua) | `Core/Solver.lua`: exact and heuristic results, candidates, hearth, precedence |
| Util | [`tests/test_util.lua`](../tests/test_util.lua) | `Core/Util.lua`: text formatting, next-action sentences, route change detection, dashed-line geometry |
| End to end | [`tests/test_addon.lua`](../tests/test_addon.lua) with [`tests/wow_mock.lua`](../tests/wow_mock.lua) | Loads every file in `.toc` order into a mock client, with a fake Questie and invented data, and plays a session: login, planning, the tracker and its modes, menus, map drawing, tooltips, nameplates, the item button in combat, alerts, the flight master's map and flights, the hearthstone, zoning, auto turn-in window by window (gossip, greeting, progress, reward), the classic quest log API, turn-ins and the summary |
| Docs | [`tools/build_docs.py`](../tools/build_docs.py) `--check` | The settings reference matches `Core/Settings.lua`. Every relative link, anchor and image in `README.md` and `docs/` resolves. |

The end-to-end test also checks that every game event the addon registers is fired at least once:
the mock records each `RegisterEvent` and each fired event, and the last check names any event
nothing fired. A handler can't go untried, as the auto turn-in's reward choice once did.

When you change things:

- **The solver:** add cases to `tests/test_solver.lua`.
- **`Core/Util.lua`:** add cases to `tests/test_util.lua`.
- **A feature:** extend the scenario in `tests/test_addon.lua`.
- **A new event handler:** fire its event in `tests/test_addon.lua` with realistic state and check
  what the handler does, or `make test` fails.
- **A new widget method:** add it to `tests/wow_mock.lua` too. The mock is strict, and errors on
  widget methods it doesn't know, so typos don't pass silently.

> [!IMPORTANT]
> The mock shows that code paths run without Lua errors and the logic is right. It can't show
> real API behaviour, textures, layout or fonts. Say what you checked in game when you open a
> pull request.

CI ([`.github/workflows/ci.yml`](../.github/workflows/ci.yml)) runs luacheck and `make test` on
every push to `main` and every pull request, as one job named `Lint and tests`. The `main`
branch ruleset requires that check, so don't rename the job without updating
[`.github/rulesets/`](../.github/rulesets/).

`make check` ([`tools/check.sh`](../tools/check.sh)) runs the same two steps locally; keep it in
step with `ci.yml`. Two hooks run it for you:

- **Before each commit.** Run `make hooks` once per clone to point git at
  [`.githooks/`](../.githooks/). The pre-commit hook checks a copy of what is staged, so unstaged
  edits don't hide a failure. `git commit --no-verify` skips it once.
- **When Claude Code finishes a turn.** [`.claude/settings.json`](../.claude/settings.json)
  registers a Stop hook ([`.claude/hooks/stop-check.sh`](../.claude/hooks/stop-check.sh)). If the
  checks fail, it hands the output back and Claude keeps working until they pass, giving up after
  six tries in a row. If luacheck or lupa is missing, it says so and doesn't block.

### Coverage

`make coverage` ([`tools/coverage.py`](../tools/coverage.py)) runs the solver, Util and end-to-end
tests again with a line hook in every Lua runtime and coroutine, and writes:

- `build/coverage/report.txt`: each file's executable lines, how many ran, the percentage, and the
  line numbers that never ran.
- `build/coverage/src/<file>.txt`: each source file with every line marked `>` (ran), `!` (never
  ran) or blank (no code).

It covers `QuestRunner/` except `Libs/` and `Data/`. Which lines hold code is read from the compiled
bytecode, so comments, blank lines and the closing `end` of a function don't count. It takes about
a minute and a half (the solver tests are slow under a line hook) and isn't part of `make test` or
CI: use it to find what the tests never reach. `build/` is not tracked.

## Keeping the docs current

- **Added or changed a setting?** Run `make docs`. `make test` fails until you do.
- **Changed something players see?** Update its page in `docs/`. The pages are listed in
  [the index](README.md).
- **Changed how something works inside?** Update [How it works](how-it-works.md) or the
  relevant developer page. Keep code comments short and about why, not what.

## Code style

- 4-space indents, `local` everything, module tables named after the file.
- Cache hot globals as upvalues in hot paths.
- Print with `ns.Print`. Use `ns.Debug` for output that only shows with the `debug` setting on.
  Never use bare `print`.
- Player-facing text is plain English and says what to do, like the existing messages.
- Don't hand-edit `Data/*.lua`.

See [Architecture](architecture.md) for the reasons behind these.

## See also

- [Architecture](architecture.md)
- [Releasing](releasing.md)
- [tools/README.md](../tools/README.md): every script in detail
