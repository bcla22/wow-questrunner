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
  Locales/       translations: Locale.lua (ns.L), enUS.lua (GENERATED list of every text, make locales)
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
| `make check` | Exactly what CI runs: luacheck, the [client API check](#the-clients-api), then `make test` ([`tools/check.sh`](../tools/check.sh)) |
| `make api` | Write `tests/forever_api.txt` from an in-game `/qr apidump`. See [The client's API](#the-clients-api). |
| `make hooks` | Turn on the git pre-commit hook, which runs `make check` on what is staged |
| `make docs` | Regenerate [`docs/settings-reference.md`](settings-reference.md) from `Core/Settings.lua`, and check every docs link |
| `make locales` | Regenerate `Locales/enUS.lua` (every text to translate) from the code and `Core/Settings.lua`, and check the translations. See [Translating](#translating). |
| `make translations`, `make translations-upload` | Download the translations made on CurseForge into `Locales/`, or send the English texts there. See [Translating](#translating). |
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

`make test` ([`tools/run_tests.py`](../tools/run_tests.py)) runs these layers, at the same time where the
machine has the processors for it. `tools/run_tests.py addon` runs one of them (`solver`, `util`, ...):

| Layer | File | Covers |
|---|---|---|
| Syntax | every `QuestRunner/**/*.lua` | Compiles under Lua 5.1 |
| Solver | [`tests/test_solver.lua`](../tests/test_solver.lua), and the slow tests in [`test_solver_limits.lua`](../tests/test_solver_limits.lua) and [`test_solver_seed.lua`](../tests/test_solver_seed.lua) | `Core/Solver.lua`: exact and heuristic results, candidates, hearth, precedence, and speed: a 30-stop route from a fixed seed must solve within a set number of work steps, the same on every machine |
| Util | [`tests/test_util.lua`](../tests/test_util.lua) | `Core/Util.lua`: text formatting, next-action sentences, route change detection, dashed-line geometry |
| End to end | [`tests/test_addon.lua`](../tests/test_addon.lua) with [`tests/wow_mock.lua`](../tests/wow_mock.lua) | Loads every file in `.toc` order into a mock client, with a fake Questie and invented data, and plays a session: login, planning, the tracker and its modes, menus, map drawing, tooltips, nameplates, the item button in combat, alerts, the flight master's map and flights, the hearthstone, zoning, auto turn-in window by window (gossip, greeting, progress, reward), the classic quest log API, turn-ins and the summary |
| Docs | [`tools/build_docs.py`](../tools/build_docs.py) `--check` | The settings reference matches `Core/Settings.lua`. Every relative link, anchor and image in `README.md` and `docs/` resolves. |
| Locales | [`tools/build_locales.py`](../tools/build_locales.py) `--check` | `Locales/enUS.lua` lists every `L["..."]` key and every settings text. Each translation keeps its key's placeholders. |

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
  six tries in a row. If luacheck or lupa is missing, it says so and doesn't block. A tree that
  matches the last one that passed isn't checked again, so a turn that changed nothing is instant.
  A second hook ([`.claude/hooks/lint-edited.sh`](../.claude/hooks/lint-edited.sh)) runs luacheck
  on each Lua file Claude edits, so lint errors show up straight away.

Claude Code also loads rules for specific files from [`.claude/rules/`](../.claude/rules/) when it
opens a matching file, and has step-by-step skills in [`.claude/skills/`](../.claude/skills/)
(adding a setting or an event handler, the in-game test plan, filing an issue, releasing). Other
coding agents can read the same files; [AGENTS.md](../AGENTS.md) lists them.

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

- **Added or changed a setting?** Run `make docs` and `make locales`. `make test` fails until you do.
- **Added or changed text players see?** Run `make locales`. See [Translating](#translating).
- **Changed something players see?** Update its page in `docs/`. The pages are listed in
  [the index](README.md).
- **Changed how something works inside?** Update [How it works](how-it-works.md) or the
  relevant developer page. Keep code comments short and about why, not what.

## The documentation site

<https://bcla22.github.io/wow-questrunner/> is these pages built with
[mdBook](https://rust-lang.github.io/mdBook/). Write them as before, as Markdown that reads well on
GitHub. A new page also needs a line in [SUMMARY.md](SUMMARY.md), the site's table of contents
(`make test` fails without it).

```sh
tools/get_mdbook.sh   # once: the pinned mdBook, into build/mdbook/ (Linux or WSL, x86_64)
make book             # build into build/book/ and check every internal link and anchor
make book-serve       # preview at http://localhost:3000
```

[`book.toml`](../book.toml) points mdBook at `docs/`, and [`docs/theme/`](theme/) holds the styling
and the script that draws Mermaid diagrams. Links that leave `docs/` or point to a
folder are turned into GitHub links as the book is built ([`tools/book.py`](../tools/book.py)). The site is deployed
[with each release](releasing.md#documentation-site).

## Translating

QuestRunner's own text goes through a translation table, `ns.L`
([`Locales/Locale.lua`](../QuestRunner/Locales/Locale.lua)). Only English ships for now; the
mechanism is there so other languages can be added.

**How `L` works.** The key is the English text, written out in full where it is used:

```lua
local L = ns.L
ns.Print(L["no route to announce."])
ns.Print(L["next: take the boat at %s to %s."]:format(from, to))
```

`L[key]` gives the translation for the client's language (`GetLocale()`), or the key itself when
there is none, so text is never `nil` and English needs no table. When the same English means
different things, a context at the end of the key, in square brackets after a space, tells them
apart and is dropped from the English: `L["%ds [silver]"]` beside the seconds' `L["%ds"]`.

Settings text (page and section names, labels, tips, choice labels) stays plain English in
[`Core/Settings.lua`](../QuestRunner/Core/Settings.lua) and is translated as each setting is
defined; `make docs` reads it with a stand-in `L` that keeps the English. Command
names, setting keys and values (`/qr set objectives all`) are the same in every language.

**Rules.**

- Text with values in it is one format string with a placeholder for each value, never pieces
  joined with `..`: word order differs between languages. WoW's `string.format` accepts `%2$s`,
  so a translation can reorder the values.
- Counted words go through `Util.Plural(n, word)`, which has a one and an other form of each
  word (`L["%d quest"]`, `L["%d quests"]`); a word it doesn't list is an error.
- No logic on text: a reason the code needs to act on carries a code (`why.code` in
  `Core/Goal.lua`, Stops' reason code), and game objects are matched by id (see
  [Names and the client's language](quest-data.md#names-and-the-clients-language)).
- `ns.Debug` output and the `/qr debug` dump stay in English: they are for bug reports.
- Use the game's font objects (`GameFontNormal` and friends), never a font file, so Korean,
  Chinese and Cyrillic text renders with the client's own fonts.
- After adding or changing text, run `make locales`. It rewrites
  [`Locales/enUS.lua`](../QuestRunner/Locales/enUS.lua), the list of every text to translate.
  `make test` fails until it matches the code.

**Adding a language.** Copy `Locales/enUS.lua` to `Locales/<locale>.lua` (for example
`deDE.lua`), change its first lines to

```lua
local _, ns = ...
local L = ns.NewLocale("deDE")
if not L then return end
```

and replace each `true` with the translation (`L["no route."] = "keine Route."`); delete a line
to keep the English. Add the file to [`QuestRunner.toc`](../QuestRunner/QuestRunner.toc) after
`Locales\enUS.lua`. Only the file for the client's language changes anything. `make locales`
checks that every translation keeps its key's placeholders and reports keys the code no longer
uses. Don't add machine translations.

**CurseForge's translation tool.** Players can translate on the project's Localization page on
CurseForge instead of sending files. [`tools/translations.py`](../tools/translations.py) moves the
texts both ways, with the same `CURSEFORGE_API_TOKEN` and `CURSEFORGE_PROJECT_ID` as the upload
([Releasing](releasing.md#curseforge)):

- `make translations-upload` sends every text in `enUS.lua` as a phrase to translate (with its
  English, less any `[context]`). Run it after `make locales` adds texts. Phrases the code no
  longer uses are left on CurseForge, never deleted.
- `make translations` downloads each language and writes `Locales/<locale>.lua` (generated; a
  language with nothing translated gets no file) and lists the files in the `.toc` after
  `enUS.lua`. A file made by hand (no `GENERATED` header) is left alone. Run `make test`, which checks every translation's placeholders, review the diff and
  commit it: translations ship with the next release, and every released zip matches the
  repository.

The upload has not been tried against CurseForge yet: if the first `make translations-upload`
fails, its message says why.

## The client's API

WoW Forever has some API functions other clients have, and lacks others (it has no
`GetItemInfo` global, only `C_Item.GetItemInfo`). A call to a function the client doesn't have
only fails in game, so CI checks every global the addon reads against a list captured from the
real client:

1. In game: `/qr apidump` saves the name of every global, and of every function in a `C_*`
   namespace, to `QuestRunnerDB.apiDump`. `/reload` or log out so the game writes it to disk.
2. `make api` ([`tools/build_api.py`](../tools/build_api.py)) reads it from the game's `WTF`
   folder and writes `tests/forever_api.txt`. Commit it, then
   `/qr apidump clear` in game (the list is large).
3. [`tools/check_api.py`](../tools/check_api.py), run by `make check` and CI after luacheck,
   runs luacheck with only those names defined and fails on any other global, or `C_*` function,
   the addon reads (not `Libs/` or `Data/`).

A fallback the code feature-detects on purpose for a client that has it
(`GetItemInfo or C_Item.GetItemInfo`) goes in
[`tests/api_fallbacks.txt`](../tests/api_fallbacks.txt) with the reason. The check also reports
entries there that the client now has or the code no longer reads. Capture the list again after a
client update.

## Code style

- 4-space indents, `local` everything, module tables named after the file.
- Cache hot globals as upvalues in hot paths.
- Print with `ns.Print`. Use `ns.Debug` for output that only shows with the `debug` setting on.
  Never use bare `print`.
- Player-facing text is plain English and says what to do, like the existing messages, and goes
  through `L` ([Translating](#translating)).
- No logic on display text: don't compare or pattern-match text the player reads, ours or the
  game's. Carry a code next to it, and match game objects by id.
- Don't hand-edit `Data/*.lua`.

See [Architecture](architecture.md) for the reasons behind these.

## See also

- [Architecture](architecture.md)
- [Releasing](releasing.md)
- [tools/README.md](../tools/README.md): every script in detail
