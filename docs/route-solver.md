# How the solver works

[`Core/Solver.lua`](../QuestRunner/Core/Solver.lua) decides the order of the stops. This page
describes the problem it solves, the two algorithms it picks between, and how travel is priced by
[`Core/Flights.lua`](../QuestRunner/Core/Flights.lua). The solver is pure Lua with no game API
calls, so [`tests/test_solver.lua`](../tests/test_solver.lua) runs it outside the game.

## The problem

Start at the player. Visit every stop exactly once, and don't return. In addition:

- **Each stop has candidates.** An NPC may stand in several places, and an objective may be done
  in several areas. Exactly one candidate per stop is used, and choosing it is part of the
  problem.
- **The hearthstone may be used once:** a jump from wherever you are to the hearth point, for a
  fixed cost (20 seconds), before any stop.
- **Precedence.** A stop's `after` list names stops that must come first. This keeps each open
  quest's turn-in after its objectives. The lists must not form a cycle.
- **An optional fixed first stop** (`fixedFirst`), set by "Go here next". It's dropped if that stop
  has to wait for others.

This is an asymmetric travelling-salesman *path* with choice of location per stop (a generalised
TSP) plus precedence constraints. It's NP-hard, so exact solving is kept to small inputs.

## Input

```lua
Solver.Solve({
    start  = { x, y, inst },                 -- the player, in world yards
    stops  = { { cands = { {x, y, inst}, ... }, after = { stopIndex, ... } }, ... },
    hearth = { x, y, inst } or nil,          -- when usable now
    hearthCost = 20,                         -- seconds
    cost   = function(a, b) ... end,         -- seconds; default straight-line yards
    continentCost = 300,                     -- fallback between continents without `cost`
    fixedFirst = stopIndex or nil,
    prefer = { stop, cand, slack } or nil,   -- see Holding the first stop
    seed = { stopIndex, ... } or nil,        -- the previous order, see Starting from the last route
    seedSlack = 20,                          -- seconds another order must save to replace the seed's
    clock = function() ... end,              -- milliseconds now; with timeLimit, see Time limit
    timeLimit = 1000,
})
--> legs { { stop, cand, viaHearth, cost }, ... }, total, method ("exact" | "heuristic" | "empty")
```

[`Core/Route.lua`](../QuestRunner/Core/Route.lua) builds this table. Everything game-specific
(positions, costs, the hearth) comes in through it.

## Exact: Held-Karp

For small inputs the solver uses Held-Karp dynamic programming over (set of visited stops,
current candidate, hearth used yet). It's exact: the result is the optimal route for the given
costs.

To keep it bounded, each stop keeps only its **4 candidates nearest to the player**
(`EXACT_CANDIDATES`). Held-Karp runs only when there are at most **16 stops** and
`2^stops × candidates² × 2` stays under **2 million** relaxations (`EXACT_BUDGET`). `/qr debug`
shows `solver exact`.

Only the best cost of each state is kept, not where it came from, which would take four times the
memory (10 MB for 12 stops). The route is read back from the end: before each stop comes the state
that gives the least cost with the leg to it.

## Larger inputs: heuristic

Above that, the solver does a local search (`solver heuristic` in `/qr debug`):

1. **Starts:** the previous order when there is one (`seed`, below), nearest neighbour from the
   player, plus nearest neighbour seeded with each of the 5 stops nearest the player (2 when
   there are more than 20 stops). Nearest neighbour respects precedence: only stops whose `after`
   stops are done are eligible. Starts that come out as the same order are searched once.
2. **Improvement:** 2-opt (reverse a segment) and relocate (move one stop elsewhere), repeated
   until nothing improves or 30 rounds pass. Orders that break precedence are rejected. When a
   round finds nothing, runs of 2 and then 3 stops (`MAX_RUN`), such as a quest's objectives with
   its turn-in, are moved together in the same order. On random routes of 13 to 60 stops that
   shortens between one route in six and over half of them, by 0.6 to 1.8% on average and up to
   19%, for 1.1 to 1.9 times the CPU time. A run is only tried where precedence lets it go. The
   longer runs come after every start has had the cheaper moves, on the distinct orders those
   reached, best first, so they only use time that is left. Above 40 stops (`FULL_SEARCH_STOPS`) a
   move is only tried when it puts a stop next to one of its 8 nearest stops (`NEIGHBOURS`, by
   straight line between their nearest candidates), so a round
   costs about n² scores instead of n³. On random routes this keeps within a few percent of the
   full search and is several times faster: 80 stops take up to about a second of CPU.
3. **Scoring:** every order is scored *exactly* for candidate choice and hearth placement, by a
   small dynamic program along the order. Each move is judged on the best version of that order.
   A move changes the order only from some position on, so the program's layers before that
   position are kept and only the rest is scored again. Past the last position it changed, the
   stops are the same as before the move, so once no state there costs less than it did, the move
   can't win and is dropped without scoring the rest. The routes are the same as with full scores
   (`Solver.CheckScores`, on in the tests, compares every score and every dropped move with a full
   one). Candidates are numbered for this, and each pair's
   travel cost is asked for once, then looked up by number (`indexedScoring`).

The best result over all starts wins.

### Starting from the last route

`input.seed` is a previous order of stop indices, some of them possibly gone. The stops it lacks
are put in where they add least (by their candidate nearest the player), keeping precedence; if
that can't be done, the seed is dropped. The heuristic improves the seed like any start. Whichever
solver ran, the seed's own order is returned unless the solved one saves more than `seedSlack`
(`Solver.KeepSeed`). Route passes the last route's order with a
20-second slack, so a re-plan keeps the order the player is following unless a clearly better one
turns up.

### Time limit

With `input.clock` (milliseconds) and `input.timeLimit`, the heuristic stops improving once the
clock passes the limit, between moves, so the order is always a whole, valid one, and tries no
further starts or longer runs. At least one start is always finished. Route gives each solve 1
second of CPU,
which covers about 80 stops in full; past that, the route is the best found so far (on random
routes with 120 stops, about 7% longer than a full search, less after a re-plan from it).

## Pricing a leg

`Flights.MakeCost` returns `cost(a, b)` in seconds: the cheapest of

- **walking straight there:** distance ÷ (ground speed ÷ ground path factor), on the same
  continent only, or the yards Shortest Path Forever measured along its walking map ÷ ground
  speed, once known (see [Walking paths](#walking-paths)), or
- **walking to one of the 6 network nodes nearest `a`**, travelling the network, and **walking
  from one of the 6 nodes nearest `b`**. Only ways with a ride in them count here: walking by way of a
  node is never quicker than walking straight there.

The network's nodes are known flight points and boat/zeppelin docks, tram stations and portals. The fastest time between
every pair of nodes is precomputed once per network (all-pairs shortest paths) from these edges:

| Edge | Cost |
|---|---|
| Walk between nodes on one continent | measured distance ÷ ground speed × 1.1, else straight line ÷ walking speed, or the linked walk below |
| Flight (multi-hop allowed) | flight distance ÷ 29.6 yd/s + 20 s take-off and landing + 3 s per hop |
| Boat or zeppelin between continents | 120 s wait + 150 s crossing |
| Short same-continent ferry | 120 s wait + 60 s |
| Deeprun Tram (Alliance) | 35 s wait + 95 s inside |
| Portal (Rut'theran Village and Darnassus) | 5 s |

**Linked walks.** A straight line between two flight points often crosses mountains. For flight points
with a flight between them, `linked[i][j]` is the measured walk, or twice the straight-line guess
(`LINKED_WALK`). An unmeasured walk that starts within 500 yd (`ANCHOR`) of one and ends within 500 yd
of another costs at least that, less the walks to the two flight points (the triangle inequality).
A walk measured from the flight point near either end bounds it the same way, so what was measured
where the player landed still counts once they have moved.

**The tram.** The tram is kept out of the all-pairs times. `best` prices the quickest way through it
separately. Where it replaces a flight it must save `TRAM_SAVES` (120 s); over any other way, also one
that takes the same flights and then runs, it only has to be quicker. The leg's cost is always the real time of the way chosen.

**No walk.** Teldrassil's treetop shares a continent with the beach below it, but nobody walks between
them. `Flights.NoWalk` rules out every walk across `TREETOP_NORTH`, a line north of which Kalimdor has
only the treetop, which leaves the portal.

With no way across between continents, the leg costs `continentCost` (300 s). Results are cached
per point pair. `explain(a, b)` reconstructs the steps of the chosen way (walk, flight, boat,
zeppelin, tram, portal), which the tracker and arrow show.

Constants are at the top of [`Core/Flights.lua`](../QuestRunner/Core/Flights.lua) and
[`Core/Route.lua`](../QuestRunner/Core/Route.lua).

## Walking paths

[`Core/Walks.lua`](../QuestRunner/Core/Walks.lua) feeds Shortest Path Forever's (SPF) walking
distances into the same cost function when SPF is installed and `walkingPaths` is on. The solver
itself doesn't change. It still only calls `cost(a, b)`.

- **Measuring.** After each `ROUTE_UPDATED`, Walks queues one `EstimateWalks` search from every
  point the route walks from: the start, every stop, the hearth, and the flight points and docks
  it walks or flies from. Each search goes to the 6 flight points or docks nearest that point,
  however far, then to the route's stop spawns and the flight points and docks the route uses,
  within 6000 yd, at most 200 targets. A far flight point left at its straight-line guess would
  beat a nearer one that was measured. SPF runs one search per caller at a time, under its own
  frame budget, so the searches go one after another. A search refused in combat waits for
  `PLAYER_REGEN_ENABLED`.
- **Caching.** Answers are kept for the session in 8-yard squares, each direction on its own: a way
  down over ledges can be far shorter than the way back up. The opposite direction only stands in
  until a walk's own is measured.
  They are dropped when SPF's `NavVersion()` changes or the setting is switched. A walk SPF found
  no way for keeps the straight-line guess.
- **Pricing.** `Flights.MakeCost` asks `Flights.WalkTime` (which asks `Walks.Time`) first, for direct walks and for the walks
  to and from network nodes. A measured walk costs yards ÷ ground speed × 1.1 (`Flights.SLOWDOWN`),
  without the path factor. The tenth stands for fights, dismounts and detours, so a flight wins
  over a run that is only as quick on paper.
  Walks between network nodes are priced when the network is built, so it is rebuilt before the
  re-plan when one was measured.
- **Re-planning.** When an answer differs from what the planner counted (`Flights.PlannedWalk`) by more than 15% and
  10 s, Walks calls `Route.Refine()` once the queue is empty, at most every 20 s. When it is the
  walk you are on that turned out longer, 10 s is enough whatever its length (15% of an 8 minute run is
  over a minute, and a flight can win by less), it doesn't wait for the queue, and 3 s is enough between
  plans: until then the route may show a walk where it should fly. That plan keeps
  a stop the player chose to do first. A refined route doesn't search from its own start again,
  since that would only lead to another re-plan while you walk. So measuring ends once the
  route's stops are known. Instead, the last walk to each place measured from where you stood
  (`Walks.FromYou`) keeps counting within 500 yd of there, less the way you've moved. The live path
  below is such a measurement too: when it is over 10 s longer than planned, the route is
  planned again. The first answer from where you stand is held against what the route counted when
  it was made (`leg.walk`), since other walks measured meanwhile can raise what the planner counts now.
- **Paths.** `WalkPath` gives the bends of the walks in the next 4 legs for the world map. A
  separate live path from `"player"` to the arrow's target is asked for again every 25 yd you move
  (at most every 3 s), or when you stray more than 20 yd from it. `Util.PathAhead` skips bends
  you've already passed (beyond them both along the way in and the way out).
  `Walks.Steer(target)` returns the next such bend at least 12 yd ahead and the yards left along
  the path, for the first leg's time and for TomTom's waypoint when its arrow can't be steered.
  `Walks.Aim(target)` is where the arrow points: `Util.PathAim` takes the farthest spot within 70 yd
  along the path whose straight line from your nearest spot on the path stays within 8 yd of every
  bend between, and at least 12 yd on. The minimap line draws the live path itself.

## Holding the first stop

`input.prefer` names a stop, one of its candidates and a slack. Every order that starts elsewhere
is scored that much higher, so the preferred one wins unless another saves more than the slack. The
returned costs don't include it. The planner uses it for the objective area the player is working
in, see
[Holding the area you're working in](how-it-works.md#holding-the-area-youre-working-in).

## Never freezing the game

Route runs `Solver.Solve` inside a coroutine on an `OnUpdate` frame. Route sets `Solver.Yield` to
a hook that yields once the frame has used **4 ms**. The solver, Objectives and the travel network's
build (`Flights.Network`) call it regularly in their loops. A big solve spreads over several frames,
while small ones finish in the first. A network that goes out of date while it is built, such as when
a flight point is learned, is built again. A new plan cancels a solve still running. Quests handed in or finished meanwhile are
taken out of the route before it is published.

## Testing changes

Add cases to [`tests/test_solver.lua`](../tests/test_solver.lua) for any solver change. It runs
under plain Lua 5.1 through `make test`. See [Development](development.md#tests).

## See also

- [How it works](how-it-works.md)
- [Travel](travel.md): the player's view of the same pricing
