-- Route ordering. Pure Lua: no game API calls, so tests can run it outside the client.
--
-- Visit every stop exactly once from the player, without returning. Each stop uses one of its
-- candidate positions, the hearthstone may be used once, and a stop's `after` list names stops
-- that must come before it.
--
-- Small inputs are solved exactly (Held-Karp); larger ones use nearest-neighbour starts improved
-- by 2-opt and by moving runs of stops.

local _, ns = ...
ns = ns or {}

local Solver = {}
ns.Solver = Solver

local sqrt, floor, huge = math.sqrt, math.floor, math.huge

-- Exact solve only while 2^stops * nodes^2 * 2 stays under this many relaxations.
Solver.EXACT_BUDGET = 2e6
-- Candidates per stop considered by the exact solver (nearest to the player first).
Solver.EXACT_CANDIDATES = 4
-- Above this many stops, the heuristic only tries moves that put a stop next to one of its
-- NEIGHBOURS nearest stops, so a round costs about n^2 instead of n^3.
Solver.FULL_SEARCH_STOPS = 40
Solver.NEIGHBOURS = 8
-- The longest run of stops the heuristic moves elsewhere together, such as a quest's objectives and
-- its turn-in: moving them one at a time costs more on the way, or breaks precedence.
Solver.MAX_RUN = 3
local MOVES_PER_YIELD = 16 -- moves tried in a row: on a long route each takes a while

-- Called regularly during long solves; the planner yields its coroutine here to avoid freezing.
Solver.Yield = nil

-- Tests only: when true, the heuristic checks every partial re-score against a full one.
Solver.CheckScores = false
local function maybeYield()
    if Solver.Yield then Solver.Yield() end
end
Solver.MaybeYield = maybeYield -- for the rest of the planner's work

local function dist(a, b, continentCost)
    if a.inst ~= b.inst then return continentCost end
    local dx, dy = a.x - b.x, a.y - b.y
    return sqrt(dx * dx + dy * dy)
end
Solver.Distance = dist

local function costFn(input)
    if input.cost then return input.cost end
    local cc = input.continentCost or 2500
    return function(a, b) return dist(a, b, cc) end
end
Solver.CostFn = costFn

-- What starting at this candidate of this stop costs on top, for input.prefer.
local function penalty(input, s, c)
    local p = input.prefer
    if not p or (p.stop == s and p.cand == c) then return 0 end
    return p.slack
end

-- Whether every stop in an `after` list is in `done`.
local function waitsDone(after, done)
    if after then
        for i = 1, #after do if not done[after[i]] then return false end end
    end
    return true
end

---@class SolverInput
---@field start table {x, y, inst}
---@field stops table[] each { cands = { {x, y, inst}, ... } }
---@field hearth table? {x, y, inst} when the hearthstone may be used
---@field hearthCost number? cost of using it, in the same unit as `cost` (default 150)
---@field continentCost number? cost of a leg between continents without `cost` (default 2500)
---@field cost function? cost(a, b) of travelling between two points (default: straight-line yards)
---@field fixedFirst number? stop index that must be visited first
---@field prefer table? { stop, cand, slack }: go to that stop's candidate first unless starting
---elsewhere saves more than `slack`. The slack is not part of the returned costs.
---@field seed number[]? a previous order of stop indices (some may be missing, and are put in where
---they add least): the heuristic starts from it
---@field seedSlack number? another order replaces the seed's only when it saves more than this
---@field clock function? milliseconds now; with timeLimit, the heuristic stops improving after that
---many milliseconds and returns the best order found so far
---@field timeLimit number?
---Each stop may also list `after = { stop indices }`: stops that must be visited before it (a quest's
---objectives before its turn-in). The lists must not form a cycle.

---@class SolverLeg
---@field stop number stop index
---@field cand number candidate index within that stop
---@field viaHearth boolean the hearthstone is used right before this leg
---@field cost number

---@param input SolverInput
---@return SolverLeg[] legs, number total, string method
function Solver.Solve(input)
    local stops = input.stops
    local n = #stops
    if n == 0 then return {}, 0, "empty" end

    local D = costFn(input)
    if input.fixedFirst and stops[input.fixedFirst] and stops[input.fixedFirst].after
        and #stops[input.fixedFirst].after > 0 then
        input.fixedFirst = nil -- it has to wait for other stops, so it cannot go first
    end

    -- Exact solver on a pruned candidate set, if it fits the budget.
    local pruned, nodes = {}, 0
    for s = 1, n do
        local list = {}
        for c, p in ipairs(stops[s].cands) do
            list[#list + 1] = { c = c, d = D(input.start, p) }
        end
        table.sort(list, function(a, b) return a.d < b.d end)
        local keep = {}
        for i = 1, math.min(#list, Solver.EXACT_CANDIDATES) do keep[i] = list[i].c end
        local p = input.prefer
        if p and p.stop == s then
            local kept = false
            for _, c in ipairs(keep) do kept = kept or c == p.cand end
            if not kept then keep[#keep] = p.cand end
        end
        pruned[s] = keep
        nodes = nodes + #keep
    end

    local legs, total, method
    if n <= 16 and (2 ^ n) * nodes * nodes * 2 <= Solver.EXACT_BUDGET then
        legs, total = Solver.SolveExact(input, pruned)
        method = "exact"
    else
        legs, total = Solver.SolveHeuristic(input)
        method = "heuristic"
    end
    legs, total = Solver.KeepSeed(input, legs, total)
    return legs, total, method
end

---@param input SolverInput
---@param allowed number[][] candidate indices allowed per stop
function Solver.SolveExact(input, allowed)
    local stops = input.stops
    local n = #stops
    local D = costFn(input)
    local hearth = input.hearth
    local hearthCost = input.hearthCost or 150
    local start = input.start

    -- Flatten nodes.
    local nodeStop, nodeCand, nodePt = {}, {}, {}
    local stopNodes = {}
    for s = 1, n do
        stopNodes[s] = {}
        for _, c in ipairs(allowed[s]) do
            local id = #nodeStop + 1
            nodeStop[id], nodeCand[id], nodePt[id] = s, c, stops[s].cands[c]
            stopNodes[s][#stopNodes[s] + 1] = id
        end
    end
    local N = #nodeStop

    local pow = {}
    for s = 1, n do pow[s] = 2 ^ (s - 1) end
    local full = 2 ^ n - 1

    -- Pairwise distances.
    local M = {}
    for u = 1, N do
        M[u] = {}
        for v = 1, N do M[u][v] = D(nodePt[u], nodePt[v]) end
    end
    local fromHearth = {}
    if hearth then
        for v = 1, N do fromHearth[v] = hearthCost + D(hearth, nodePt[v]) end
    end

    -- dp[h][mask * N + u] = best cost; par[h][...] = previous state encoded as (h, mask, u, viaHearth).
    local dp = { [0] = {}, [1] = {} }
    local parH, parIdx, viaH = { [0] = {}, [1] = {} }, { [0] = {}, [1] = {} }, { [0] = {}, [1] = {} }

    local firstStops = {}
    local after = {}
    for s = 1, n do
        local a = stops[s].after
        if a and #a > 0 then after[s] = a end
    end
    if input.fixedFirst then firstStops[1] = input.fixedFirst else
        for s = 1, n do if not after[s] then firstStops[#firstStops + 1] = s end end
    end
    for _, s in ipairs(firstStops) do
        for _, v in ipairs(stopNodes[s]) do
            local idx = pow[s] * N + v
            local pen = penalty(input, s, nodeCand[v])
            dp[0][idx] = D(start, nodePt[v]) + pen
            if hearth then
                local ch = fromHearth[v] + pen
                dp[1][idx] = ch
                viaH[1][idx] = true
            end
        end
    end

    local has = {}
    local open = {} -- the stops that can come next: not visited, nothing left to wait for
    for mask = 1, full do
        if mask % 32 == 0 then maybeYield() end
        for s = 1, n do has[s] = floor(mask / pow[s]) % 2 == 1 end
        local nOpen = 0
        for t = 1, n do
            if not has[t] and waitsDone(after[t], has) then
                nOpen = nOpen + 1
                open[nOpen] = t
            end
        end
        for h = 0, 1 do
            local dph = dp[h]
            for s = 1, n do
                if has[s] then
                    for _, u in ipairs(stopNodes[s]) do
                        local base = dph[mask * N + u]
                        if base then
                            local Du = M[u]
                            for o = 1, nOpen do
                                local t = open[o]
                                local nmask = mask + pow[t]
                                for _, v in ipairs(stopNodes[t]) do
                                    local idx = nmask * N + v
                                    local c = base + Du[v]
                                    local cur = dph[idx]
                                    if not cur or c < cur then
                                        dph[idx] = c
                                        parH[h][idx], parIdx[h][idx], viaH[h][idx] = h, mask * N + u, false
                                    end
                                    if h == 0 and hearth then
                                        local c2 = base + fromHearth[v]
                                        local cur2 = dp[1][idx]
                                        if not cur2 or c2 < cur2 then
                                            dp[1][idx] = c2
                                            parH[1][idx], parIdx[1][idx], viaH[1][idx] = 0, mask * N + u, true
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    local bestH, bestIdx, best = nil, nil, huge
    for h = 0, 1 do
        for u = 1, N do
            local c = dp[h][full * N + u]
            if c and c < best then best, bestH, bestIdx = c, h, full * N + u end
        end
    end

    -- Reconstruct backwards.
    local rev = {}
    local h, idx = bestH, bestIdx
    while idx do
        local u = idx % N
        if u == 0 then u = N end
        rev[#rev + 1] = { stop = nodeStop[u], cand = nodeCand[u], viaHearth = viaH[h][idx] and true or false, cost = 0 }
        local ph, pidx = parH[h][idx], parIdx[h][idx]
        h, idx = ph, pidx
    end
    local legs = {}
    for i = #rev, 1, -1 do legs[#legs + 1] = rev[i] end
    return legs, Solver.FillCosts(input, legs)
end

function Solver.FillCosts(input, legs)
    local D = costFn(input)
    local hearthCost = input.hearthCost or 150
    local prev = input.start
    local total = 0
    for _, leg in ipairs(legs) do
        local p = input.stops[leg.stop].cands[leg.cand]
        if leg.viaHearth and input.hearth then
            leg.cost = hearthCost + D(input.hearth, p)
        else
            leg.viaHearth = false
            leg.cost = D(prev, p)
        end
        total = total + leg.cost
        prev = p
    end
    return total
end

---@param pos table? reused for the stops' positions, for a caller that checks many whole orders
local function feasible(stops, order, pos)
    local placed = false
    for i = 1, #order do
        local a = stops[order[i]].after
        if a and #a > 0 then
            if not placed then
                placed, pos = true, pos or {}
                for k = 1, #order do pos[order[k]] = k end
            end
            for _, r in ipairs(a) do
                if (pos[r] or 0) > i then return false end
            end
        end
    end
    return true
end

-- One DP layer: from the previous stop's candidates (pts, with best costs before (c0) and after
-- (c1) the hearth) to cands, written to n0/n1. bk gets the back pointers { h, prevCand, hearthUsed }.
local function layer(D, hearth, hearthCost, pts, c0, c1, cands, n0, n1, bk)
    local np = #pts
    for c = 1, #cands do
        local p = cands[c]
        -- h = 0: plain walk from any previous candidate.
        local best0, arg0 = huge, nil
        for pc = 1, np do
            local v = c0[pc]
            if v then
                v = v + D(pts[pc], p)
                if v < best0 then best0, arg0 = v, pc end
            end
        end
        n0[c] = best0
        bk[0][c] = { 0, arg0, false }
        if hearth then
            -- h = 1: either used earlier (walk), or used right now from any previous state.
            local best1, arg1 = huge, nil
            for pc = 1, np do
                local v = c1[pc]
                if v then
                    v = v + D(pts[pc], p)
                    if v < best1 then best1, arg1 = v, { 1, pc, false } end
                end
            end
            local jump = hearthCost + D(hearth, p)
            for pc = 1, np do
                local v = c0[pc]
                if v and v + jump < best1 then best1, arg1 = v + jump, { 0, pc, true } end
            end
            n1[c] = best1
            bk[1][c] = arg1
        end
    end
end

-- Adds input.prefer's slack to the first layer of an order that starts at stop s.
local function penalise(input, s, n0, n1)
    if not input.prefer then return end
    for c = 1, #input.stops[s].cands do
        local pen = penalty(input, s, c)
        n0[c] = n0[c] + pen
        if n1 then n1[c] = n1[c] + pen end
    end
end

---Best candidates and hearth placement for a fixed order; exact, and huge when infeasible.
---@return number cost, number[]? cands, number? hearthAt (leg index the hearth precedes)
local function evalOrder(input, order)
    local stops = input.stops
    if not feasible(stops, order) then return huge end
    local D = costFn(input)
    local hearth = input.hearth
    local hearthCost = input.hearthCost or 150
    local m = #order
    -- cost[h][c] for the current layer; back: each layer's back pointers.
    local prevPts = { input.start }
    local prevCost = { [0] = { 0 }, [1] = hearth and {} or nil }
    local back = {}
    for i = 1, m do
        local cands = stops[order[i]].cands
        local cur = { [0] = {}, [1] = hearth and {} or nil }
        back[i] = { [0] = {}, [1] = {} }
        layer(D, hearth, hearthCost, prevPts, prevCost[0], prevCost[1], cands, cur[0], cur[1], back[i])
        if i == 1 then penalise(input, order[1], cur[0], cur[1]) end
        prevPts, prevCost = cands, cur
    end
    local best, bh, bc = huge, 0, 1
    for h = 0, hearth and 1 or 0 do
        for c, v in pairs(prevCost[h]) do
            if v < best then best, bh, bc = v, h, c end
        end
    end
    local chosen, hearthAt = {}, nil
    local h, c = bh, bc
    for i = m, 1, -1 do
        chosen[i] = c
        local b = back[i][h][c]
        if b[3] then hearthAt = i end
        h, c = b[1], b[2]
    end
    return best, chosen, hearthAt
end
Solver.EvalOrder = evalOrder

local function nearestCand(D, stop, from)
    local best, bp = huge, nil
    for _, p in ipairs(stop.cands) do
        local d = D(from, p)
        if d < best then best, bp = d, p end
    end
    return bp
end

local function ready(stop, used) return waitsDone(stop.after, used) end

-- input.seed, the previous order, with the stops it lacks put in where they add least. Nil if it can't
-- be kept in order (a stop that must wait for one placed after it).
local function seedOrder(input)
    local stops, n, start = input.stops, #input.stops, input.start
    local D, fixed = costFn(input), input.fixedFirst
    local lo = fixed and 2 or 1
    local order, used = {}, {}
    if fixed then order[1], used[fixed] = fixed, true end
    for _, s in ipairs(input.seed) do
        if stops[s] and not used[s] then order[#order + 1], used[s] = s, true end
    end
    if not feasible(stops, order) then return nil end
    local rep = {}
    for s = 1, n do rep[s] = nearestCand(D, stops[s], start) end
    local function point(k) return k == 0 and start or rep[order[k]] end
    while #order < n do
        local placed = false
        for s = 1, n do
            if not used[s] and ready(stops[s], used) then
                maybeYield()
                local pos = {}
                for k = 1, #order do pos[order[k]] = k end
                local from, hi = lo, #order + 1
                for _, r in ipairs(stops[s].after or {}) do from = math.max(from, pos[r] + 1) end
                for k = 1, #order do
                    for _, r in ipairs(stops[order[k]].after or {}) do
                        if r == s and k < hi then hi = k end
                    end
                end
                if from > hi then return nil end
                local bestK, bestD = from, huge
                for k = from, hi do
                    local a, b = point(k - 1), (k <= #order) and point(k) or nil
                    local d = D(a, rep[s]) + (b and (D(rep[s], b) - D(a, b)) or 0)
                    if d < bestD then bestK, bestD = k, d end
                end
                table.insert(order, bestK, s)
                used[s], placed = true, true
            end
        end
        if not placed then return nil end
    end
    return order
end

-- layer() for the local search, which scores thousands of orders and needs no back pointers: candidates are
-- numbered (the start is 1) and each pair's cost is looked up by number, asked for only once.
-- Returns ids[s] = the numbers of stop s's candidates, and the layer function.
local function indexedScoring(input)
    local stops, n = input.stops, #input.stops
    local D = costFn(input)
    local hearth, hearthCost = input.hearth, input.hearthCost or 150
    local points, ids = { input.start }, {}
    for s = 1, n do
        ids[s] = {}
        for c, p in ipairs(stops[s].cands) do
            points[#points + 1] = p
            ids[s][c] = #points
        end
    end
    local M, jumps = {}, {} -- M[a][b]: from a to b; jumps[b]: by hearthstone, then to b
    for i = 1, #points do M[i] = {} end
    local function measure(a, b)
        local d = D(points[a], points[b])
        M[a][b] = d
        return d
    end

    local function score(prev, c0, c1, cands, n0, n1)
        local np = #prev
        for c = 1, #cands do
            local p = cands[c]
            local best0, best1 = huge, huge
            if hearth then
                local jump = jumps[p]
                if not jump then
                    jump = hearthCost + D(hearth, points[p])
                    jumps[p] = jump
                end
                for k = 1, np do
                    local a = prev[k]
                    local d = M[a][p] or measure(a, p)
                    local v0, v1 = c0[k], c1[k] -- c1 is empty before the first stop
                    if v0 + d < best0 then best0 = v0 + d end
                    if v0 + jump < best1 then best1 = v0 + jump end
                    if v1 and v1 + d < best1 then best1 = v1 + d end
                end
                n1[c] = best1
            else
                for k = 1, np do
                    local a = prev[k]
                    local v = c0[k] + (M[a][p] or measure(a, p))
                    if v < best0 then best0 = v end
                end
            end
            n0[c] = best0
        end
    end

    return ids, score
end

local function legsOf(input, order)
    local _, chosen, hearthAt = evalOrder(input, order)
    local legs = {}
    for i, s in ipairs(order) do
        legs[i] = { stop = s, cand = chosen[i], viaHearth = i == hearthAt, cost = 0 }
    end
    return legs, Solver.FillCosts(input, legs)
end

-- The solved legs and total, or the seed's when they save no more than seedSlack over it.
-- input.prefer's slack isn't added to seedSlack: an order that left the preferred stop for a better
-- one has beaten that slack already, and one that goes there isn't given up for the seed.
function Solver.KeepSeed(input, legs, total)
    local order = input.seed and (input.seedSlack or 0) > 0 and seedOrder(input)
    if not order then return legs, total end
    local p = input.prefer
    if p and legs[1].stop == p.stop and order[1] ~= p.stop then return legs, total end
    local kept, cost = legsOf(input, order)
    if cost - total > input.seedSlack then return legs, total end
    return kept, cost
end

-- Slides the `len` stops starting at position `from` along the order until they start at `to`: each stop
-- the run passes goes to its other end.
local function moveRun(order, from, to, len)
    while from < to do
        table.insert(order, from, table.remove(order, from + len))
        from = from + 1
    end
    while from > to do
        from = from - 1
        table.insert(order, from + len, table.remove(order, from))
    end
end

function Solver.SolveHeuristic(input)
    local stops = input.stops
    local n = #stops
    local D = costFn(input)
    local start = input.start
    local fixed = input.fixedFirst
    local lo = fixed and 2 or 1

    local function nearestNeighbour(first)
        local order, used = {}, {}
        local cur = start
        if first then order[1] = first; used[first] = true; cur = nearestCand(D, stops[first], start) end
        while #order < n do
            maybeYield()
            local best, bs = huge, nil
            for s = 1, n do
                if not used[s] and ready(stops[s], used) then
                    local d = D(cur, nearestCand(D, stops[s], cur))
                    if d < best then best, bs = d, s end
                end
            end
            order[#order + 1] = bs
            used[bs] = true
            cur = nearestCand(D, stops[bs], cur)
        end
        return order
    end

    -- near[s][t]: t is among s's nearest stops, straight line between their nearest candidates.
    -- Each pair is measured once, and each stop keeps only its K nearest, by insertion.
    local near
    if n > Solver.FULL_SEARCH_STOPS then
        local K = Solver.NEIGHBOURS
        local cc = input.continentCost or 2500
        local bestT, bestD = {}, {}
        for s = 1, n do bestT[s], bestD[s] = {}, {} end
        local function keep(s, t, d)
            local ts, ds = bestT[s], bestD[s]
            local m = #ts
            if m == K and d >= ds[m] then return end
            local k = (m < K) and m + 1 or m
            while k > 1 and ds[k - 1] > d do
                ts[k], ds[k] = ts[k - 1], ds[k - 1]
                k = k - 1
            end
            ts[k], ds[k] = t, d
        end
        for s = 1, n do
            maybeYield()
            for t = s + 1, n do
                local d = huge
                for _, a in ipairs(stops[s].cands) do
                    for _, b in ipairs(stops[t].cands) do
                        local x = dist(a, b, cc)
                        if x < d then d = x end
                    end
                end
                keep(s, t, d)
                keep(t, s, d)
            end
        end
        near = {}
        for s = 1, n do
            local set = {}
            for _, t in ipairs(bestT[s]) do set[t] = true end
            near[s] = set
        end
    end
    local function close(a, b) return near[a][b] or near[b][a] end

    local hearth = input.hearth
    local ids, scoreLayer = indexedScoring(input)
    local positions = {} -- for feasible
    local waits = {} -- waits[s][r]: stop s must come after stop r
    for s = 1, n do
        waits[s] = {}
        for _, r in ipairs(stops[s].after or {}) do waits[s][r] = true end
    end
    local clock, deadline = input.clock, nil
    if clock and input.timeLimit then deadline = clock() + input.timeLimit end
    local function late() return deadline ~= nil and clock() > deadline end

    -- Whether a layer's costs (s0/s1) are nowhere below another's (b0/b1) for the same candidates.
    local function noCheaper(s0, s1, b0, b1, count)
        for c = 1, count do
            if s0[c] < b0[c] or (s1 and s1[c] < b1[c]) then return false end
        end
        return true
    end

    -- A move only changes the order from some position on, so the layers before it are kept
    -- (pts/c0/c1[k]: state after k stops) and only the rest is rescored. Past the last position a move
    -- changed, the stops are the same as in the kept layers, so a move no cheaper there in any state
    -- can't end up cheaper and is dropped.
    -- longer: the order is one the cheaper moves can't improve, so begin with moving runs of stops.
    local function localSearch(order, longer)
        local pts, c0, c1 = { [0] = { 1 } }, { [0] = { 0 } }, { [0] = hearth and {} or false }
        local best = huge
        local bufA0, bufA1, bufB0, bufB1 = {}, hearth and {} or false, {}, hearth and {} or false
        -- Keeps the layers of the order as it is now; those before position `from` are kept already.
        local function keepLayers(from)
            for i = from, n do
                local cands = ids[order[i]]
                local n0, n1 = {}, hearth and {} or false
                scoreLayer(pts[i - 1], c0[i - 1], c1[i - 1], cands, n0, n1)
                if i == 1 then penalise(input, order[1], n0, n1) end
                pts[i], c0[i], c1[i] = cands, n0, n1
            end
        end
        -- The order's score, or huge once it is sure not to beat `best`. from, to: the positions the move
        -- changed. ordered: the order is known to respect precedence.
        local function score(from, to, ordered)
            if not ordered and not feasible(stops, order, positions) then return huge end
            local p, s0, s1 = pts[from - 1], c0[from - 1], c1[from - 1]
            local w0, w1, o0, o1 = bufA0, bufA1, bufB0, bufB1
            for i = from, n do
                local cands = ids[order[i]]
                scoreLayer(p, s0, s1, cands, w0, w1)
                if i == 1 then penalise(input, order[1], w0, w1) end
                p, s0, s1 = cands, w0, w1
                w0, w1, o0, o1 = o0, o1, w0, w1
                if i > to and noCheaper(s0, s1, c0[i], c1[i], #cands) then
                    if Solver.CheckScores and evalOrder(input, order) < best then
                        error(("dropped at %d, but its full score %s beats %s"):format(i, evalOrder(input, order), best))
                    end
                    return huge
                end
            end
            local total = huge
            for c = 1, #p do
                local v = s0[c]
                if v < total then total = v end
                if s1 then
                    v = s1[c]
                    if v < total then total = v end
                end
            end
            if Solver.CheckScores and total ~= evalOrder(input, order) then
                error(("score from %d is %s, a full score says %s"):format(from, total, evalOrder(input, order)))
            end
            return total
        end

        best = score(1, n)
        keepLayers(1)
        local improved, rounds = true, 0
        -- Out of time: stop between moves, so the order is always a whole one.
        local stopped = false
        -- The first and last position the `len` stops at i can move to before precedence stops them.
        local function reach(i, len)
            local from, till = i, i
            local function free(other, ahead)
                for k = i, i + len - 1 do
                    if ahead and waits[other][order[k]] or not ahead and waits[order[k]][other] then return false end
                end
                return true
            end
            while from > lo and free(order[from - 1], false) do from = from - 1 end
            while till + len <= n and free(order[till + len], true) do till = till + 1 end
            return from, till
        end
        -- Moves each run of `len` stops to where it saves most.
        local function relocate(len)
            local last = n - len + 1 -- the last position a run can start at
            for i = lo, last do
                maybeYield()
                if stopped or late() then stopped = true; return end
                local at, bestJ, bestC = i, nil, best - 1e-6
                local ordered = best < huge -- a start that puts input.prefer first may not be
                local from, till = lo, last
                if ordered then from, till = reach(i, len) end
                for j = from, till do
                    if j % MOVES_PER_YIELD == 0 then maybeYield() end
                    if j ~= i then
                        moveRun(order, at, j, len)
                        at = j
                        local before, after = order[j - 1], order[j + len]
                        if not near or j == lo or close(before, order[j]) or (after and close(order[j + len - 1], after)) then
                            local c = score(math.min(i, j), math.max(i, j) + len - 1, ordered)
                            if c < bestC then bestC, bestJ = c, j end
                        end
                    end
                end
                moveRun(order, at, bestJ or i, len)
                if bestJ then
                    best, improved = bestC, true
                    keepLayers(math.min(i, bestJ))
                end
            end
        end
        while improved and rounds < 30 and not stopped do
            improved, rounds = false, rounds + 1
            if not longer or rounds > 1 then
                for i = lo, n - 1 do
                    maybeYield()
                    if late() then stopped = true; break end
                    for j = i + 1, n do
                        if j % MOVES_PER_YIELD == 0 then maybeYield() end
                        -- Reversing i..j joins order[i - 1] to order[j] and order[i] to order[j + 1].
                        if not near or i == lo or close(order[i - 1], order[j]) or (j < n and close(order[i], order[j + 1])) then
                            local a, b = i, j
                            while a < b do order[a], order[b] = order[b], order[a]; a, b = a + 1, b - 1 end
                            local c = score(i, j)
                            if c < best - 1e-6 then
                                best, improved = c, true
                                keepLayers(i)
                            else
                                a, b = i, j
                                while a < b do order[a], order[b] = order[b], order[a]; a, b = a + 1, b - 1 end
                            end
                        end
                    end
                end
                relocate(1)
            end
            for len = 2, longer and Solver.MAX_RUN or 1 do
                if not improved then relocate(len) end
            end
        end
        return order, best
    end

    -- Starts: the previous order when given, nearest neighbour from the player, plus nearest
    -- neighbour seeded with each of the stops nearest to the player (bounded so large inputs stay
    -- fast). Past the time limit no further start is tried.
    local seeded = input.seed and seedOrder(input)
    local seeds = { false }
    if not fixed then
        local byDist = {}
        for s = 1, n do
            if ready(stops[s], {}) then byDist[#byDist + 1] = { s = s, d = D(start, nearestCand(D, stops[s], start)) } end
        end
        table.sort(byDist, function(a, b) return a.d < b.d end)
        for i = 1, math.min(#byDist, n <= 20 and 5 or 2) do seeds[#seeds + 1] = byDist[i].s end
        if input.prefer then seeds[#seeds + 1] = input.prefer.stop end
    end

    -- Longer runs wait until every start had its cheaper moves: out of time, they must not have cost a start.
    local found, known = {}, {} -- the distinct orders the starts end at: { order, cost }
    local function add(order, cost)
        local key = table.concat(order, ",")
        if not known[key] then
            known[key] = true
            found[#found + 1] = { order = order, cost = cost }
        end
    end
    if seeded then add(localSearch(seeded)) end
    -- Nearest neighbour from the player usually is one of the others: search each start once.
    local tried = {}
    for _, seed in ipairs(seeds) do
        if #found > 0 and late() then break end
        local o = nearestNeighbour(fixed or seed or nil)
        local key = table.concat(o, ",")
        if not tried[key] then
            tried[key] = true
            add(localSearch(o))
        end
    end
    table.sort(found, function(a, b) return a.cost < b.cost end)
    local bestOrder, bestCost = found[1].order, found[1].cost
    for _, f in ipairs(found) do
        if late() then break end
        local order, cost = localSearch(f.order, true)
        if cost < bestCost then bestOrder, bestCost = order, cost end
    end

    return legsOf(input, bestOrder)
end

return Solver
