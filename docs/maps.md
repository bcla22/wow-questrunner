# Maps and minimap

QuestRunner draws the route on the world map (including OpenMap's stitched map), on the minimap,
and on the flight master's map. It also adds a minimap button with progress at a glance.

Settings are on the **Map and minimap** page (`/qr config map`). See the
[settings reference](settings-reference.md#map-and-minimap).

## World map

<!-- screenshot: images/world-map.png (route line, numbered pins, a dashed flight leg, spawn dots) -->

| Element | What it shows | Setting |
|---|---|---|
| **Route line** | From you through every stop in order, in the chosen colour, thickness and opacity | **Draw the route line**, **Line colour**, **Line thickness**, **Line opacity** |
| **Dashed legs** | Solid lines are on foot. Dashed lines are flights, boats and zeppelins. | **Dashed lines for flights, boats and zeppelins** |
| **Next leg highlight** | The next leg is drawn thicker, and later legs fade the further along the route they are | **Highlight the next leg** |
| **Numbered pins** | One pin per stop, numbered in route order | **Numbered stop pins** |
| **Spawn dots** | Small dots where the next objective's mobs or objects appear, inside its area | **Spawn points of the next objective** |

The line is drawn on whichever map you're looking at: a zone, a continent or the world. Legs that
can't be placed on that map, such as ones on another continent, are left out.

**Pins work like tracker rows:** hover one for the same tooltip as the tracker (why the route
goes there, how long it takes), click it to go there next, or right-click it for the stop menu
(Go here next, Skip, Show on the world map). See [Tracker: menus](tracker.md#menus).

### OpenMap's stitched map

When OpenMap is installed and its stitched (seamless) map is showing, QuestRunner draws the
route on it in the same way, above OpenMap's own map art. Moving or zooming OpenMap's view
redraws the route. Nothing needs setting up.

### Walking paths

With [Shortest Path Forever](travel.md#walking-paths-from-shortest-path-forever) installed and
**Use Shortest Path Forever's walking paths** on, walks are drawn along the way you'd actually
walk, around mountains and walls. That covers the walk from where you stand and the walks of the
next four legs. A walk that hasn't been measured yet is drawn straight and bends once its path
arrives. Later legs, and flights, boats and zeppelins, stay straight lines.

## Minimap

| Element | What it shows | Setting |
|---|---|---|
| **Stop pins** | Numbered pins for nearby stops. The next stop's pin sticks to the minimap's edge when it's out of range. | **Stop pins on the minimap** |
| **Line to the next stop** | A line from you towards the next stop. With [walking paths](#walking-paths) it follows the way round, and when the stop is off the minimap its pin sits where the path leaves the edge (round and square minimaps; other shapes keep the straight line). | **Line to the next stop** |
| **Spawn dots** | The next objective's spawn points, as on the world map | **Spawn points of the next objective** (map page, World map section) |

## Minimap button and data broker

The minimap button's tooltip shows what to do next, the time left, and the quests, objectives, XP
and money done this run.

| Click | Does |
|---|---|
| Left-click | Show or hide the tracker |
| Right-click | The route menu (see [Tracker: menus](tracker.md#menus)) |
| Shift-click | Re-plan the route |
| Drag | Move the button around the minimap's edge |

If a data broker display (Titan Panel, Bazooka, ChocolateBar, ...) is installed, the same entry
appears there, with status text such as `4 quests  3 obj  12 min` (what's left), `done` or `no route`. Setting: **Minimap
button**.

## Flight master map

When the route plans a flight from the flight master you're talking to, QuestRunner highlights
that flight on their map: a sky-blue path through each hop, with the destination ringed
and labelled "Fly here for" and the stop's name. It works with both flight map styles. Setting:
**Highlight the planned flight on the flight master's map**.

<!-- screenshot: images/flight-map.png (flight master map with the planned flight highlighted) -->

## See also

- [Guidance](guidance.md): the arrow, tooltips and nameplates
- [Travel](travel.md)
- [Troubleshooting](troubleshooting.md#the-route-isnt-drawn-on-the-map): the route isn't drawn on the map
