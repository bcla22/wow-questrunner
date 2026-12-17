-- Open quest objectives as route stops. An objective's areas are worked out once per session and
-- shared between routes, so nothing may change them.
local _, ns = ...
local L = ns.L

local Objectives = {}
ns.Objectives = Objectives

local CLUSTER_RADIUS = 110  -- yd: spawns this close to an area's first spawn belong to it
local MAX_AREAS = 5         -- candidate areas kept per objective
local MAX_POINTS = 600      -- spawns looked at per objective
local EVENT_WORK = 15       -- s: an explore/event objective once you are there
local sqrt, huge, floor = math.sqrt, math.huge, math.floor

local TYPE_KIND = { m = "kill", k = "kill", o = "object", i = "item", e = "event", r = "rep", s = "spell" }
Objectives.TYPE_KIND = TYPE_KIND
-- NPC credit that isn't a kill; "other" is anything only the quest's own text can name.
local ACTION_KIND = { talk = "talk", interact = "other", event = "other" }

local function maybeYield()
    if ns.Solver.Yield then ns.Solver.Yield() end
end

function Objectives.HasData()
    return ns.QuestData.ready
end

-- where: { inst = the only continent wanted?, zone = the only zone wanted? }. Spawns in other zones
-- leave out.elsewhere, the map with the most of them.
local function addPoints(out, sp, name, isObject, where, id)
    local HBD = ns.HBD
    for map, coords in pairs(sp or {}) do
        local outside = where.zone and ns.QuestData.ZoneMap(map) ~= where.zone
        for i = 1, #coords - 1, 2 do
            if #out >= MAX_POINTS then return end
            local mx, my = coords[i] / 100, coords[i + 1] / 100
            local x, y, inst = HBD:GetWorldCoordinatesFromZone(mx, my, map)
            if x and (not where.inst or inst == where.inst) then
                if outside then
                    if #coords > (out.elsewhereN or 0) then out.elsewhere, out.elsewhereN = map, #coords end
                    break
                end
                out[#out + 1] = { x = x, y = y, inst = inst, map = map, mx = mx, my = my, name = name, isObject = isObject,
                    id = id }
            end
        end
    end
end

---Groups spawn points into areas, busiest first. Each has a real spawn near its middle plus
---.radius, .count, .name (most common mob/object) and .spawns (every point in the area).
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
        local names, idOf = {}, {}
        for _, p in ipairs(c.members) do
            local dx, dy = p.x - cx, p.y - cy
            local d = dx * dx + dy * dy
            if d < bestD then best, bestD = p, d end
            if d > far then far = d end
            local nm = p.name or ""
            names[nm] = (names[nm] or 0) + 1
            if p.id and not p.isObject then idOf[nm] = idOf[nm] or p.id end
        end
        local name, nameN = "", 0
        for k, v in pairs(names) do if v > nameN or (v == nameN and k < name) then name, nameN = k, v end end
        local isObject = true
        for _, p in ipairs(c.members) do if (p.name or "") == name and not p.isObject then isObject = false end end
        if name == "" then name = nil end
        out[#out + 1] = {
            x = best.x, y = best.y, inst = best.inst, map = best.map, mx = best.mx, my = best.my,
            area = true, count = n, radius = math.max(40, math.min(250, sqrt(far) + 25)),
            name = name, id = idOf[name], isObject = isObject, spawns = c.members,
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

-- od (an objective's data table) -> { ["continent|zone"] = { areas, why, elsewhere } }.
local areaCache = setmetatable({}, { __mode = "k" })

-- areas, or nil and why not, or nil, nil and the map they're on when only other zones have any.
local function findAreas(od, where)
    local Data = ns.Data
    local code = od[1]
    if code == "r" then return nil, L["reputation objective"] end
    if code == "s" then return nil, L["spell objective"] end
    local points, inDungeon, anySource = {}, false, false
    local function fromNpcs(list)
        for _, id in ipairs(list or {}) do
            local e = Data.mobs[id]
            if e then
                anySource = true
                if e[3] then inDungeon = true end
                if od[6] == "event" and not e[4] then -- an invisible credit marker: only its place counts
                    addPoints(points, e[2], nil, true, where)
                else
                    addPoints(points, e[2], e[1], false, where, id)
                end
            end
        end
    end
    local function fromObjects(list)
        for _, id in ipairs(list or {}) do
            local e = Data.mobObjects[id]
            if e then
                anySource = true
                if e[3] then inDungeon = true end
                addPoints(points, e[2], e[1], true, where)
            end
        end
    end
    fromNpcs(od[2] or nil)
    fromObjects(od[3] or nil)
    if #points == 0 and not points.elsewhere then fromNpcs(od[4] or nil) end -- vendors, when it cannot be looted
    if od[5] then
        anySource = true
        addPoints(points, od[5], nil, true, where)
    end
    if #points == 0 then
        if points.elsewhere then return nil, nil, points.elsewhere end
        if inDungeon then return nil, L["inside a dungeon"] end
        if anySource and where.inst then return nil, L["on another continent"] end
        return nil, L["no known location"]
    end
    return Objectives.Cluster(points, code == "e" and 60 or CLUSTER_RADIUS)
end

local function objectiveAreas(od, where)
    local byPlace = areaCache[od]
    if not byPlace then
        byPlace = {}
        areaCache[od] = byPlace
    end
    local key = tostring(where.inst) .. "|" .. tostring(where.zone)
    local hit = byPlace[key]
    if not hit then
        hit = { findAreas(od, where) }
        byPlace[key] = hit
    end
    return hit[1], hit[2], hit[3]
end

-- The one NPC an objective is about: { name, id|nil (several NPCs can share the name) }, else nil.
local function soleNpc(od)
    local name, id
    for i, npcId in ipairs(od[2] or {}) do
        local e = ns.Data.mobs[npcId]
        if not e or (name and e[1] ~= name) then return nil end
        name, id = e[1], i == 1 and npcId or nil
    end
    return name and { name = name, id = id } or nil
end

---@param open table[] from QuestLog.GetOpen
---@param force table? { [questId] = true }: the dungeon goal's quests, built even when elite or group
---@param zone number? the only zone (uiMapId) to route in, except for the forced quests
---@param elsewhere table[] { quest, map } is added for each quest left out because it's in another zone
---@return table[] groups { quest, stops = {objective stops}, turnin = stop|nil, noTurnin = reason|nil }
---@return table[] left { quest, text, reason } objectives that cannot be routed
function Objectives.Build(open, playerInst, force, zone, elsewhere)
    local S = ns.Settings
    local groups, left = {}, {}
    if not Objectives.HasData() then
        for _, q in ipairs(open) do
            left[#left + 1] = { quest = q, text = q.title, reason = L["quest data not loaded yet"] }
        end
        return groups, left
    end
    local inst = not S:Get("crossContinent") and playerInst or nil
    local anywhere, inZone = { inst = inst }, { inst = inst, zone = zone }
    local secs = S:Get("objectiveSeconds")
    local skipGroup = S:Get("objectiveSkipGroup")
    for _, q in ipairs(open) do
        maybeYield()
        local data = ns.Data.objectives[q.questID]
        local forced = force and force[q.questID]
        local where = forced and anywhere or inZone
        if skipGroup and q.group and not forced then
            left[#left + 1] = { quest = q, text = q.title, reason = ns.QuestLog.GroupText(q.group) }
        elseif not data then
            left[#left + 1] = { quest = q, text = q.title, reason = L["not in the data"] }
        else
            local g = { quest = q, stops = {} }
            local missing
            for _, ob in ipairs(q.objectives) do
                if not ob.done then
                    local od = data[ob.index]
                    local name = ns.Util.ObjectiveName(ob.text)
                    local areas, why, otherMap
                    if od then areas, why, otherMap = objectiveAreas(od, where) else why = L["not in the data"] end
                    if areas and #areas > 0 then
                        local code = od[1]
                        local remaining = math.max(1, (ob.need or 1) - (ob.have or 0))
                        local allObjects = true
                        for _, c in ipairs(areas) do if not c.isObject then allObjects = false end end
                        g.stops[#g.stops + 1] = {
                            kind = "objective", key = ("o%d.%d"):format(q.questID, ob.index), name = name,
                            quest = q, objIndex = ob.index, otype = ACTION_KIND[od[6]] or TYPE_KIND[code], quests = {},
                            npc = od[6] and soleNpc(od),
                            cands = areas, isObject = allObjects, need = ob.need, have = ob.have,
                            work = (code == "e") and EVENT_WORK or remaining * secs,
                        }
                    elseif otherMap then
                        missing = missing or L["%s: %s"]:format(name, L["in another zone"])
                        elsewhere[#elsewhere + 1] = { quest = q, map = otherMap }
                    else
                        missing = missing or L["%s: %s"]:format(name, why or L["no known location"])
                        left[#left + 1] = { quest = q, text = name, reason = why or L["no known location"] }
                    end
                end
            end
            if missing then
                g.noTurnin = missing
            else
                local f, why = ns.Stops.Finisher(q, playerInst)
                local cands = f and ns.Stops.InZone(f.cands, where.zone)
                if f and #cands == 0 then
                    g.noTurnin = L["turn-in: %s"]:format(L["in another zone"])
                    elsewhere[#elsewhere + 1] = { quest = q, map = f.cands[1].map }
                elseif f then
                    g.turnin = { kind = "pending", key = "p" .. q.questID, fkey = f.key, name = f.name,
                        isObject = f.isObject, quests = { q }, cands = cands }
                else
                    g.noTurnin = L["turn-in: %s"]:format(ns.Stops.REASON_TEXT[why] or L["finisher not in the data"])
                end
            end
            if #g.stops > 0 then groups[#groups + 1] = g end
        end
    end
    return groups, left
end

-- Cheapest insertion ----------------------------------------------------------------------

-- hearth marks a leg starting with the hearthstone: what comes before doesn't change its cost.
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
            -- Too far with the turn-in: maybe the objectives alone fit.
            local d2, work2 = groupDelta(D, seq, o.g.stops)
            if d2 <= limitSec then d, work, stops = d2, work2, o.g.stops end
        end
        if d <= limitSec then
            seq = work
            chosen[#chosen + 1] = { group = o.g, stops = stops, detour = d }
        else
            -- tooFar: reachable, only over the detour limit (All would route it).
            left[#left + 1] = { quest = o.g.quest, text = o.g.quest.title, tooFar = d ~= huge or nil,
                reason = d == huge and L["no way there"] or L["too far (+%d min)"]:format(math.max(1, floor(d / 60 + 0.5))) }
        end
    end
    return chosen, left
end

ns.On("DATA_READY", function() wipe(areaCache) end)

return Objectives
