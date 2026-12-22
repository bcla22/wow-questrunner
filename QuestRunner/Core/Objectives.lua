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
local FOLLOWUP_COUNT = 4    -- kills or items guessed per objective of a quest not taken yet
local MAX_CHAIN = 3         -- follow-up quests looked at after an open quest
local XP_DETOUR_CAP = 15 * 60 -- s: most travel a quest's own objectives may add when weighed by XP
local XP_BAR_SHARE = 0.5    -- within the detour limit, a quest weighed by XP joins at this share of the average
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

-- An objective's stop, or nil and why not (as objectiveAreas). need/have nil: not known yet.
local function objectiveStop(q, index, od, name, where, need, have, secs)
    local areas, why, otherMap = objectiveAreas(od, where)
    if not (areas and #areas > 0) then return nil, why, otherMap end
    local code = od[1]
    local remaining = need and math.max(1, need - (have or 0)) or FOLLOWUP_COUNT
    local allObjects = true
    for _, c in ipairs(areas) do if not c.isObject then allObjects = false end end
    return {
        kind = "objective", key = ("o%d.%d"):format(q.questID, index), name = name,
        quest = q, objIndex = index, otype = ACTION_KIND[od[6]] or TYPE_KIND[code], quests = {},
        npc = od[6] and soleNpc(od),
        cands = areas, isObject = allObjects, need = need, have = have,
        work = (code == "e") and EVENT_WORK or remaining * secs,
    }
end

-- Whether an objective left to do has its places only outside the zone.
local function outsideZone(q, data, where)
    for _, ob in ipairs(q.objectives) do
        local od = not ob.done and data[ob.index]
        if od and select(3, objectiveAreas(od, where)) then return true end
    end
    return false
end

---@param open table[] from QuestLog.GetOpen
---@param force table? { [questId] = true }: the goals' quests, built even when elite or group
---@param zone number? the only zone (uiMapId) to route in, except for the forced quests
---@param elsewhere table[] { quest, map } is added for each quest left out because it's in another zone
---@param zoneGoal table? { map, quests = { [questId] = true } }: the quests only the zone goal forces,
---  which are forced only while every objective left is in its zone (else they follow the mode)
---@return table[] groups { quest, stops = {objective stops}, turnin = stop|nil, noTurnin = reason|nil, forced }
---@return table[] left { quest, text, reason } objectives that cannot be routed
function Objectives.Build(open, playerInst, force, zone, elsewhere, zoneGoal)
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
    local inGoalZone = zoneGoal and { inst = inst, zone = zoneGoal.map }
    local secs = S:Get("objectiveSeconds")
    local skipGroup = S:Get("objectiveSkipGroup")
    for _, q in ipairs(open) do
        maybeYield()
        local data = ns.Data.objectives[q.questID]
        local forced = force and force[q.questID] or nil
        if forced and data and inGoalZone and zoneGoal.quests[q.questID] and outsideZone(q, data, inGoalZone) then
            forced = nil
        end
        local where = forced and anywhere or inZone
        if skipGroup and q.group and not forced then
            left[#left + 1] = { quest = q, text = q.title, reason = ns.QuestLog.GroupText(q.group) }
        elseif not data then
            left[#left + 1] = { quest = q, text = q.title, reason = L["not in the data"] }
        else
            local g = { quest = q, stops = {}, where = where, inst = playerInst, forced = forced }
            local missing
            for _, ob in ipairs(q.objectives) do
                if not ob.done then
                    local od = data[ob.index]
                    local name = ns.Util.ObjectiveName(ob.text)
                    local st, why, otherMap
                    if od then
                        st, why, otherMap = objectiveStop(q, ob.index, od, name, where, ob.need, ob.have, secs)
                    else
                        why = L["not in the data"]
                    end
                    if st then
                        g.stops[#g.stops + 1] = st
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
                    g.turnin = { kind = "pending", ordered = true, key = "p" .. q.questID, fkey = f.key, name = f.name,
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
        local to = nxt and not nxt.hearth and nxt.p
        local direct = to and D(a, to)
        for _, c in ipairs(stop.cands) do
            local d = D(a, c)
            if to then d = d + D(c, to) - direct end
            if d < bestC then bestC, bestK, bestP = d, k, c end
        end
    end
    return bestC, bestK, bestP
end

-- Puts stops into ins.work one at a time, each where it adds least (a stop marked .ordered after
-- the ones put in before it); ins.total is what they add, huge once one has no place.
local function insertInto(D, ins, stops)
    for _, stop in ipairs(stops) do
        local from = 1
        if stop.ordered then
            for i, e in ipairs(ins.work) do if ins.mine[e] then from = i end end
        end
        local d, k, p = bestInsert(D, ins.work, stop, from)
        if not k then ins.total = huge; return false end
        ins.total = ins.total + d
        local e = { p = p }
        ins.mine[e] = true
        table.insert(ins.work, k + 1, e)
    end
    return true
end

local function copyOf(list)
    local out = {}
    for i, e in ipairs(list) do out[i] = e end
    return out
end

local function newInsertion(seq) return { work = copyOf(seq), mine = {}, total = 0 } end

local function groupDelta(D, seq, stops)
    local ins = newInsertion(seq)
    insertInto(D, ins, stops)
    return ins.total, ins.work
end

-- Follow-up chains ------------------------------------------------------------------------

local function sumOf(list, field)
    local n = 0
    for _, st in ipairs(list) do n = n + (st[field] or 0) end
    return n
end

local function sharesId(a, b)
    for _, x in ipairs(a or {}) do
        for _, y in ipairs(b or {}) do if x == y then return true end end
    end
    return false
end

-- A kind of quest neither Along the way nor the zone goal takes on.
function Objectives.SkipsKind(kinds)
    return kinds.repeatable or kinds.dungeon or kinds.raid or kinds.pvp
        or (kinds.group and ns.Settings:Get("objectiveSkipGroup"))
end

-- XP for the kills a quest's objective stops still need, at the lowest level their mobs spawn at.
-- An item from mobs counts one kill each (often more).
local function killXpOf(stops, pl)
    if pl >= GetMaxPlayerLevel() then return 0 end
    local total = 0
    for _, st in ipairs(stops) do
        local od = st.objIndex and (ns.Data.objectives[st.quest.questID] or {})[st.objIndex]
        local code, action = od and od[1], od and od[6]
        if (code == "m" or code == "k" or code == "i") and (not action or action == "slay") then
            local low
            for _, id in ipairs(od[2] or {}) do
                local e = ns.Data.mobs[id]
                if e and e[5] and (not low or e[5] < low) then low = e[5] end
            end
            if low then
                local kills = st.need and math.max(1, st.need - (st.have or 0)) or FOLLOWUP_COUNT
                total = total + kills * ns.Util.MobXP(low, pl)
            end
        end
    end
    return total
end

-- One follow-up quest as stops to price, or nil when it can't be taken or placed now.
local function chainStep(g, id, info, prev, player, secs)
    if info.level > player.level or not ns.Goal.ForPlayer(player, info) then return nil end
    if Objectives.SkipsKind((ns.QuestData.QuestKinds(id))) then return nil end
    local xp = ns.QuestData.QuestXP(id)
    if not xp then return nil end
    local where, stops = g.where, {}
    local fq = { questID = id, title = info.name, objectives = {} }
    local function place(cands)
        if not cands or #cands == 0 then return false end
        stops[#stops + 1] = { ordered = true, cands = cands, work = 0 }
        return true
    end
    if not sharesId(prev and prev[1], info.npcStarters) then
        local giver = ns.Stops.Entities(info.npcStarters, info.objectStarters, g.inst)
        if not place(giver and ns.Stops.InZone(giver.cands, where.zone)) then return nil end
    end
    for i, od in ipairs(ns.Data.objectives[id] or {}) do
        local st = objectiveStop(fq, i, od, info.name, where, nil, nil, secs)
        if not st then return nil end
        st.ordered = true
        stops[#stops + 1] = st
    end
    local f = ns.Stops.Finisher(fq, g.inst)
    if not place(f and ns.Stops.InZone(f.cands, where.zone)) then return nil end
    return { questID = id, name = info.name, xp = xp + killXpOf(stops, player.level), stops = stops }
end

-- The quests an open quest leads to, as far as they can be priced now: { { questID, name, xp,
-- stops }, ... }, at most MAX_CHAIN. The stops are only for pricing and are never routed; a
-- follow-up is judged itself once it's in the log.
local function followUps(g, player)
    local steps = {}
    if not g.turnin then return steps end
    local Data = ns.Data
    local secs = ns.Settings:Get("objectiveSeconds")
    local info = Data.questInfo[g.quest.questID]
    local prev = Data.quests[g.quest.questID]
    local seen = { [g.quest.questID] = true }
    local id = info and info.next
    while id and #steps < MAX_CHAIN and not seen[id] and not player.inLog[id] do
        maybeYield()
        seen[id] = true
        info = Data.questInfo[id]
        local step = info and chainStep(g, id, info, prev, player, secs)
        if not step then break end
        steps[#steps + 1] = step
        prev, id = Data.quests[id], info.next
    end
    return steps
end

-- Choosing quests ---------------------------------------------------------------------------

-- A quest's stops priced against the route so far: { d = travel added, work = the route with them,
-- value = XP per second of travel and work (the best with its first follow-ups when chain), gain and
-- spent = that XP and those seconds, n = follow-ups counted, chainXp = their XP }. No value without o.xp.
local function price(D, seq, o, stops, chain)
    local ins = newInsertion(seq)
    if not insertInto(D, ins, stops) then return { d = huge } end
    local r = { d = ins.total, work = ins.work, n = 0 }
    if not o.xp then return r end
    local w = sumOf(stops, "work")
    r.gain, r.spent = o.xp, math.max(ins.total + w, 1)
    r.value = r.gain / r.spent
    if not chain or #o.chain == 0 then return r end
    r.work = copyOf(ins.work)
    local xp = o.xp
    for n, step in ipairs(o.chain) do
        maybeYield()
        if not insertInto(D, ins, step.stops) then break end
        xp, w = xp + step.xp, w + sumOf(step.stops, "work")
        local spent = math.max(ins.total + w, 1)
        if xp / spent > r.value then
            r.value, r.gain, r.spent, r.n, r.chainXp = xp / spent, xp, spent, n, xp - o.xp
        end
    end
    return r
end

local function tooFarText(d) return L["too far (+%d min)"]:format(math.max(1, floor(d / 60 + 0.5))) end

-- Along the way's two rules: a detour limit, or XP per second against the open quests' own.
local function detourRule(limitSec)
    return {
        key = function(r) return r.d end,
        ok = function(r) return r.d <= limitSec end,
        reason = function(r) return r.d == huge and L["no way there"] or tooFarText(r.d) end,
    }
end

-- The bar is the average XP per second of the open quests (the goals' too, in `pool`), each priced
-- on the plain route. Only quests within the cap count, as the far ones' long travel would drag it
-- down; all of them when none is. Within the detour limit a quest joins at half of it, beyond the
-- limit (up to the cap) only above it, so a long detour has to be worth it.
local function xpRule(limitSec, pool)
    local rule = {}
    function rule.prepare(list)
        local prices = {}
        for _, r in ipairs(pool) do prices[#prices + 1] = r end
        for _, o in ipairs(list) do
            if o.first.value then prices[#prices + 1] = o.first end
        end
        local near, all = { 0, 0 }, { 0, 0 }
        for _, r in ipairs(prices) do
            all[1], all[2] = all[1] + r.gain, all[2] + r.spent
            if r.d <= XP_DETOUR_CAP then near[1], near[2] = near[1] + r.gain, near[2] + r.spent end
        end
        local sums = near[2] > 0 and near or all
        rule.average = sums[2] > 0 and sums[1] / sums[2] or 0
    end
    function rule.key(r) return r.value and -r.value or huge end
    function rule.ok(r)
        if not r.value or r.d > XP_DETOUR_CAP then return false end
        return r.value >= (r.d <= limitSec and XP_BAR_SHARE or 1) * rule.average
    end
    function rule.reason(r)
        if not r.value then return L["no way there"] end
        if r.d > XP_DETOUR_CAP then return tooFarText(r.d) end
        local xpm, avg = ns.Util.Number(r.value * 60), ns.Util.Number(rule.average * 60)
        if r.d > limitSec then
            return L["too far for its XP (+%d min): %s XP/min, while your open quests average %s"]:format(
                math.max(1, floor(r.d / 60 + 0.5)), xpm, avg)
        end
        return L["little XP for the time: %s XP/min, while your open quests average %s"]:format(xpm, avg)
    end
    return rule
end

-- XP a quest gives now: its reward (Questie's while the log window hides the client's) and kills.
local function questXp(g, level)
    local xp = ns.QuestLog.Rewards(g.quest.questID)
    if xp == 0 then xp = ns.QuestData.QuestXP(g.quest.questID) or 0 end
    return xp + killXpOf(g.stops, level)
end

-- Tries each quest, best first by the plain route, re-priced against the route as it grows: with
-- its turn-in, or else its objectives alone. Returns the route so far.
local function choose(D, seq, list, rule, chosen, left)
    local start = seq
    for _, o in ipairs(list) do
        maybeYield()
        o.first = price(D, seq, o, o.full, true)
        o.key = rule.key(o.first)
    end
    if rule.prepare then rule.prepare(list) end
    table.sort(list, function(a, b)
        if a.key ~= b.key then return a.key < b.key end
        return a.g.quest.questID < b.g.quest.questID
    end)
    for _, o in ipairs(list) do
        maybeYield()
        local r = (seq == start) and o.first or price(D, seq, o, o.full, true)
        local stops = o.full
        if not rule.ok(r) and o.g.turnin then
            local alone = price(D, seq, o, o.g.stops, false)
            if rule.ok(alone) then r, stops = alone, o.g.stops end
        end
        if rule.ok(r) then
            seq = r.work
            chosen[#chosen + 1] = { group = o.g, stops = stops, detour = r.d, xpPerMin = r.value and r.value * 60,
                chainXp = r.chainXp, chainName = r.n > 0 and o.chain[1].name or nil }
        else
            -- tooFar: reachable, only turned down (All would route it).
            left[#left + 1] = { quest = o.g.quest, text = o.g.quest.title, tooFar = r.d ~= huge or nil,
                reason = rule.reason(r) }
        end
    end
    return seq
end

---@param input table the turn-in-only solver input
---@param legs table[] its solved legs
---@param mode "off"|"along"|"all"
---@return table[] chosen { group, stops = { stops to add, objectives first }, forced = bool }
---@return table[] left { quest, text, reason, tooFar? } groups turned down
---@return number? xpAverage XP per minute the open quests average, when weighed by XP
function Objectives.Select(input, legs, groups, mode, limitSec)
    local D = ns.Solver.CostFn(input)
    local chosen, left = {}, {}
    local function withTurnin(g)
        local list = copyOf(g.stops)
        if g.turnin then list[#list + 1] = g.turnin end
        return list
    end
    if mode == "all" then
        for _, g in ipairs(groups) do
            chosen[#chosen + 1] = { group = g, stops = withTurnin(g), forced = g.forced }
        end
        return chosen, left
    end

    local seq = routeSeq(input, legs)
    local weigh = mode == "along" and ns.Settings:Experiment("xpWeighting")
    local player = weigh and ns.Goal.NewPlayer()
    -- The goals' quests are always routed; weighed by XP, they count toward the average too.
    local pool = {}
    local rest = {}
    for _, g in ipairs(groups) do
        if g.forced then
            local full = withTurnin(g)
            local r = price(D, seq, { xp = weigh and questXp(g, player.level) or nil }, full, false)
            if r.value and r.gain > 0 then pool[#pool + 1] = r end
            seq = r.work or select(2, groupDelta(D, seq, full))
            chosen[#chosen + 1] = { group = g, stops = full, forced = true }
        else
            rest[#rest + 1] = g
        end
    end
    if mode == "off" then return chosen, left end
    local byXp, plain = {}, {}
    for _, g in ipairs(rest) do
        maybeYield()
        local xp = weigh and questXp(g, player.level)
        if xp and xp > 0 then
            byXp[#byXp + 1] = { g = g, full = withTurnin(g), xp = xp, chain = followUps(g, player) }
        else
            plain[#plain + 1] = { g = g, full = withTurnin(g) }
        end
    end
    -- With no other quest to compare with, XP can't say what's poor: the detour limit decides.
    if #byXp + #pool < 2 then
        for _, o in ipairs(byXp) do plain[#plain + 1] = { g = o.g, full = o.full } end
        byXp = {}
    end
    local xpAverage
    if #byXp > 0 then
        local rule = xpRule(limitSec, pool)
        seq = choose(D, seq, byXp, rule, chosen, left)
        xpAverage = rule.average > 0 and rule.average * 60 or nil
    end
    choose(D, seq, plain, detourRule(limitSec), chosen, left)
    return chosen, left, xpAverage
end

ns.On("DATA_READY", function() wipe(areaCache) end)

return Objectives
