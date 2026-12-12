-- Open quest objectives as route stops.
--
-- Each unfinished objective of an open quest becomes a stop at an area where it can be done: the
-- spawns of the mobs, objects or vendors it needs (ns.Data.objectives, read from Questie) grouped into
-- areas, the busiest areas kept as candidates. When every unfinished objective of a quest has a
-- place, its turn-in becomes a stop too, which the solver must visit after those objectives.
--
-- "Along the way" adds a quest only when its stops cost at most a few extra minutes of travel on
-- top of the turn-in route (cheapest insertion into that route); "all" adds every open quest.
-- Quests of the dungeon goal (Core/Goal.lua) are always added, whatever the mode, and even when
-- they are elite or group quests and objectiveSkipGroup is on.
--
-- An objective's areas depend only on the quest data, the continent and crossContinent, so they
-- are worked out once per session and shared by every route after that: nothing may change them.
local _, ns = ...

local Objectives = {}
ns.Objectives = Objectives

local CLUSTER_RADIUS = 110  -- yd: spawns this close to an area's first spawn belong to it
local MAX_AREAS = 5         -- candidate areas kept per objective
local MAX_POINTS = 600      -- spawns looked at per objective
local EVENT_WORK = 15       -- s: an explore/event objective once you are there
local sqrt, huge, floor = math.sqrt, math.huge, math.floor

local TYPE_KIND = { m = "kill", k = "kill", o = "object", i = "item", e = "event", r = "rep", s = "spell" }
Objectives.TYPE_KIND = TYPE_KIND

local function maybeYield()
    if ns.Solver.Yield then ns.Solver.Yield() end
end

---True once the quest data has been read from Questie (see Core/QuestData.lua).
function Objectives.HasData()
    return ns.QuestData.ready
end

local function addPoints(out, sp, name, isObject, playerInst, crossContinent)
    local HBD = ns.HBD
    for map, coords in pairs(sp or {}) do
        for i = 1, #coords - 1, 2 do
            if #out >= MAX_POINTS then return end
            local mx, my = coords[i] / 100, coords[i + 1] / 100
            local x, y, inst = HBD:GetWorldCoordinatesFromZone(mx, my, map)
            if x and (crossContinent or not playerInst or inst == playerInst) then
                out[#out + 1] = { x = x, y = y, inst = inst, map = map, mx = mx, my = my, name = name, isObject = isObject }
            end
        end
    end
end

---Groups spawn points into areas; returns candidate points (one real spawn near each area's
---middle) with .radius, .count, .name (the most common mob/object there) and .spawns (every spawn
---point in the area, for the map's spawn dots), busiest first.
function Objectives.Cluster(points, radius)
    radius = radius or CLUSTER_RADIUS
    local r2 = radius * radius
    local clusters = {}
    for _, p in ipairs(points) do
        local into
        for _, c in ipairs(clusters) do
            if c.inst == p.inst then
                local dx, dy = c.lead.x - p.x, c.lead.y - p.y
                if dx * dx + dy * dy <= r2 then into = c; break end
            end
        end
        if not into then
            into = { lead = p, inst = p.inst, members = {}, sx = 0, sy = 0 }
            clusters[#clusters + 1] = into
        end
        into.members[#into.members + 1] = p
        into.sx, into.sy = into.sx + p.x, into.sy + p.y
    end
    local out = {}
    for _, c in ipairs(clusters) do
        local n = #c.members
        local cx, cy = c.sx / n, c.sy / n
        local best, bestD, far = nil, huge, 0
        local names = {}
        for _, p in ipairs(c.members) do
            local dx, dy = p.x - cx, p.y - cy
            local d = dx * dx + dy * dy
            if d < bestD then best, bestD = p, d end
            if d > far then far = d end
            local nm = p.name or ""
            names[nm] = (names[nm] or 0) + 1
        end
        local name, nameN = "", 0
        for k, v in pairs(names) do if v > nameN or (v == nameN and k < name) then name, nameN = k, v end end
        local isObject = true
        for _, p in ipairs(c.members) do if (p.name or "") == name and not p.isObject then isObject = false end end
        if name == "" then name = nil end
        out[#out + 1] = {
            x = best.x, y = best.y, inst = best.inst, map = best.map, mx = best.mx, my = best.my,
            area = true, count = n, radius = math.max(40, math.min(250, sqrt(far) + 25)),
            name = name, isObject = isObject, spawns = c.members,
        }
    end
    table.sort(out, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        if a.x ~= b.x then return a.x < b.x end
        return a.y < b.y
    end)
    -- Keep the busiest areas; tiny stragglers only when there is nothing better.
    local keep = {}
    local top = out[1] and out[1].count or 0
    for _, c in ipairs(out) do
        if #keep >= MAX_AREAS then break end
        if #keep == 0 or c.count >= math.max(1, floor(top * 0.2)) then keep[#keep + 1] = c end
    end
    return keep
end

-- od (an objective's data table) -> { ["continent|crossContinent"] = { areas, why } }.
local areaCache = setmetatable({}, { __mode = "k" })

-- Where one objective can be done: candidate areas, or nil and why not.
local function findAreas(od, playerInst, crossContinent)
    local Data = ns.Data
    local code = od[1]
    if code == "r" then return nil, "reputation objective" end
    if code == "s" then return nil, "spell objective" end
    local points, inDungeon, anySource = {}, false, false
    local function fromNpcs(list)
        for _, id in ipairs(list or {}) do
            local e = Data.mobs[id]
            if e then
                anySource = true
                if e[3] then inDungeon = true end
                addPoints(points, e[2], e[1], false, playerInst, crossContinent)
            end
        end
    end
    local function fromObjects(list)
        for _, id in ipairs(list or {}) do
            local e = Data.mobObjects[id]
            if e then
                anySource = true
                if e[3] then inDungeon = true end
                addPoints(points, e[2], e[1], true, playerInst, crossContinent)
            end
        end
    end
    fromNpcs(od[2] or nil)
    fromObjects(od[3] or nil)
    if #points == 0 then fromNpcs(od[4] or nil) end -- vendors, when it cannot be looted
    if od[5] then
        anySource = true
        addPoints(points, od[5], nil, true, playerInst, crossContinent)
    end
    if #points == 0 then
        if inDungeon then return nil, "inside a dungeon" end
        if anySource and not crossContinent then return nil, "on another continent" end
        return nil, "no known location"
    end
    return Objectives.Cluster(points, code == "e" and 60 or CLUSTER_RADIUS)
end

-- findAreas, worked out once per objective, continent and crossContinent.
local function objectiveAreas(od, playerInst, crossContinent)
    local byPlace = areaCache[od]
    if not byPlace then
        byPlace = {}
        areaCache[od] = byPlace
    end
    local key = crossContinent and "all" or tostring(playerInst)
    local hit = byPlace[key]
    if not hit then
        local areas, why = findAreas(od, playerInst, crossContinent)
        hit = { areas, why }
        byPlace[key] = hit
    end
    return hit[1], hit[2]
end

---Builds objective stops for open quests.
---@param open table[] from QuestLog.GetOpen
---@param force table? { [questId] = true }: the dungeon goal's quests, built even when elite or group
---@return table[] groups { quest, stops = {objective stops}, turnin = stop|nil, noTurnin = reason|nil }
---@return table[] left { quest, text, reason } objectives that cannot be routed
function Objectives.Build(open, playerInst, force)
    local S = ns.Settings
    local groups, left = {}, {}
    if not Objectives.HasData() then
        for _, q in ipairs(open) do
            left[#left + 1] = { quest = q, text = q.title, reason = "quest data not loaded yet" }
        end
        return groups, left
    end
    local crossContinent = S:Get("crossContinent")
    local secs = S:Get("objectiveSeconds")
    local skipGroup = S:Get("objectiveSkipGroup")
    for _, q in ipairs(open) do
        maybeYield()
        local data = ns.Data.objectives[q.questID]
        if skipGroup and q.group and not (force and force[q.questID]) then
            left[#left + 1] = { quest = q, text = q.title, reason = q.group }
        elseif not data then
            left[#left + 1] = { quest = q, text = q.title, reason = "not in the data" }
        else
            local g = { quest = q, stops = {} }
            local missing
            for _, ob in ipairs(q.objectives) do
                if not ob.done then
                    local od = data[ob.index]
                    local name = ns.QuestLog.ObjectiveName(ob.text)
                    local areas, why
                    if od then areas, why = objectiveAreas(od, playerInst, crossContinent) else why = "not in the data" end
                    if areas and #areas > 0 then
                        local code = od[1]
                        local remaining = math.max(1, (ob.need or 1) - (ob.have or 0))
                        local allObjects = true
                        for _, c in ipairs(areas) do if not c.isObject then allObjects = false end end
                        g.stops[#g.stops + 1] = {
                            kind = "objective", key = ("o%d.%d"):format(q.questID, ob.index), name = name,
                            quest = q, objIndex = ob.index, otype = TYPE_KIND[code] or "kill", quests = {},
                            cands = areas, isObject = allObjects, need = ob.need, have = ob.have,
                            work = (code == "e") and EVENT_WORK or remaining * secs,
                        }
                    else
                        missing = missing or (name .. ": " .. (why or "no known location"))
                        left[#left + 1] = { quest = q, text = name, reason = why or "no known location" }
                    end
                end
            end
            if missing then
                g.noTurnin = missing
            else
                local f, why = ns.Stops.Finisher(q, playerInst)
                if f then
                    g.turnin = { kind = "pending", key = "p" .. q.questID, fkey = f.key, name = f.name,
                        isObject = f.isObject, quests = { q }, cands = f.cands }
                else
                    g.noTurnin = "turn-in: " .. (why or "finisher not in the data")
                end
            end
            if #g.stops > 0 then groups[#groups + 1] = g end
        end
    end
    return groups, left
end

-- Cheapest insertion ----------------------------------------------------------------------

-- The route as a list of points; hearth marks a leg that starts with the hearthstone, so whatever
-- comes before it does not change its cost.
local function routeSeq(input, legs)
    local seq = { { p = input.start } }
    for _, leg in ipairs(legs) do
        seq[#seq + 1] = { p = input.stops[leg.stop].cands[leg.cand], hearth = leg.viaHearth }
    end
    return seq
end

-- Best place for one stop at or after position `from` (insert after seq[k]); returns delta, k, cand.
local function bestInsert(D, seq, stop, from)
    local bestC, bestK, bestP = huge, nil, nil
    for k = from, #seq do
        local a = seq[k].p
        local nxt = seq[k + 1]
        for _, c in ipairs(stop.cands) do
            local d = D(a, c)
            if nxt and not nxt.hearth then d = d + D(c, nxt.p) - D(a, nxt.p) end
            if d < bestC then bestC, bestK, bestP = d, k, c end
        end
    end
    return bestC, bestK, bestP
end

-- Extra travel to fit a group's stops into seq (the turn-in after all of its objectives); returns
-- the delta and the new sequence.
local function groupDelta(D, seq, stops)
    local work = {}
    for i, e in ipairs(seq) do work[i] = e end
    local mine, total = {}, 0
    for _, stop in ipairs(stops) do
        local from = 1
        if stop.kind == "pending" then
            for i, e in ipairs(work) do if mine[e] then from = i end end
        end
        local d, k, p = bestInsert(D, work, stop, from)
        if not k then return huge, work end
        total = total + d
        local e = { p = p }
        mine[e] = true
        table.insert(work, k + 1, e)
    end
    return total, work
end

---Picks which groups join the route.
---@param input table the turn-in-only solver input
---@param legs table[] its solved legs
---@param mode "off"|"along"|"all"
---@param force table? { [questId] = true }: the dungeon goal's quests, always chosen
---@return table[] chosen { group, stops = { stops to add, objectives first }, forced = bool }
---@return table[] left { quest, text, reason, tooFar? } groups turned down
function Objectives.Select(input, legs, groups, mode, limitSec, force)
    local D = ns.Solver.CostFn(input)
    local chosen, left = {}, {}
    local function withTurnin(g)
        local list = {}
        for _, s in ipairs(g.stops) do list[#list + 1] = s end
        if g.turnin then list[#list + 1] = g.turnin end
        return list
    end
    force = force or {}
    if mode == "all" then
        for _, g in ipairs(groups) do
            chosen[#chosen + 1] = { group = g, stops = withTurnin(g), forced = force[g.quest.questID] or nil }
        end
        return chosen, left
    end

    local seq = routeSeq(input, legs)
    -- The dungeon goal's quests come whatever they cost; the rest are weighed against the route with them.
    local rest = {}
    for _, g in ipairs(groups) do
        if force[g.quest.questID] then
            local full = withTurnin(g)
            local _, work = groupDelta(D, seq, full)
            seq = work
            chosen[#chosen + 1] = { group = g, stops = full, forced = true }
        else
            rest[#rest + 1] = g
        end
    end
    if mode == "off" then return chosen, left end
    -- First pass against the plain route, to try the cheapest quests first.
    local order = {}
    for _, g in ipairs(rest) do
        maybeYield()
        local full = withTurnin(g)
        order[#order + 1] = { g = g, full = full, d = (groupDelta(D, seq, full)) }
    end
    table.sort(order, function(a, b)
        if a.d ~= b.d then return a.d < b.d end
        return a.g.quest.questID < b.g.quest.questID
    end)
    for _, o in ipairs(order) do
        maybeYield()
        local d, work = groupDelta(D, seq, o.full)
        local stops = o.full
        if d > limitSec and o.g.turnin then
            -- Too far with the turn-in: maybe the objectives alone fit (the turn-in joins the route
            -- once the quest is complete).
            local d2, work2 = groupDelta(D, seq, o.g.stops)
            if d2 <= limitSec then d, work, stops = d2, work2, o.g.stops end
        end
        if d <= limitSec then
            seq = work
            chosen[#chosen + 1] = { group = o.g, stops = stops, detour = d }
        else
            -- tooFar: reachable, only over the detour limit (All would route it).
            left[#left + 1] = { quest = o.g.quest, text = o.g.quest.title, tooFar = d ~= huge or nil,
                reason = d == huge and "no way there" or ("too far (+%d min)"):format(math.max(1, floor(d / 60 + 0.5))) }
        end
    end
    return chosen, left
end

-- Quest data read again (Questie reloaded it): spawns may have moved.
ns.On("DATA_READY", function() wipe(areaCache) end)

return Objectives
