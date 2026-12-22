-- Solver tests: starting from a previous order, and the totals of earlier versions. Run with: python3 tools/run_tests.py.
-- Gets the module table Core/Solver.lua returns and the helpers of tests/solver_support.lua.

local Solver, T = ...
local check, randomInput, validLegs, respects = T.check, T.randomInput, T.validLegs, T.respects

-- A seed (the previous order): kept when nothing beats it by the slack, filled in with stops it
-- lacks, and dropped when it can't be kept in order. Results are always valid.
do
    T.reseed(99)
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
    T.reseed(2024)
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

return T.done("solver-seed")
