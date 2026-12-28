# Commands and key bindings

Every chat command and key binding QuestRunner has. `/qr` and `/questrunner` are the same
command. Typing `/qr help`, or any word QuestRunner doesn't know, lists the commands in chat.

## Commands

| Command | What it does |
|---|---|
| `/qr` | Turn QuestRunner on or off (the master switch) |
| `/qr on`, `/qr off` | Turn it on, or off. Off hides everything and stops planning. |
| `/qr plan` | Re-plan the route now, from where you stand |
| `/qr list` (or `/qr tracker`) | Show or hide the tracker |
| `/qr dungeon [name\|remove name\|off]` | Prepare for dungeons. With no word it lists the dungeons with quests you can take, lowest level range first; with part of a name, or a usual abbreviation such as `brd`, it adds that dungeon (its quests, the quests that lead to them, and its entrance) to the route; `remove <name>` takes one off; `off` stops for all. See [Route planning](route-planning.md#preparing-for-a-dungeon). |
| `/qr zone [name\|here\|off]` | Quest in a zone. With no word it lists the zones with quests in your level range, the one you're in first; `here` picks the zone you're in; part of a name picks that zone; `off` stops. See [Route planning](route-planning.md#questing-in-a-zone). |
| `/qr objectives [off\|along\|all]` (or `/qr obj`) | Choose whether open quests' objectives join the route. With no word it cycles off → along → all. See [Route planning](route-planning.md#open-quest-objectives). |
| `/qr config [page]` (or `/qr options`) | Open the options, at a page if given: `route`, `tracker`, `map`, `guidance`, `alerts`, `turnin` |
| `/qr set <key> <value>` | Change one setting. See [Configuration](configuration.md#from-chat). |
| `/qr get [key\|page]` | List all settings, one page's settings, or one setting, with their current values and allowed values |
| `/qr reset` | Restore every setting to its default (in the active profile) |
| `/qr unskip` | Bring back every quest you skipped from a menu |
| `/qr announce` | Post the route to party or raid chat: the stops in order and the time it takes |
| `/qr tips` | Show the getting-started tips again |
| `/qr debug` | Print the route in detail and why anything was left out. See [Troubleshooting](troubleshooting.md#reading-qr-debug). |
| `/qr report` | Open a window with what a bug report needs: your QuestRunner, client and addon versions and everything `/qr debug` prints, selected and ready to copy. See [Troubleshooting](troubleshooting.md#reporting-a-problem). |

### Examples

```
/qr objectives all          route every open quest
/qr config tracker          open the Tracker options page
/qr set travelSpeed epic    plan with epic mount speed
/qr set trackerCompact on   compact tracker
/qr get route               list the Route planning settings
/qr get walkFactor          show one setting
```

Setting keys are case-sensitive: `trackerCompact`, not `trackercompact`. Every key is in the
[settings reference](settings-reference.md).

## Key bindings

Under **Key Bindings > AddOns > QuestRunner**:

| Binding | What it does |
|---|---|
| **Target next turn-in NPC (or objective mob)** | Targets the next stop's NPC, the objective's mob, or the flight master. Changes only out of combat. See [Guidance](guidance.md#target-the-next-turn-in-key). |
| **Use the quest item for the next stop** | Uses the item shown on the [quest item button](guidance.md#quest-item-button) |
| **Re-plan route** | Same as `/qr plan` |
| **Show / hide turn-in tracker** | Same as `/qr list` |

None are bound by default.

## Mouse shortcuts

| Where | Click | Does |
|---|---|---|
| Tracker title | Left / right | Collapse or expand / route menu |
| Tracker stop | Left / right | Go here next / stop menu |
| Tracker quest | Left / right | Show the quest's zone on the world map / quest menu |
| World map pin | Left / right | Go here next / stop menu |
| Minimap button | Left / right / Shift | Show or hide the tracker / route menu / re-plan |
| Quest item button | Shift-drag | Move it |
| Any NPC | Hold Shift while opening | Skip auto turn-in this time |

More detail in [Tracker](tracker.md#using-it) and [Maps and minimap](maps.md).

## See also

- [Configuration](configuration.md)
- [Settings reference](settings-reference.md)
