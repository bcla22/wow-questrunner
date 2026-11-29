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

## Larger inputs: heuristic

Above that, the solver does a local search (`solver heuristic` in `/qr debug`):

1. **Starts:** nearest neighbour from the player, plus nearest neighbour seeded with each of the
   5 stops nearest the player (2 when there are more than 20 stops). Nearest neighbour respects
   precedence: only stops whose `after` stops are done are eligible.
2. **Improvement:** 2-opt (reverse a segment) and relocate (move one stop elsewhere), repeated
   until nothing improves or 30 rounds pass. Orders that break precedence are rejected.
3. **Scoring:** every order is scored *exactly* for candidate choice and hearth placement, by a
   small dynamic program along the order. Each move is judged on the best version of that order.

The best result over all starts wins.

## Pricing a leg

`Flights.MakeCost` returns `cost(a, b)` in seconds: the cheapest of

- **walking straight there:** distance ÷ (ground speed ÷ ground path factor), on the same
  continent only, or
- **walking to one of the 6 network nodes nearest `a`**, travelling the network, and **walking
  from one of the 6 nodes nearest `b`**.

The network's nodes are known flight points and boat/zeppelin docks. The fastest time between
every pair of nodes is precomputed once per network (all-pairs shortest paths) from these edges:

| Edge | Cost |
|---|---|
| Walk between nodes on one continent | distance ÷ walking speed |
| Flight (multi-hop allowed) | flight distance ÷ 29.6 yd/s + 20 s take-off and landing + 3 s per hop |
| Boat or zeppelin between continents | 120 s wait + 150 s crossing |
| Short same-continent ferry | 120 s wait + 60 s |

With no way across between continents, the leg costs `continentCost` (300 s). Results are cached
per point pair. `explain(a, b)` reconstructs the steps of the chosen way (walk, flight, boat,
zeppelin), which the tracker and arrow show.

Constants are at the top of [`Core/Flights.lua`](../QuestRunner/Core/Flights.lua) and
[`Core/Route.lua`](../QuestRunner/Core/Route.lua).

## Never freezing the game

Route runs `Solver.Solve` inside a coroutine on an `OnUpdate` frame. Route sets `Solver.Yield` to
a hook that yields once the frame has used **8 ms**. The solver and Objectives call it
regularly in their loops. A big solve spreads over several frames, while small ones finish in
the first. A new plan cancels a solve still running.

## Testing changes

Add cases to [`tests/test_solver.lua`](../tests/test_solver.lua) for any solver change. It runs
under plain Lua 5.1 through `make test`. See [Development](development.md#tests).

## See also

- [How it works](how-it-works.md)
- [Travel](travel.md): the player's view of the same pricing
