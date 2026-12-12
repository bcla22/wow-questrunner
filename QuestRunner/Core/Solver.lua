-- Route ordering. Pure Lua: no game API calls, so tests can run it outside the client.
--
-- Problem: start at the player, visit every stop exactly once, do not return. Each stop has one
-- or more candidate positions (an NPC can have several spawns); exactly one is used. Optionally
-- the hearthstone may be used once: a jump from wherever you are to the hearth point for a fixed
-- cost.
--
-- Stops may also be ordered: a stop's `after` list names stops that must come before it.
--
-- Small problems are solved exactly (Held-Karp dynamic programming over subsets of stops). Larger
-- ones use nearest-neighbour starts improved by 2-opt and relocate moves, with every order scored
-- exactly for candidate choice and hearth placement. A move re-scores only the part of the order it
-- changed: the scoring layers before it are kept.

local _, ns = ...
ns = ns or {}

local Solver = {}
ns.Solver = Solver

local sqrt, floor, huge = math.sqrt, math.floor, math.huge

-- Exact solve only while 2^stops * nodes^2 * 2 stays under this many relaxations.
Solver.EXACT_BUDGET = 2e6
-- Candidates per stop considered by the exact solver (nearest to the player first).
Solver.EXACT_CANDIDATES = 4

-- Optional hook called regularly during long solves. The route planner sets it to yield its
-- coroutine when the frame's time budget is used up, so big solves never freeze the game.
Solver.Yield = nil

-- Tests only: when true, the heuristic checks every partial re-score against a full one.
Solver.CheckScores = false
local function maybeYield()
    if Solver.Yield then Solver.Yield() end
end

---Straight-line distance between two points {x, y, inst}; different continents cost a flat amount.
local function dist(a, b, continentCost)
    if a.inst ~= b.inst then return continentCost end
    local dx, dy = a.x - b.x, a.y - b.y
    return sqrt(dx * dx + dy * dy)
end
Solver.Distance = dist

---Cost function for an input: input.cost(a, b) when given (the planner prices legs in seconds,
---flights included), else straight-line distance with a flat cost between continents.
local function costFn(input)
    if input.cost then return input.cost end
    local cc = input.continentCost or 2500
    return function(a, b) return dist(a, b, cc) end
end
Solver.CostFn = costFn

---@class SolverInput
---@field start table {x, y, inst}
---@field stops table[] each { cands = { {x, y, inst}, ... } }
---@field hearth table? {x, y, inst} when the hearthstone may be used
---@field hearthCost number? cost of using it, in the same unit as `cost` (default 150)
---@field continentCost number? cost of a leg between continents without `cost` (default 2500)
---@field cost function? cost(a, b) of travelling between two points (default: straight-line yards)
---@field fixedFirst number? stop index that must be visited first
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
        pruned[s] = keep
        nodes = nodes + #keep
    end

    if n <= 16 and (2 ^ n) * nodes * nodes * 2 <= Solver.EXACT_BUDGET then
        local legs, total = Solver.SolveExact(input, pruned)
        return legs, total, "exact"
    end
    local legs, total = Solver.SolveHeuristic(input)
    return legs, total, "heuristic"
end

---Held-Karp over (visited stops, current node, hearth used).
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
            local c = D(start, nodePt[v])
            dp[0][idx] = c
            if hearth then
                local ch = fromHearth[v]
                dp[1][idx] = ch
                viaH[1][idx] = true
            end
        end
    end

    local has = {}
    for mask = 1, full do
        if mask % 32 == 0 then maybeYield() end
        for s = 1, n do has[s] = floor(mask / pow[s]) % 2 == 1 end
        for h = 0, 1 do
            local dph = dp[h]
            for s = 1, n do
                if has[s] then
                    for _, u in ipairs(stopNodes[s]) do
                        local base = dph[mask * N + u]
                        if base then
                            local Du = M[u]
                            for t = 1, n do
                                local ok = not has[t]
                                if ok and after[t] then
                                    for _, r in ipairs(after[t]) do
                                        if not has[r] then ok = false; break end
                                    end
                                end
                                if ok then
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
    Solver.FillCosts(input, legs)
    return legs, best
end

---Sets leg.cost for each leg and returns the total.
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

---True when the order visits every stop after all the stops in its `after` list.
local function feasible(stops, order)
    local pos
    for i = 1, #order do
        local a = stops[order[i]].after
        if a and #a > 0 then
            if not pos then
                pos = {}
                for k = 1, #order do pos[order[k]] = k end
            end
            for _, r in ipairs(a) do
                if (pos[r] or 0) > i then return false end
            end
        end
    end
    return true
end
Solver.Feasible = feasible

---One layer of the dynamic program that scores an order: from the previous stop's candidates
---(pts, with the best cost of reaching each before the hearth is used, c0, and after, c1) to the
---next stop's cands. Writes the new costs into n0 and n1 (entries 1..#cands; n1 only with a
---hearth) and, when bk is given, back pointers { h, previous candidate, hearth used here }.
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
        if bk then bk[0][c] = { 0, arg0, false } end
        if hearth then
            -- h = 1: either used earlier (walk), or used right now from any previous state.
            -- The back pointer is only built when asked for: scoring alone needs no garbage.
            local best1, arg1 = huge, nil
            for pc = 1, np do
                local v = c1[pc]
                if v then
                    v = v + D(pts[pc], p)
                    if v < best1 then best1, arg1 = v, bk and { 1, pc, false } end
                end
            end
            local jump = hearthCost + D(hearth, p)
            for pc = 1, np do
                local v = c0[pc]
                if v and v + jump < best1 then best1, arg1 = v + jump, bk and { 0, pc, true } end
            end
            n1[c] = best1
            if bk then bk[1][c] = arg1 end
        end
    end
end

---Best candidates and hearth placement for a fixed stop order: a shortest path through one layer
---per stop, with a "hearth already used" flag. Exact for that order; infeasible orders cost huge.
---@return number cost, number[]? cands, number? hearthAt (leg index the hearth precedes)
local function evalOrder(input, order, wantPath)
    local stops = input.stops
    if not feasible(stops, order) then return huge end
    local D = costFn(input)
    local hearth = input.hearth
    local hearthCost = input.hearthCost or 150
    local m = #order
    -- cost[h][c] for the current layer; back pointers per layer when wantPath.
    local prevPts = { input.start }
    local prevCost = { [0] = { 0 }, [1] = hearth and {} or nil }
    local back = wantPath and {} or nil
    for i = 1, m do
        local cands = stops[order[i]].cands
        local cur = { [0] = {}, [1] = hearth and {} or nil }
        local bk = wantPath and { [0] = {}, [1] = {} } or nil
        layer(D, hearth, hearthCost, prevPts, prevCost[0], prevCost[1], cands, cur[0], cur[1], bk)
        prevPts, prevCost = cands, cur
        if back then back[i] = bk end
    end
    local best, bh, bc = huge, 0, 1
    for h = 0, hearth and 1 or 0 do
        for c, v in pairs(prevCost[h]) do
            if v < best then best, bh, bc = v, h, c end
        end
    end
    if not wantPath then return best end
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

---Heuristic for larger inputs: local search over stop orders (2-opt, relocate), each order
---scored exactly for candidates and hearth by evalOrder. Several deterministic starts.
function Solver.SolveHeuristic(input)
    local stops = input.stops
    local n = #stops
    local D = costFn(input)
    local start = input.start
    local fixed = input.fixedFirst
    local lo = fixed and 2 or 1

    local function nearestCand(s, from)
        local best, bp = huge, nil
        for _, p in ipairs(stops[s].cands) do
            local d = D(from, p)
            if d < best then best, bp = d, p end
        end
        return bp
    end

    local function ready(s, used)
        local a = stops[s].after
        if a then
            for _, r in ipairs(a) do if not used[r] then return false end end
        end
        return true
    end

    local function nearestNeighbour(first)
        local order, used = {}, {}
        local cur = start
        if first then order[1] = first; used[first] = true; cur = nearestCand(first, start) end
        while #order < n do
            local best, bs = huge, nil
            for s = 1, n do
                if not used[s] and ready(s, used) then
                    local d = D(cur, nearestCand(s, cur))
                    if d < best then best, bs = d, s end
                end
            end
            order[#order + 1] = bs
            used[bs] = true
            cur = nearestCand(bs, cur)
        end
        return order
    end

    local hearth = input.hearth
    local hearthCost = input.hearthCost or 150

    -- Scores orders the way evalOrder does, but a move only changes the order from some position
    -- on, so the layers before it are kept (pts/c0/c1[k]: the state after the order's first k
    -- stops, valid up to `valid`) and only the rest is scored again, into two scratch buffers.
    local function localSearch(order)
        local pts, c0, c1 = { [0] = { start } }, { [0] = { 0 } }, { [0] = hearth and {} or false }
        local valid = 0
        local bufA0, bufA1, bufB0, bufB1 = {}, hearth and {} or false, {}, hearth and {} or false
        local function stateAt(k)
            while valid < k do
                local cands = stops[order[valid + 1]].cands
                local n0, n1 = {}, hearth and {} or false
                layer(D, hearth, hearthCost, pts[valid], c0[valid], c1[valid], cands, n0, n1)
                valid = valid + 1
                pts[valid], c0[valid], c1[valid] = cands, n0, n1
            end
        end
        -- The order's cost when it differs from the scored one only from position `from` on.
        local function score(from)
            if not feasible(stops, order) then return huge end
            stateAt(from - 1)
            local p, s0, s1 = pts[from - 1], c0[from - 1], c1[from - 1]
            local w0, w1, o0, o1 = bufA0, bufA1, bufB0, bufB1
            for i = from, n do
                local cands = stops[order[i]].cands
                layer(D, hearth, hearthCost, p, s0, s1, cands, w0, w1)
                p, s0, s1 = cands, w0, w1
                w0, w1, o0, o1 = o0, o1, w0, w1
            end
            local best = huge
            for c = 1, #p do
                local v = s0[c]
                if v < best then best = v end
                if s1 then
                    v = s1[c]
                    if v < best then best = v end
                end
            end
            if Solver.CheckScores and best ~= evalOrder(input, order) then
                error(("score from %d is %s, a full score says %s"):format(from, best, evalOrder(input, order)))
            end
            return best
        end
        local function changedFrom(k)
            if valid >= k then valid = k - 1 end
        end

        local best = score(1)
        local improved, rounds = true, 0
        while improved and rounds < 30 do
            improved, rounds = false, rounds + 1
            for i = lo, n - 1 do
                maybeYield()
                for j = i + 1, n do
                    local a, b = i, j
                    while a < b do order[a], order[b] = order[b], order[a]; a, b = a + 1, b - 1 end
                    local c = score(i)
                    if c < best - 1e-6 then
                        best, improved = c, true
                        changedFrom(i)
                    else
                        a, b = i, j
                        while a < b do order[a], order[b] = order[b], order[a]; a, b = a + 1, b - 1 end
                    end
                end
            end
            for i = lo, n do
                maybeYield()
                local t = table.remove(order, i)
                local bestJ, bestC = nil, best - 1e-6
                for j = lo, n do
                    if j ~= i then
                        table.insert(order, j, t)
                        local c = score(math.min(i, j))
                        if c < bestC then bestC, bestJ = c, j end
                        table.remove(order, j)
                    end
                end
                table.insert(order, bestJ or i, t)
                if bestJ then
                    best, improved = bestC, true
                    changedFrom(math.min(i, bestJ))
                end
            end
        end
        return order, best
    end

    -- Starts: nearest neighbour from the player, plus nearest neighbour seeded with each of the
    -- stops nearest to the player (bounded so large inputs stay fast).
    local seeds = { false }
    if not fixed then
        local byDist = {}
        for s = 1, n do
            if ready(s, {}) then byDist[#byDist + 1] = { s = s, d = D(start, nearestCand(s, start)) } end
        end
        table.sort(byDist, function(a, b) return a.d < b.d end)
        for i = 1, math.min(#byDist, n <= 20 and 5 or 2) do seeds[#seeds + 1] = byDist[i].s end
    end

    local bestOrder, bestCost = nil, huge
    for _, seed in ipairs(seeds) do
        local o = nearestNeighbour(fixed or seed or nil)
        local res, c = localSearch(o)
        if c < bestCost then
            bestCost = c
            bestOrder = {}
            for i = 1, #res do bestOrder[i] = res[i] end
        end
    end

    local _, chosen, hearthAt = evalOrder(input, bestOrder, true)
    local legs = {}
    for i = 1, n do
        legs[i] = { stop = bestOrder[i], cand = chosen[i], viaHearth = (i == hearthAt), cost = 0 }
    end
    local total = Solver.FillCosts(input, legs)
    return legs, total
end

return Solver
