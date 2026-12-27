# QuestRunner tools

Every script here also has a `make` target (`make help` at the repository root lists them).
Paths come from `tools/paths.py`; set `WOW_DIR` if the game isn't at the default WSL path.

## Quest data

There is nothing to build: the addon reads quest, NPC, object and objective data from Questie's
database in game (`QuestRunner/Core/QuestData.lua`), so a Questie update is all a refresh needs.

## Flight paths

`build_data.py` copies the flight network (flight points and the routes between them) from
OpenMap's `OpenMap/Data/Forever/FlightData.lua` into `Data/Flights.lua`, and the boat and zeppelin
routes from `OpenMap/Data/Forever/Places.lua` into `Data/Transports.lua`, with the Deeprun Tram and the Darnassus portal added (`TRAM` and `PORTAL` in the script). To refresh them,
e.g. after an OpenMap update, run:

```
make flights          # or: python3 tools/build_data.py
```

Flight master NPCs, which the "target next" key uses on flight legs, are read from Questie in game
(once per QuestieDB version, in the background). Which flight points a character knows is learned in game: whenever you open a flight
master's map, plus whatever OpenMap has already recorded for that character.

## Packaging a release to share

```
make package                          # same as the line below
python3 tools/package.py              # 1.1.0 -> 1.1.1 (patch)
python3 tools/package.py --minor      # 1.1.0 -> 1.2.0
python3 tools/package.py --major      # 1.1.0 -> 2.0.0
python3 tools/package.py --set 1.4.2  # exact version
python3 tools/package.py --current    # no bump: package the version in the .toc
python3 tools/package.py --dry-run    # preview, changes nothing
```

It runs the checks (when `lupa` is installed), bumps `## Version` in `QuestRunner.toc`, writes
`QuestRunner-X.Y.Z.zip` to `dist/` (or `--out DIR`), and re-opens the zip to confirm every
file `QuestRunner.toc` lists, `LICENSE` and `NOTICE.md` are in it. If anything fails, the version
is put back. The zip holds only the `QuestRunner` folder (with `LICENSE` copied into it), which is
the layout CurseForge requires: no scripts or other files at the top level.

On GitHub the Release and Publish workflows run this script for you; the main README's
"Releasing" section describes that flow.

## Other scripts

| Script | What it does |
|---|---|
| `paths.py` | Repository and game paths shared by the scripts (`WOW_DIR`). |
| `build_data.py` | OpenMap → `QuestRunner/Data/Flights.lua` and `Transports.lua` (above). |
| `run_tests.py` | Lua syntax check of every addon file, route solver and `Core/Util.lua` tests, an end-to-end run of the whole addon against a mock client (`tests/wow_mock.lua`, `tests/test_addon.lua`), the Python tests (`tests/test_*.py`, such as `changelog.py`'s), the docs check (`build_docs.py --check`) and the locales check (`build_locales.py --check`). Each runs in its own process; give names (`run_tests.py solver addon`) to run only those. Needs `pip install lupa`. |
| `coverage.py` | Line coverage of `QuestRunner/` (not `Libs/` or `Data/`) by the solver, Util and addon tests: `build/coverage/report.txt` (per-file percentages and the lines never run) and annotated sources in `build/coverage/src/`. `make coverage`. Needs `lupa`. |
| `build_locales.py` | Writes `QuestRunner/Locales/enUS.lua`, the list of every text to translate: each `L["..."]` key in the addon and the settings text from `Core/Settings.lua`. Checks the other locale files: each translation keeps its key's placeholders, and keys the code no longer uses are reported. `--check` changes nothing; `run_tests.py` runs it. `make locales`. Needs `lupa`. |
| `build_docs.py` | Writes the settings tables in `docs/settings-reference.md` from `QuestRunner/Core/Settings.lua`, and checks every relative link, anchor and image in `README.md` and `docs/`. `--check` changes nothing and fails if anything is stale or broken; `run_tests.py` runs it. `make docs`. Needs `lupa`. |
| `make_textures.py` | Redraws `QuestRunner/Media/pin.png`, `arrow.png`, `ring.png` and `area.png`. |
| `package.py` | Bump version, check, zip and verify a release (above). |
| `changelog.py` | Release notes from the Conventional Commits since the last `vX.Y.Z` tag ([what they list](../docs/releasing.md#release-notes)). The Release and Publish workflows use it; `make changelog` previews it. |
| `translations.py` | Moves texts to and from CurseForge's translation tool: `upload` sends `Locales/enUS.lua`'s texts as phrases to translate (`make translations-upload`), `fetch` writes each language's translations to `Locales/<locale>.lua` and the `.toc` (`make translations`). `--dry-run` changes nothing. Same `CURSEFORGE_*` variables as `curseforge.py`. ([Translating](../docs/development.md#translating)) |
| `build_api.py` | Writes `tests/forever_api.txt`, the names WoW Forever's client has, from an in-game `/qr apidump` saved in the game's `WTF` folder (or `--from` a SavedVariables file). `make api`. Needs `lupa`. |
| `check_api.py` | Runs luacheck with only the names in `tests/forever_api.txt` defined and fails on any other global or `C_*` function the addon reads, less the fallbacks in `tests/api_fallbacks.txt`. Skipped while the list doesn't exist. `tools/check.sh` and CI run it. ([The client's API](../docs/development.md#the-clients-api)) |
| `curseforge.py` | Uploads a release zip, name and notes to CurseForge; the Publish workflow runs it. `--list-versions TEXT` finds game version ids, `--dry-run` uploads nothing. Needs the `CURSEFORGE_*` variables in [Releasing](../docs/releasing.md#curseforge). |
