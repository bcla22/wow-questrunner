-- Solver tests. Run with: python3 tools/run_tests.py (needs `pip install lupa`).
-- Gets the module table Core/Solver.lua returns and the helpers of tests/solver_support.lua. The slow tests
-- are in test_solver_limits.lua and test_solver_seed.lua, so they can run at the same time.

local Solver, T = ...
local check, rand, randomInput, validLegs, respects = T.check, T.rand, T.randomInput, T.validLegs, T.respects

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
    T.reseed(4242)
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

-- Two quests of two objectives and a turn-in each, where the best order takes moving stops together:
-- one at a time, every move costs more or breaks precedence.
do
    local input = { start = { x = 0, y = 0, inst = 0 }, stops = {} }
    for s, at in ipairs({ { 600, 600 }, { 400, 900 }, { 0, 900 }, { 200, 500 }, { 900, 900 }, { 800, 800 } }) do
        input.stops[s] = { cands = { { x = at[1], y = at[2], inst = 0 } } }
    end
    input.stops[3].after, input.stops[6].after = { 1, 2 }, { 4, 5 }
    local _, best = Solver.Solve(input)
    local legs, total = Solver.SolveHeuristic(input)
    check(validLegs(input, legs) and respects(input, legs) and math.abs(total - best) < 1e-6,
        ("moving runs of stops finds the best order (%.1f, best %.1f)"):format(total, best))
    local longest = Solver.MAX_RUN
    Solver.MAX_RUN = 1
    local _, single = Solver.SolveHeuristic(input)
    Solver.MAX_RUN = longest
    check(single > best * 1.1, ("which moving single stops doesn't (%.1f)"):format(single))
end

local BENCH_STOPS, BENCH_LIMIT = 30, 800
-- Speed, counted in work steps (Solver.Yield's calls) so the result is the same on every machine
-- and under make coverage. Raise the limit only for a change that is meant to do more work.
local steps
do
    T.reseed(777)
    local input = randomInput(BENCH_STOPS, 5, true, false)
    for s = 3, BENCH_STOPS, 3 do input.stops[s].after = { s - 2, s - 1 } end
    steps = 0
    Solver.Yield = function() steps = steps + 1 end
    local legs = Solver.Solve(input)
    Solver.Yield = nil
    check(#legs == BENCH_STOPS and validLegs(input, legs) and respects(input, legs), "the big route is valid")
    check(steps <= BENCH_LIMIT, ("the big route takes at most %d steps (took %d)"):format(BENCH_LIMIT, steps))
end

-- Memory: the largest input solved exactly, in kilobytes allocated, garbage included. The game collects it
-- while you play. Raise the limit only for a change that is meant to keep more.
local kilobytes
do
    T.reseed(777)
    local input = randomInput(12, 1, true, false)
    local hook, mask, count = debug.gethook() -- make coverage's allocates on every call
    debug.sethook()
    collectgarbage()
    collectgarbage("stop")
    local before = collectgarbage("count")
    local _, _, method = Solver.Solve(input)
    kilobytes = collectgarbage("count") - before
    collectgarbage("restart")
    debug.sethook(hook, mask, count)
    check(method == "exact" and kilobytes < 4000, ("12 stops are solved exactly in under 4000 KB (%s, %.0f KB)"):format(method, kilobytes))
end

return T.done("solver", ("heuristic worst ratio %.3f, with precedence %.3f, %d stops in %d steps, exact in %.0f KB"):format(
    worst, worstAfter, BENCH_STOPS, steps, kilobytes))
