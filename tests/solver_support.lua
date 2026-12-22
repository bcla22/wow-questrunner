-- What the solver tests (test_solver*.lua) share: checks, random inputs and what makes a route valid. Each
-- test file gets its own.

local T = {}
local failures, checks = 0, 0

function T.check(cond, msg)
    checks = checks + 1
    if not cond then
        failures = failures + 1
        print("FAIL: " .. msg)
    end
end

---Prints the results under a name, with a note, and returns the number of failures.
function T.done(name, note)
    print(("%s: %d checks, %d failures%s"):format(name, checks, failures, note and (" (" .. note .. ")") or ""))
    return failures
end

local seed = 12345
function T.reseed(n) seed = n end

local function rand()
    seed = (seed * 1103515245 + 12345) % 2147483648
    return seed / 2147483648
end
T.rand = rand

function T.randomInput(n, maxCands, withHearth, twoContinents)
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

function T.validLegs(input, legs)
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

---Whether every stop comes after those its `after` list names.
function T.respects(input, legs)
    local pos = {}
    for i, l in ipairs(legs) do pos[l.stop] = i end
    for s, st in ipairs(input.stops) do
        for _, r in ipairs(st.after or {}) do
            if not (pos[r] and pos[s] and pos[r] < pos[s]) then return false end
        end
    end
    return true
end

return T
