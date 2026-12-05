# Installation

QuestRunner is a World of Warcraft addon for **WoW Forever**. It needs Questie, which supplies
the quest data, and works better with a couple of optional addons. This page covers what to
install, how, and how updates work.

## Requirements

| Addon | Needed? | What QuestRunner uses it for |
|---|---|---|
| **WoW Forever** client (interface 16001) | Required | QuestRunner targets Forever only. Other Classic and Retail clients are not supported. |
| **[Questie](https://www.curseforge.com/wow/addons/questie)** with its QuestieDB database | Required | Every quest, NPC, object and spawn position. QuestRunner ships no quest data of its own: see [Where the quest data comes from](quest-data.md). |
| [TomTom](https://www.curseforge.com/wow/addons/tomtom) | Optional | Its arrow, in place of QuestRunner's small built-in one. See [Guidance](guidance.md#the-arrow). |
| OpenMap | Optional | Its stitched world map (the route is drawn on it), and the flight points it has already recorded for your character. See [Maps and minimap](maps.md#openmaps-stitched-map) and [Travel](travel.md#how-flight-points-are-learned). |
| [Shortest Path Forever](https://www.curseforge.com/projects/1708599) | Optional | Real walking distances and paths, around mountains and walls, instead of straight lines. See [Travel](travel.md#walking-paths-from-shortest-path-forever). |
| A data broker display (Titan Panel, Bazooka, ChocolateBar, ...) | Optional | Shows the same progress entry as the minimap button. |

Without Questie, QuestRunner prints one message in chat and plans nothing:

> Questie is not loaded, and QuestRunner reads its quest data from Questie. Install or enable
> Questie (it comes with its QuestieDB database), then /reload.

## With the CurseForge app

1. Open [QuestRunner on CurseForge](https://www.curseforge.com/projects/1839136) and click Install, or search for **QuestRunner**
   under World of Warcraft in the app, with the WoW Forever game version selected.
2. Install it. The app installs Questie too, and keeps both up to date.

## By hand

1. Download the latest `QuestRunner-X.Y.Z.zip` from [CurseForge](https://www.curseforge.com/projects/1839136) (Files tab) or from the
   [Releases](https://github.com/bcla22/wow-questrunner/releases) page.
2. Extract it and copy the `QuestRunner` folder into
   `World of Warcraft/_forever_/Interface/AddOns/`. Install Questie the same way if you don't
   have it.
3. Start the game, or type `/reload` if it's already running. On the character screen, check
   that QuestRunner and Questie are both enabled in the AddOns list.

The folder must be named exactly `QuestRunner` and sit directly inside `AddOns`. A folder
nested one level too deep, such as `AddOns/QuestRunner-1.2.0/QuestRunner/`, isn't loaded.

## Updating

Install the new version over the old one: with the app, or by replacing the `QuestRunner` folder.
Your settings live in the game's `WTF` folder, not in the addon folder, so updating never resets
them.

Updating **Questie** also updates QuestRunner's quest data, since it reads Questie's database
while you play. Nothing needs exporting or rebuilding.

> [!NOTE]
> If a Questie update changes something QuestRunner relies on, QuestRunner says so in chat
> ("can't read this Questie database version" or "this version of Questie works differently")
> rather than planning a wrong route. Update QuestRunner too, or
> [report it](troubleshooting.md#reporting-a-problem) with your Questie version.

## Where settings are saved

| Saved variable | Holds |
|---|---|
| `QuestRunnerDB` (account) | Account-wide settings, tracker position and size, and the cached list of flight masters |
| `QuestRunnerCharDB` (each character) | Per-character settings (when turned on), the flight points this character knows, its hearth location, whether the first-login tips were shown |

Both are in `WTF/Account/<account>/...`. Deleting them resets QuestRunner completely. Usually
`/qr reset` is enough: see [Configuration](configuration.md#resetting).

## See also

- [Getting started](getting-started.md): your first route
- [Troubleshooting](troubleshooting.md)
