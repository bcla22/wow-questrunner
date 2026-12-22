-- Solver tests: the time limit and large inputs. Run with: python3 tools/run_tests.py.
-- Gets the module table Core/Solver.lua returns and the helpers of tests/solver_support.lua.

local Solver, T = ...
local check, randomInput, validLegs, respects = T.check, T.randomInput, T.validLegs, T.respects

-- A time limit: the heuristic stops improving once the clock passes it and returns a whole, valid
-- route, at least as good as nearest neighbour alone. The clock here counts its own calls.
do
    T.reseed(4242)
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

-- However little time there is, moving longer runs of stops never makes a route longer: every start gets
-- its cheaper moves first. The clock counts its own calls again.
do
    T.reseed(12000)
    local longest, longer, shorter = Solver.MAX_RUN, 0, 0
    for trial = 1, 6 do
        local input = randomInput(36, 2, trial % 2 == 0, false)
        for s = 3, 36, 3 do input.stops[s].after = { s - 2, s - 1 } end
        for _, limit in ipairs({ 100, 200, 300, 400, 1e6 }) do
            local function solve(run)
                local ticks = 0
                input.clock = function() ticks = ticks + 1; return ticks end
                input.timeLimit, Solver.MAX_RUN = limit, run
                local _, total = Solver.SolveHeuristic(input)
                Solver.MAX_RUN = longest
                return total
            end
            local with, without = solve(longest), solve(1)
            if with > without + 1e-6 then longer = longer + 1 end
            if with < without - 1e-6 then shorter = shorter + 1 end
        end
    end
    check(longer == 0, ("longer runs never cost a start its time (%d routes got longer)"):format(longer))
    check(shorter > 0, "and make some routes shorter")
end

-- Large inputs only try moves between nearby stops: still valid, and close to the full search.
do
    T.reseed(31337)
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

return T.done("solver-limits")
