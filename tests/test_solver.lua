-- Solver tests. Run with: python3 tools/run_tests.py (needs `pip install lupa`).
-- Expects `Solver` to be the module table returned by Core/Solver.lua.

local Solver = ...
local failures, checks = 0, 0

local function check(cond, msg)
    checks = checks + 1
    if not cond then
        failures = failures + 1
        print("FAIL: " .. msg)
    end
end

local seed = 12345
local function rand()
    seed = (seed * 1103515245 + 12345) % 2147483648
    return seed / 2147483648
end

local function randomInput(n, maxCands, withHearth, twoContinents)
    local input = { start = { x = rand() * 2000, y = rand() * 2000, inst = 0 }, stops = {}, continentCost = 2500, hearthCost = 150 }
    for s = 1, n do
        local cands = {}
        local k = 1 + math.floor(rand() * maxCands)
        for c = 1, k do
            local inst = (twoContinents and rand() < 0.3) and 1 or 0
            cands[c] = { x = rand() * 2000, y = rand() * 2000, inst = inst }
        end
        input.stops[s] = { cands = cands }
    end
    if withHearth then input.hearth = { x = rand() * 2000, y = rand() * 2000, inst = 0 } end
    return input
end

-- Brute force over all orders, candidate choices and hearth positions.
local function brute(input)
    local n = #input.stops
    local best = math.huge
    local used = {}
    local function rec(depth, prev, cost, hearthUsed)
        if cost >= best then return end
        if depth > n then best = cost; return end
        for s = 1, n do
            if not used[s] and (not input.fixedFirst or depth > 1 or s == input.fixedFirst) then
                used[s] = true
                for _, p in ipairs(input.stops[s].cands) do
                    rec(depth + 1, p, cost + Solver.Distance(prev, p, input.continentCost), hearthUsed)
                    if input.hearth and not hearthUsed then
                        rec(depth + 1, p, cost + input.hearthCost + Solver.Distance(input.hearth, p, input.continentCost), true)
                    end
                end
                used[s] = false
            end
        end
    end
    rec(1, input.start, 0, false)
    return best
end

local function validLegs(input, legs)
    if #legs ~= #input.stops then return false end
    local seen = {}
    for _, l in ipairs(legs) do
        if seen[l.stop] then return false end
        seen[l.stop] = true
        if not input.stops[l.stop].cands[l.cand] then return false end
    end
    local hearths = 0
    for _, l in ipairs(legs) do if l.viaHearth then hearths = hearths + 1 end end
    if hearths > 1 then return false end
    if input.fixedFirst and legs[1].stop ~= input.fixedFirst then return false end
    return true
end

-- Empty input.
do
    local legs, total = Solver.Solve({ start = { x = 0, y = 0, inst = 0 }, stops = {} })
    check(#legs == 0 and total == 0, "empty input")
end

-- Exact solver equals brute force.
for trial = 1, 60 do
    local n = 1 + (trial % 6)
    local input = randomInput(n, 3, trial % 2 == 0, trial % 3 == 0)
    if trial % 5 == 0 then input.fixedFirst = 1 + (trial % n) end
    local legs, total, method = Solver.Solve(input)
    local expected = brute(input)
    check(method == "exact", "trial " .. trial .. " should use exact solver")
    check(validLegs(input, legs), "trial " .. trial .. " legs valid")
    check(math.abs(total - expected) < 1e-6, ("trial %d exact %.3f vs brute %.3f"):format(trial, total, expected))
    check(math.abs(Solver.FillCosts(input, legs) - total) < 1e-6, "trial " .. trial .. " total matches legs")
end

-- Heuristic stays close to exact on mid-size problems.
local worst = 1
for trial = 1, 30 do
    local input = randomInput(9, 2, trial % 2 == 0, false)
    local _, exactTotal = Solver.SolveExact(input, (function()
        local a = {}
        for s, st in ipairs(input.stops) do a[s] = {}; for c = 1, #st.cands do a[s][c] = c end end
        return a
    end)())
    local hLegs, hTotal = Solver.SolveHeuristic(input)
    check(validLegs(input, hLegs), "heuristic legs valid " .. trial)
    check(hTotal >= exactTotal - 1e-6, "heuristic never beats exact " .. trial)
    worst = math.max(worst, hTotal / exactTotal)
end
check(worst < 1.15, ("heuristic within 15%% of optimum (worst %.3f)"):format(worst))

-- Large inputs use the heuristic and finish.
do
    local input = randomInput(25, 3, true, true)
    local legs, _, method = Solver.Solve(input)
    check(method == "heuristic", "25 stops use heuristic")
    check(validLegs(input, legs), "25 stops legs valid")
end

-- Hearth is used when clearly beneficial: far stop right next to the hearth.
do
    local input = { start = { x = 0, y = 0, inst = 0 }, hearthCost = 150, continentCost = 2500,
        hearth = { x = 5000, y = 5000, inst = 0 },
        stops = { { cands = { { x = 10, y = 0, inst = 0 } } }, { cands = { { x = 5010, y = 5000, inst = 0 } } } } }
    local legs = Solver.Solve(input)
    check(legs[1].stop == 1 and legs[2].stop == 2 and legs[2].viaHearth, "hearth used for far stop")
end

-- Precedence ("after"): a quest's turn-in only after its objectives.
local function respects(input, legs)
    local pos = {}
    for i, l in ipairs(legs) do pos[l.stop] = i end
    for s, st in ipairs(input.stops) do
        for _, r in ipairs(st.after or {}) do
            if not (pos[r] and pos[s] and pos[r] < pos[s]) then return false end
        end
    end
    return true
end

-- Best constrained order by trying every permutation (EvalOrder is exact per order).
local function bruteAfter(input)
    local n = #input.stops
    local best = math.huge
    local order, used = {}, {}
    local function rec(k)
        if k > n then
            local c = Solver.EvalOrder(input, order)
            if c < best then best = c end
            return
        end
        for s = 1, n do
            if not used[s] then
                used[s] = true; order[k] = s
                rec(k + 1)
                used[s] = false
            end
        end
    end
    rec(1)
    return best
end

do
    -- The turn-in sits next to the start, its objective far away: objective first anyway.
    local input = { start = { x = 0, y = 0, inst = 0 }, continentCost = 2500, stops = {
        { cands = { { x = 1000, y = 0, inst = 0 } } },
        { cands = { { x = 10, y = 0, inst = 0 } }, after = { 1 } },
    } }
    local legs, _, method = Solver.Solve(input)
    check(method == "exact" and legs[1].stop == 1 and legs[2].stop == 2, "exact: objective before its turn-in")
    local hl = Solver.SolveHeuristic(input)
    check(hl[1].stop == 1 and hl[2].stop == 2, "heuristic: objective before its turn-in")
    input.fixedFirst = 2
    legs = Solver.Solve(input)
    check(legs[1].stop == 1, "fixedFirst ignored for a stop that must wait")
end

local worstAfter = 1
for trial = 1, 40 do
    local n = 3 + (trial % 5)
    local input = randomInput(n, 3, trial % 2 == 0, false)
    -- Random precedence that cannot loop: a stop may wait only for lower-numbered ones.
    for s = 2, n do
        if rand() < 0.5 then
            local after = {}
            for r = 1, s - 1 do if rand() < 0.4 then after[#after + 1] = r end end
            if #after > 0 then input.stops[s].after = after end
        end
    end
    local opt = bruteAfter(input)
    local legs, total, method = Solver.Solve(input)
    check(method == "exact", "small precedence input is exact " .. trial)
    check(validLegs(input, legs) and respects(input, legs), "exact respects precedence " .. trial)
    check(math.abs(total - opt) < 1e-6, ("exact precedence optimal %d (%.1f vs %.1f)"):format(trial, total, opt))
    local hl, ht = Solver.SolveHeuristic(input)
    check(validLegs(input, hl) and respects(input, hl), "heuristic respects precedence " .. trial)
    worstAfter = math.max(worstAfter, ht / opt)
end
check(worstAfter < 1.2, ("heuristic with precedence within 20%% (worst %.3f)"):format(worstAfter))

do
    -- Large: 10 quests of 2 objectives + turn-in, plus 8 plain stops.
    local input = randomInput(8, 3, true, false)
    for _ = 1, 10 do
        local o1 = #input.stops + 1
        input.stops[o1] = { cands = { { x = rand() * 2000, y = rand() * 2000, inst = 0 } } }
        input.stops[o1 + 1] = { cands = { { x = rand() * 2000, y = rand() * 2000, inst = 0 } } }
        input.stops[o1 + 2] = { cands = { { x = rand() * 2000, y = rand() * 2000, inst = 0 } }, after = { o1, o1 + 1 } }
    end
    local legs, _, method = Solver.Solve(input)
    check(method == "heuristic" and #legs == 38 and validLegs(input, legs) and respects(input, legs),
        "38 stops with precedence: heuristic, valid")
end

-- A stop after every other stop (the dungeon goal's entrance) always comes last: small and large
-- problems, with objectives and turn-ins, the hearth, and a stop the player wants first.
for trial = 1, 30 do
    local n = (trial <= 20) and (2 + trial % 6) or (14 + trial % 10)
    local input = randomInput(n, 3, trial % 2 == 0, trial % 3 == 0)
    if trial % 4 == 0 and n >= 3 then input.stops[3].after = { 1, 2 } end
    if trial % 5 == 0 then input.fixedFirst = 1 end
    local all = {}
    for i = 1, #input.stops do all[i] = i end
    -- Put the entrance near the start, so going there first would be cheapest.
    input.stops[#input.stops + 1] = { cands = { { x = input.start.x + 5, y = input.start.y, inst = 0 } }, after = all }
    local legs = Solver.Solve(input)
    check(#legs == #input.stops and legs[#legs].stop == #input.stops and validLegs(input, legs) and respects(input, legs),
        ("trial %d (%d stops): a stop after all others comes last"):format(trial, #input.stops))
    if input.fixedFirst then check(legs[1].stop == 1, ("trial %d: the stop wanted first still comes first"):format(trial)) end
end
do
    -- Only the entrance: it is the whole route.
    local input = { start = { x = 0, y = 0, inst = 0 }, stops = { { cands = { { x = 50, y = 0, inst = 0 } }, after = {} } } }
    local legs = Solver.Solve(input)
    check(#legs == 1 and legs[1].stop == 1, "a lone stop with an empty after list is routed")
end

-- The heuristic re-scores only the part of an order a move changed, keeping the layers before it.
-- With CheckScores on, every such score, and every move dropped early, is compared with a full one (it
-- raises on a mismatch):
-- hearth or not, precedence, a stop wanted first, two continents.
Solver.CheckScores = true
for trial = 1, 24 do
    local n = 6 + trial % 12
    local input = randomInput(n, 4, trial % 2 == 0, trial % 3 == 0)
    if trial % 4 < 2 then
        for s = 3, n, 3 do input.stops[s].after = { s - 2, s - 1 } end
    end
    if trial % 5 == 0 then input.fixedFirst = 2 end
    if trial % 6 == 1 then input.prefer = { stop = 4, cand = 1, slack = 200 } end
    local ok, legs, total = pcall(Solver.SolveHeuristic, input)
    check(ok, ("trial %d: partial scores match full ones (%s)"):format(trial, ok and "" or tostring(legs)))
    if ok then
        check(validLegs(input, legs) and respects(input, legs), ("trial %d: partial scoring gives a valid route"):format(trial))
        local order = {}
        for i, l in ipairs(legs) do order[i] = l.stop end
        local slack = input.prefer and (legs[1].stop ~= 4 or legs[1].cand ~= 1) and 200 or 0
        check(math.abs(total + slack - Solver.EvalOrder(input, order)) < 1e-6, ("trial %d: total matches the order's score"):format(trial))
    end
end
-- The same for the search over nearby moves, which large inputs use, starting from a previous order.
do
    local limit = Solver.FULL_SEARCH_STOPS
    Solver.FULL_SEARCH_STOPS = 10
    for trial = 1, 4 do
        local input = randomInput(20, 3, trial % 2 == 0, trial == 3)
        for s = 4, 20, 4 do input.stops[s].after = { s - 1 } end
        input.seed = {}
        for s = 1, 20 do input.seed[s] = s end
        local ok, legs = pcall(Solver.SolveHeuristic, input)
        check(ok and validLegs(input, legs) and respects(input, legs),
            ("nearby moves, trial %d: dropped and scored moves match full scores (%s)"):format(trial, ok and "" or tostring(legs)))
    end
    Solver.FULL_SEARCH_STOPS = limit
end
Solver.CheckScores = false

-- A preferred first stop (the planner's held area): taken unless starting elsewhere saves more than
-- the slack, which is never part of the total. Exact and heuristic.
do
    local function cand(x) return { x = x, y = 0, inst = 0 } end
    for _, solve in ipairs({ Solver.Solve, Solver.SolveHeuristic }) do
        local input = { start = cand(0), stops = { { cands = { cand(10) } }, { cands = { cand(-20), cand(-500) } } } }
        input.prefer = { stop = 2, cand = 1, slack = 45 }
        local legs, total = solve(input)
        check(legs[1].stop == 2 and legs[1].cand == 1 and total == 50, "preferred stop goes first: " .. total)
        input.prefer.slack = 5
        legs, total = solve(input)
        check(legs[1].stop == 1 and total == 40, "unless that costs more than the slack: " .. total)
    end
    seed = 4242
    for trial = 1, 12 do
        local input = randomInput(6 + trial, 3, trial % 2 == 0, false)
        local want = #input.stops[3].cands
        input.prefer = { stop = 3, cand = want, slack = 1e9 }
        local legs, total = Solver.Solve(input)
        check(validLegs(input, legs) and legs[1].stop == 3 and legs[1].cand == want,
            ("trial %d: the preferred candidate is first"):format(trial))
        check(total < 1e9, ("trial %d: the slack is not in the total"):format(trial))
    end
end

-- A time limit: the heuristic stops improving once the clock passes it and returns a whole, valid
-- route, at least as good as nearest neighbour alone. The clock here counts its own calls.
do
    seed = 4242
    for trial = 1, 6 do
        local input = randomInput(40, 3, trial % 2 == 0, false)
        for s = 3, 40, 4 do input.stops[s].after = { s - 1 } end
        local _, full = Solver.SolveHeuristic(input)
        local ticks = 0
        input.clock = function() ticks = ticks + 1; return ticks end
        input.timeLimit = 15 * trial
        local legs, total = Solver.SolveHeuristic(input)
        check(validLegs(input, legs) and respects(input, legs), ("trial %d: a cut-short route is valid"):format(trial))
        check(ticks < 4000, ("trial %d: it stops soon after the limit (%d clock reads)"):format(trial, ticks))
        check(total >= full - 1e-6, ("trial %d: a cut-short route is no better than a full one"):format(trial))
        input.timeLimit = 0
        local _, firstOnly = Solver.SolveHeuristic(input)
        check(firstOnly < math.huge, ("trial %d: with no time at all there is still a route"):format(trial))
    end
end

-- Large inputs only try moves between nearby stops: still valid, and close to the full search.
do
    seed = 31337
    local worstNear = 1
    for trial = 1, 3 do
        local input = randomInput(48, 3, trial == 2, trial == 3)
        for s = 4, 48, 4 do input.stops[s].after = { s - 1 } end
        local legs, total = Solver.SolveHeuristic(input)
        check(validLegs(input, legs) and respects(input, legs), ("trial %d: a route over nearby moves is valid"):format(trial))
        local limit = Solver.FULL_SEARCH_STOPS
        Solver.FULL_SEARCH_STOPS = 1000
        local _, full = Solver.SolveHeuristic(input)
        Solver.FULL_SEARCH_STOPS = limit
        worstNear = math.max(worstNear, total / full)
    end
    check(worstNear < 1.08, ("nearby moves stay within 8%% of the full search (worst %.3f)"):format(worstNear))
end

-- A seed (the previous order): kept when nothing beats it by the slack, filled in with stops it
-- lacks, and dropped when it can't be kept in order. Results are always valid.
do
    seed = 99
    for trial = 1, 20 do
        local input = randomInput(22, 2, trial % 3 == 0, trial % 4 == 0)
        for s = 4, 22, 5 do input.stops[s].after = { s - 2, s - 1 } end
        if trial % 5 == 0 then input.fixedFirst = 1 end
        local legs, total = Solver.Solve(input)
        local prev = {}
        for i, l in ipairs(legs) do prev[i] = l.stop end
        -- The same stops: the seed is that solve's order, so the answer keeps it.
        input.seed, input.seedSlack = prev, 1e9
        local again, total2 = Solver.Solve(input)
        local same = true
        for i, l in ipairs(again) do if l.stop ~= prev[i] then same = false end end
        check(same and math.abs(total2 - total) < 1e-6, ("trial %d: a seed nothing beats is kept"):format(trial))
        -- Some stops missing from the seed, one out of order: still valid, every stop placed.
        local partial = {}
        for i = #prev, 1, -1 do if i % 4 ~= 0 then partial[#partial + 1] = prev[i] end end
        input.seed, input.seedSlack = partial, 0
        local mixed, total3 = Solver.Solve(input)
        check(validLegs(input, mixed) and respects(input, mixed), ("trial %d: a partial or broken seed gives a valid route"):format(trial))
        check(total3 <= total + 1e-6 or not input.fixedFirst and total3 < total * 1.25,
            ("trial %d: and not a much worse one (%.0f vs %.0f)"):format(trial, total3, total))
        input.seed = { 999, prev[1] }
        check(validLegs(input, (Solver.Solve(input))), ("trial %d: a seed with unknown stops is ignored where it can't fit"):format(trial))
    end
    -- The seed's own order is kept until another saves more than the slack, on small inputs (exact) too.
    for _, count in ipairs({ 4, 14 }) do
        local function firstStop(right, slack, prefer)
            local stops = { { cands = { { x = -100, y = 0, inst = 0 } } }, { cands = { { x = right, y = 0, inst = 0 } } } }
            local order = {}
            for s = 3, count do
                stops[s] = { cands = { { x = 0, y = s / 1000, inst = 0 } } }
                order[#order + 1] = s
            end
            order[#order + 1], order[#order + 2] = 2, 1
            local legs, sum, method = Solver.Solve({ start = { x = 0, y = 0, inst = 0 }, stops = stops,
                seed = order, seedSlack = slack, prefer = prefer })
            check(method == (count == 4 and "exact" or "heuristic"), count .. " stops are solved as expected: " .. method)
            local byLegs = 0
            for _, l in ipairs(legs) do byLegs = byLegs + l.cost end
            check(math.abs(byLegs - sum) < 1e-6, "the total is the kept order's")
            return legs[#legs].stop, legs[1].stop
        end
        check(firstStop(101, 20) == 1, count .. " stops: one yard doesn't turn the route round")
        check(firstStop(150, 20) == 2, count .. " stops: fifty yards do")
        local _, first = firstStop(101, 20, { stop = 1, cand = 1, slack = 500 })
        check(first == 1, count .. " stops: the preferred stop isn't given up for the seed")
    end
    -- A seed that would put a turn-in before its objective is dropped, not followed.
    local input = { start = { x = 0, y = 0, inst = 0 }, stops = {
        { cands = { { x = 100, y = 0, inst = 0 } } },
        { cands = { { x = 10, y = 0, inst = 0 } }, after = { 1 } },
    } }
    input.seed = { 2, 1 }
    local legs = Solver.Solve(input)
    check(legs[1].stop == 1 and legs[2].stop == 2, "a seed against the precedence is not followed")
end

-- The totals the solver gave before its scoring was indexed by number (v1.8.0). A change meant only to
-- make it faster keeps them; one meant to find better routes records them again.
do
    local V180 = { 3246.505, 4931.118, 3048.760, 5813.126, 9726.464, 4213.699, 5845.239, 8069.802, 4448.242, 7262.990,
        6328.109, 5249.333, 6779.174, 3156.949, 7877.384, 4266.090, 4166.990, 4467.599, 5313.547, 9252.180, 4927.470,
        5683.563, 6268.152, 8759.051 }
    seed = 2024
    for trial, expected in ipairs(V180) do
        local n = trial == 24 and 44 or 10 + trial % 14
        local input = randomInput(n, 4, trial % 2 == 0, trial % 5 == 0)
        if trial % 3 ~= 0 then
            for s = 3, n, 3 do input.stops[s].after = { s - 2, s - 1 } end
        end
        if trial % 4 == 0 then input.fixedFirst = 1 end
        if trial % 6 == 1 then input.prefer = { stop = 2, cand = 1, slack = 100 } end
        if trial % 7 == 2 then
            input.seed, input.seedSlack = {}, 50
            for s = 1, n do input.seed[s] = s end
        end
        local _, total = Solver.Solve(input)
        check(math.abs(total - expected) < 1e-3, ("trial %d: the same total as before (%.3f, was %.3f)"):format(trial, total, expected))
    end
end

local BENCH_STOPS, BENCH_LIMIT = 30, 800
-- Speed, counted in work steps (Solver.Yield's calls) so the result is the same on every machine
-- and under make coverage. Raise the limit only for a change that is meant to do more work.
local steps
do
    seed = 777
    local input = randomInput(BENCH_STOPS, 5, true, false)
    for s = 3, BENCH_STOPS, 3 do input.stops[s].after = { s - 2, s - 1 } end
    steps = 0
    Solver.Yield = function() steps = steps + 1 end
    local legs = Solver.Solve(input)
    Solver.Yield = nil
    check(#legs == BENCH_STOPS and validLegs(input, legs) and respects(input, legs), "the big route is valid")
    check(steps <= BENCH_LIMIT, ("the big route takes at most %d steps (took %d)"):format(BENCH_LIMIT, steps))
end

print(("solver: %d checks, %d failures (heuristic worst ratio %.3f, with precedence %.3f, %d stops in %d steps)"):format(
    checks, failures, worst, worstAfter, BENCH_STOPS, steps))
return failures
