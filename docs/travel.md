# Travel: flights, boats and the hearthstone

QuestRunner prices every leg of the route in seconds, and picks the fastest way to make it:
running straight there, or any mix of running, flight paths, boats, zeppelins, the Deeprun Tram, the
Darnassus portal and your hearthstone. This page explains what it knows about each, and the settings that tune it.

Settings are in the **Travel** section of `/qr config route`. See the
[settings reference](settings-reference.md#route-planning-travel).

## Running

Distances are straight lines. Your ground speed comes from **Ground travel speed**
(`travelSpeed`):

| Choice | Speed |
|---|---|
| `auto` (default) | Running below level 40, a mount from level 40 |
| `run` | 7 yards per second |
| `mount` | 11.2 yards per second (60% mount) |
| `epic` | 14 yards per second (100% mount) |

Real paths wind around hills, rivers and walls, so walking time is multiplied by the **Ground
path factor** (`walkFactor`, default 1.3). Raise it if the route runs where flying would be
quicker. Set it to 1 to treat every walk as a straight line.

Flight points often have mountains between them, like Ironforge and Menethil Harbor. So a walk from
near one flight point to near another that you can also fly between is counted as at least about
twice that long, until its real distance is known.

### Walking paths from Shortest Path Forever

If the [Shortest Path Forever](https://www.curseforge.com/projects/1708599) addon is installed,
QuestRunner asks it how far each walk really is. Its walking maps are built from the game's
terrain, so they go around mountains, cliffs, walls and water. **Use Shortest Path Forever's
walking paths** (`walkingPaths`, on by default) turns this on or off. Off, or without the addon,
walks are straight lines times the ground path factor.

With walking paths on:

- The route is first planned with straight lines. Before it is shown, Shortest Path Forever measures
  the walk to its first stop or flight master, so it doesn't tell you to walk and then change
  its mind. Until then the tracker says **Measuring the way to your next stop...**, or keeps showing the
  route you had.
- That takes 3 seconds at most. If the walk isn't measured by then, or you are in combat, the route is
  shown anyway, with **Still measuring the way: this may change.** in the tracker.
- The other walks are measured in the background. Where one turns out much longer than
  guessed, the route is planned again, at most every 20 seconds. If it's the walk you're on, 10
  seconds longer is enough, and that happens within a few seconds.
- The walk from where you stand, and the next few legs, are drawn on the world map along their
  bends ([Maps and minimap](maps.md#walking-paths)). The minimap line follows the path, and the
  arrow leads you along it instead of straight at the stop ([Guidance](guidance.md#the-arrow)).
- The ground path factor still applies wherever Shortest Path Forever has no answer: inside
  dungeons, before a walk is measured, or where it finds no way on foot.
- Each direction is measured on its own, since you can drop down a ledge but not climb back up it.
- Measured walks are counted as a tenth longer than a clear run, for fights and detours on the way.
  So when running and flying would take about as long, the route flies.
- Shortest Path Forever doesn't answer during combat. Measuring carries on when combat ends.
- The walks between flight points and docks that the route uses are measured too.

Only Shortest Path Forever's walking estimates are used. Its own guidance, arrow and journeys
stay as they are, and QuestRunner never starts one. `/qr debug` has a `walking paths:` line that
shows what it is doing.

## Flight paths

With **Use flight paths when faster** (`useFlights`) on, a leg goes by air when running to a flight
master, flying, and running on from where you land is quicker than running straight there.
Flights can have several hops.

Each flight is priced at about 30 yards per second in the air, plus 20 seconds to reach and talk
to the flight master, take off and land, and 3 seconds for each stop along the way.

### How flight points are learned

The game only tells an addon which flight points you know while a flight master's map is open,
and only for that continent. So QuestRunner learns them:

- **each time you open a flight master's map:** every flight point on that map is saved for
  this character;
- **from OpenMap at login**, if it's installed and has recorded flight points for this character.

Flight points from the flight master's map are matched by their id, so this works in every client
language. OpenMap records flight points by name, so on a client that isn't in English its record
may not match QuestRunner's names: open a flight master's map once on each continent instead.

Until a continent has any known flight point, the route walks there. The tracker shows a note,
and chat tells you to open a flight master on that continent once.

**Assume all flight points are known** (`flightsAssumeAll`) skips this and plans with every flight
point your faction (and class) can use. That's handy on a character that has them all. On one
that doesn't, the route sends you to flights you can't take.

Only flight points your faction can use count, plus class-only ones for your class (such as
Moonglade for druids).

## Boats and zeppelins

Boats and zeppelins your faction can take are always part of the network, whether flights are on
or not. Going to another continent always goes through one. Each crossing counts as about 2
minutes of waiting plus 2½ minutes of sailing. Short same-continent ferries, such as Rut'theran
and Feathermoon, count as the same 2-minute wait plus 1 minute.

The arrow and tracker send you to the dock ("Boat to Menethil Harbor, at Auberdine docks").
When you step off at the far end, the route is planned again from there.

Some boats only sail one way round a loop. The Alliance boat out of Menethil Harbor sails to
Southshore, then on to Auberdine, then back to Menethil. So Menethil to Auberdine is one trip
with a stop at Southshore on the way: the tracker shows "Stay aboard at Southshore docks." under
the boat. Getting off there ends the trip early, and the route is planned again from Southshore.

## The Deeprun Tram

For Alliance characters the tram between Ironforge and Stormwind is part of the network too. It
counts as 35 seconds of waiting plus 95 seconds for the ride, the walk to and from the platform and
the loading screens. When you could fly instead, the tram is only used if it saves at least 2 minutes:
less than that isn't worth a run, a wait and often a second flight master. So it's used mostly when you
don't know both flight points yet, or when you or your next stop are near an entrance.

The arrow and tracker send you to the tram's entrance in the city. Inside, the arrow steps aside,
the tracker says which station you're riding to, and the route stays as it is. The map drops the
line to the entrance and starts the route at the tram. It's planned again when you come out, at
either end.

## The Darnassus portal

The portal between Rut'theran Village and Darnassus is part of the network, both ways, and counts as
5 seconds. It's the only way between the beach and the top of Teldrassil: the route never plans a
walk up or down the tree, so a stop in Dolanaar goes through Darnassus too.

The arrow and tracker send you to the portal. The route is planned again when you come out.

## Hearthstone

With **Use hearthstone when it saves time** (`useHearth`) on, the route may use your hearthstone
once: wherever in the route it saves the most time. A hearth counts as 20 seconds (the 10-second
cast plus arriving). When it's the next step, the tracker lists "Hearth to ..." before any ride
that follows, and the arrow tells you to use it. The stop that follows it says "Use your hearthstone before this stop, it
saves about N min."

QuestRunner never guesses where your hearthstone goes. It is used only when **all** of these are
true:

- you have bound at an innkeeper, or arrived somewhere by hearthstone, since installing
  QuestRunner (that's how it learns the spot). Spots saved by version 1.9.0 or older could be
  wrong, so they are cleared once, with a message in chat;
- you haven't bound somewhere new since then. If you have, hearth once to teach it the new spot;
- the hearthstone is in your bags;
- it's not on cooldown.

`/qr debug` prints the reason when the hearth isn't used, for example
`hearth: not used - on cooldown (23 min)`.

## While flying

While you're on a flight, the arrow and tracker show where you'll land ("Flying to Lakeshire,
then ..."). The route is planned again when you land.

## See also

- [Route planning](route-planning.md)
- [Maps and minimap](maps.md#flight-master-map): the planned flight on the flight master's map
- [How the solver works](route-solver.md)
