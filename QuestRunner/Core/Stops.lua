-- Turns ready quests into stops: one stop per finisher (several quests can share it), each with
-- candidate world positions for every known spawn. Also places any NPC or object for the dungeon
-- goal's pickup stops (Stops.Entities) and its entrance (Stops.Candidates).
local _, ns = ...

local Stops = {}
ns.Stops = Stops

local function friendly(fac, mine)
    return (not fac) or fac == "AH" or fac == mine
end

local function addCandidates(out, points, kind, id, name, dungeon)
    local HBD = ns.HBD
    for map, coords in pairs(points or {}) do
        for i = 1, #coords - 1, 2 do
            local mx, my = coords[i] / 100, coords[i + 1] / 100
            local x, y, inst = HBD:GetWorldCoordinatesFromZone(mx, my, map)
            if x then
                out[#out + 1] = { x = x, y = y, inst = inst, map = map, mx = mx, my = my,
                    kind = kind, id = id, name = name, dungeon = dungeon or nil }
            end
        end
    end
end

---Where to meet one of some NPCs or objects (friendly NPCs preferred): a merge key and candidate
---points. Turn-ins (Stops.Finisher) and the dungeon goal's pickups (Core/Goal.lua) use it.
---@return table? place { key, name, isObject, cands }, string? reason (nil place, nil reason = none known)
function Stops.Entities(npcIds, objectIds, playerInst, cache)
    local Data = ns.Data
    local S = ns.Settings
    local mine = ns.PlayerFactionCode()
    local ents = {}
    for _, id in ipairs(npcIds or {}) do
        local e = Data.npcs[id]
        if e then ents[#ents + 1] = { kind = "npc", id = id, e = e } end
    end
    for _, id in ipairs(objectIds or {}) do
        local e = Data.objects[id]
        if e then ents[#ents + 1] = { kind = "object", id = id, e = e } end
    end
    local friendlyEnts = {}
    for _, x in ipairs(ents) do
        if x.kind == "object" or friendly(x.e[2], mine) then friendlyEnts[#friendlyEnts + 1] = x end
    end
    if #friendlyEnts > 0 then ents = friendlyEnts end
    if #ents == 0 then return nil, nil end

    local ids = {}
    for i, x in ipairs(ents) do ids[i] = x.kind:sub(1, 1) .. x.id end
    table.sort(ids)
    local key = table.concat(ids, "+")
    if cache and cache[key] ~= nil then
        local f = cache[key]
        return f.cands and f or nil, f.reason
    end
    local includeDungeons = S:Get("includeDungeons")
    local cands, reason = {}, nil
    local hasEntrance = false
    for _, x in ipairs(ents) do
        addCandidates(cands, x.e[3], x.kind, x.id, x.e[1], false)
        if x.e[4] then hasEntrance = true end
        if includeDungeons then addCandidates(cands, x.e[4], x.kind, x.id, x.e[1], true) end
    end
    if #cands > 0 then
        cands = Stops.SameContinent(cands, playerInst)
        if #cands == 0 then reason = "on another continent" end
    end
    local f
    if #cands == 0 then
        reason = reason or ((hasEntrance and not includeDungeons) and "inside a dungeon" or "no known location")
        f = { reason = reason }
    else
        f = { key = key, name = ents[1].e[1], isObject = ents[1].kind == "object", cands = cands }
    end
    if cache then cache[key] = f end
    return f.cands and f or nil, f.reason
end

---Finisher of one quest: its entities (friendly ones preferred), merge key and candidate points.
---@return table? finisher { key, name, isObject, cands }, string? reason (nil finisher, nil reason = not in data)
function Stops.Finisher(q, playerInst, cache)
    local d = ns.Data.quests and ns.Data.quests[q.questID]
    if not d then return nil, nil end
    return Stops.Entities(d[1], d[2], playerInst, cache)
end

---The candidates on the player's continent, unless crossContinent allows them all.
function Stops.SameContinent(cands, playerInst)
    if ns.Settings:Get("crossContinent") or not playerInst then return cands end
    local same = {}
    for _, c in ipairs(cands) do if c.inst == playerInst then same[#same + 1] = c end end
    return same
end

---Points from { [uiMapId] = { x1, y1, ... } } (0-100), as candidates of a stop.
function Stops.Candidates(points, kind, id, name)
    local out = {}
    addCandidates(out, points, kind, id, name, false)
    return out
end

---@param ready table[] from QuestLog.GetReady
---@param playerInst number? continent the player is on
---@return table[] stops, table[] unknown (quests without data), table[] skipped ({quest, reason})
function Stops.Build(ready, playerInst)
    local byKey, stops, unknown, skipped = {}, {}, {}, {}
    local cache = {}
    for _, q in ipairs(ready) do
        local f, reason = Stops.Finisher(q, playerInst, cache)
        if f then
            local stop = byKey[f.key]
            if not stop then
                stop = { key = f.key, fkey = f.key, name = f.name, isObject = f.isObject, quests = {}, cands = f.cands }
                byKey[f.key] = stop
                stops[#stops + 1] = stop
            end
            stop.quests[#stop.quests + 1] = q
        elseif reason then
            skipped[#skipped + 1] = { quest = q, reason = reason }
        else
            unknown[#unknown + 1] = q
        end
    end
    return stops, unknown, skipped
end
