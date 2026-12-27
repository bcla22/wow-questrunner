# Guidance

Beyond the tracker and maps, QuestRunner guides you with an arrow to the next stop, key bindings
to target the next NPC and use quest items, and route info on unit tooltips and nameplates.

Settings are on the **Guidance** page (`/qr config guidance`). See the
[settings reference](settings-reference.md#guidance).

## The arrow

An arrow points to where you should head next: the next stop, or the flight master or dock if the
next leg is a flight, boat, zeppelin, tram or portal. While you're flying, it points to where you'll land.
It's hidden inside the Deeprun Tram.

When the next step is your hearthstone, there is nowhere to head yet: QuestRunner's own arrow frame
shows the hearthstone and "Hearth to Stormwind City" instead, also when you use TomTom's arrow. The
arrow comes back once you've arrived.

While you're dead the arrow steps aside, so that whatever guides you to your corpse (TomTom's
corpse arrow, Shortest Path Forever's corpse run) has it to itself. It returns when you're alive
again.

| Setting | Choices |
|---|---|
| **Arrow to the next stop** (`arrow`) | On or off |
| **Arrow source** (`arrowSource`) | **TomTom when installed** (the default) uses TomTom's arrow and waypoint. **Always built-in** uses QuestRunner's own small arrow even when TomTom is installed. |
| **Arrow direction** (`arrowDirection`) | **Along the path (smoothed)** (the default) or **Straight at the destination**. Only matters while there's a walking path, see below. |

With [Shortest Path Forever](travel.md#walking-paths-from-shortest-path-forever) installed and
**Use Shortest Path Forever's walking paths** on, the arrow leads you along the way round. It looks
up to 70 yards ahead along the path and points at the farthest spot you can head straight for while
staying close to the path, so small kinks don't turn it but a real way round does. If the rest of
the path is nearly straight, it points right at the stop. It turns to a new direction over a moment
instead of jumping. The path is found again from where you are every 25 yards or so, so cutting a
corner or taking your own line doesn't send you back to a bend you've passed. If you leave the path,
the arrow points straight at the stop until a new path arrives a few seconds later.

To have the arrow always point at the stop itself, set **Arrow direction** to **Straight at the
destination**. It then points through mountains and walls, so follow the line on the map or minimap
for the way round. The lines, the route and the distance don't change.

Both arrows show the yards left along the whole path, not the straight line.
QuestRunner steers TomTom's arrow itself while you follow a path, so TomTom's distance (in the
units set in TomTom) and arrival time count the way round. Its waypoint stays on the stop. A
waypoint of your own (`/way`, a map click) takes the arrow back until the route moves on to the
next stop. If
another addon is already steering TomTom's arrow, or your TomTom is too old to allow it, the
waypoint moves from bend to bend instead, without the smoothing (or stays on the stop, with
**Straight at the destination**). TomTom's distance is then to its waypoint, and the
yards left are at the end of the title ("... - 340 yd to go"). Once you're inside an objective's
area, or close to the stop, both arrows point straight at it again.

The built-in arrow shows the distance in yards. It says "in the area" once you're inside an
objective's area, "arrived" at a stop, "use your hearthstone" or "travel to the other continent"
when that's the next step, and "position unavailable here" inside instances. Drag it to move it.

**Arrival distance** (`arrivalDistance`, default 10 yards) is how close counts as being at a stop.
The arrow, the tracker's next step and the arrival alert all use it.

## Target the next turn-in key

Bind **Target next turn-in NPC (or objective mob)** under Key Bindings > AddOns > QuestRunner.
Pressing it targets:

- the next stop's NPC, for a turn-in,
- the mob most common in the area, for a kill objective, or the NPC to talk to or use something on,
- the flight master, when the next leg is a flight.

When there's nothing to target, it says so in chat, for example "next stop is an object (...); it
cannot be targeted, walk up and click it." or "next: take the boat at ... to ...".

The key types the NPC's name into a `/targetexact` macro, so the name has to be the one your
client shows. Questie gives names in your client's language where it has a translation. Once
you've seen the NPC (hovered it, or seen its nameplate or targeted it), QuestRunner uses the
name your client showed instead, so on a client that isn't in English an NPC Questie has no
translation for can be targeted with the key after you've seen it once.

Because of how the game protects targeting, the key can only change **out of combat**. If the
next stop changes during a fight, the key catches up when combat ends ("target key updates after
combat."). **Chat message when the target key is used** (`targetNotify`) adds a chat line for each
press: "targeted ...", or "... is not in range yet." when the target is too far away.

## Quest item button

When the next stop's quest has an item to use (the quest log's item button: "use the torch on the
hut"), a button for it appears beside the tracker. Click it, or bind **Use the quest item for the
next stop** under Key Bindings > AddOns > QuestRunner. Shift-drag the button to move it. It shows
cooldowns, and turns red when you're out of range.

Like the target key, the button can't appear, change or move during combat. It updates when combat
ends. Setting: **Quest item button** (`itemButton`).

## Interact-key soft targeting

**Enable Interact-key soft targeting** (`softInteract`, default off) sets the game's
`SoftTargetInteract` option, so your Interact key talks to the nearest NPC. That pairs well with
auto turn-in: walk up, press Interact, and the quests are handed in. Turning the setting off puts
back the value you had before.

## Tooltips and nameplates

**Route info in unit tooltips** (`unitTooltip`): hovering a turn-in NPC or a mob your objectives
need adds a line saying which stop it is, such as "Stop 3: turn in 2 quests" or "Stop 1: Kill
Murloc 4/10".

**Icons on nameplates** (`nameplateIcons`): a small icon above the nameplates of mobs the route's
objectives need, and of the next turn-in NPC. You need the game's nameplates turned on (enemy
nameplates for mobs, friendly nameplates for NPCs).

Units are matched by their NPC id, so this works in every client language. When the game hides a
unit's id (in some instances or in combat), they are matched by name instead, and then another
mob with the same name gets the icon too.

## See also

- [Commands and key bindings](commands.md#key-bindings)
- [Auto turn-in](auto-turn-in.md)
- [Settings reference: Guidance](settings-reference.md#guidance)
